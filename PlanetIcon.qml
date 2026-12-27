import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

// The ipRotate mark, in the menu bar and the panel: a small planet with a tilted ring. It is still at rest.
// While the IP is changing, a satellite runs along the ring, passing behind
// the planet on the far half; it fades away as soon as the change ends.
// `celebrate()` sends one short wave out of the planet, `shake()` marks a
// failure and `blink()` fades the ring out and back once.
Item {
  id: root

  property color tint: Commons.Color.foreground
  property color satelliteColor: "#9ece6a"
  property color ringColor: tint
  property bool working: false
  // Off for reduced motion or a hidden bar: states still show, without moving.
  property bool animate: true
  property real pressScale: 1

  // The drawing is laid out on an 18-unit wide mark.
  property real markSize: Style.bar.iconSize
  readonly property real unit: markSize / 18
  readonly property real planetRadius: 6.1 * unit
  readonly property real ringRx: 10 * unit
  readonly property real ringRy: 3.7 * unit
  readonly property real ringWidth: Math.max(1, 1.3 * unit)
  // Clear strip between the ring and the planet it passes in front of.
  readonly property real ringGap: Math.max(0.6, 0.65 * unit)
  // Where the ring goes behind the planet, in degrees from its right end. It is
  // drawn a little further to meet the planet cleanly, or stops just short of it
  // when the tint is see-through and the overlap would show.
  readonly property real hiddenFrom: tint.a < 1 ? ringAngle(planetRadius + ringWidth / 2)
    : ringAngle(planetRadius) + 14

  function ringAngle(radius) {
    var x2 = ringRx * ringRx, y2 = ringRy * ringRy
    return Math.acos(Math.sqrt((radius * radius - y2) / (x2 - y2))) * 180 / Math.PI
  }
  property real angle: 60
  readonly property bool satelliteInFront: Math.sin(angle * Math.PI / 180) >= 0
  readonly property alias satelliteOpacity: satellite.opacity
  readonly property alias celebrating: waveAnim.running

  // Vector circle: stays round and sharp while it turns, grows or is scaled.
  component Disc: Shape {
    id: disc
    property real diameter: 0
    property color color: "white"
    property color lineColor: "transparent"
    property real lineWidth: -1
    width: diameter
    height: diameter
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      fillColor: disc.color
      strokeColor: disc.lineColor
      strokeWidth: disc.lineWidth
      PathAngleArc {
        centerX: disc.diameter / 2
        centerY: disc.diameter / 2
        radiusX: disc.diameter / 2
        radiusY: disc.diameter / 2
        startAngle: 0
        sweepAngle: 360
      }
    }
  }

  // The side of the planet above or below the front of the ring.
  component PlanetPart: ShapePath {
    property bool below: false
    readonly property real r: root.planetRadius
    readonly property real rx: root.ringRx
    readonly property real ry: root.ringRy + (below ? 1 : -1) * (root.ringWidth / 2 + root.ringGap)
    // Corner where that edge of the strip meets the planet's outline.
    readonly property real cy: Math.min(r, Math.sqrt((1 - r * r / (rx * rx)) / (1 / (ry * ry) - 1 / (rx * rx))))
    readonly property real cx: Math.sqrt(Math.max(0, r * r - cy * cy))
    fillColor: root.tint
    strokeColor: "transparent"
    strokeWidth: -1
    startX: rx - cx
    startY: rx + cy
    PathArc {
      x: root.ringRx + cx
      y: root.ringRx + cy
      radiusX: root.planetRadius
      radiusY: root.planetRadius
      useLargeArc: !below
      direction: below ? PathArc.Counterclockwise : PathArc.Clockwise
    }
    PathArc {
      x: startX
      y: startY
      radiusX: root.ringRx
      radiusY: Math.max(0.1, ry)
      direction: PathArc.Clockwise
    }
  }

  implicitWidth: Style.bar.iconCanvas
  implicitHeight: Style.bar.iconCanvas

  function celebrate() {
    if (root.animate && !waveAnim.running)
      waveAnim.restart()
  }

  function shake() {
    if (root.animate)
      shakeAnim.restart()
  }

  // The rest of the time the ring is still, so the bar is not redrawn for it.
  function blink(fast) {
    if (!root.animate || root.working)
      return
    blinkAnim.fast = fast
    blinkAnim.restart()
  }

  onWorkingChanged: {
    if (root.working) {
      blinkAnim.stop()
      ring.opacity = 1
    }
  }

  onAnimateChanged: {
    if (root.animate)
      return
    blinkAnim.stop()
    ring.opacity = 1
    waveAnim.stop()
    shakeAnim.stop()
    wave.opacity = 0
    mark.shift = 0
  }

  // Starts behind the planet, so the satellite comes out instead of popping in.
  NumberAnimation {
    target: root
    property: "angle"
    running: root.working && root.animate
    from: 270
    to: 630
    duration: Style.duration(1700)
    loops: Animation.Infinite
  }

  Item {
    id: mark
    property real shift: 0
    anchors.centerIn: parent
    anchors.alignWhenCentered: false
    anchors.horizontalCenterOffset: shift
    width: root.ringRx * 2
    height: width
    rotation: -25
    scale: root.pressScale

    // The whole ring but the stretch the planet hides.
    Shape {
      id: ring
      anchors.fill: parent
      z: 0
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        fillColor: "transparent"
        strokeColor: root.ringColor
        strokeWidth: root.ringWidth
        capStyle: ShapePath.FlatCap
        PathAngleArc {
          centerX: mark.width / 2
          centerY: mark.height / 2
          radiusX: root.ringRx
          radiusY: root.ringRy
          startAngle: -root.hiddenFrom
          sweepAngle: 180 + root.hiddenFrom * 2
        }
      }
    }

    // The planet, parted by the ring in front of it: that keeps the ring whole
    // to the eye when both share a colour, over any bar background.
    Shape {
      anchors.fill: parent
      z: 2
      preferredRendererType: Shape.CurveRenderer
      PlanetPart { below: false }
      PlanetPart { below: true }
    }

    // Whole while the ring is away: the strip it leaves closes as it fades.
    Disc {
      z: 2.5
      anchors.centerIn: parent
      anchors.alignWhenCentered: false
      diameter: root.planetRadius * 2
      color: root.tint
      opacity: 1 - ring.opacity
      visible: opacity > 0
    }

    Disc {
      id: satellite
      readonly property real theta: root.angle * Math.PI / 180
      z: root.satelliteInFront ? 3 : 1
      diameter: Math.max(3, 4 * root.unit)
      color: root.satelliteColor
      x: mark.width / 2 + root.ringRx * Math.cos(theta) - width / 2
      y: mark.height / 2 + root.ringRy * Math.sin(theta) - height / 2
      opacity: root.working ? 1 : 0
      visible: opacity > 0
      Behavior on opacity {
        enabled: root.animate
        NumberAnimation { duration: Style.duration(220) }
      }
    }
  }

  Disc {
    id: wave
    property real spread: 1
    anchors.centerIn: parent
    anchors.alignWhenCentered: false
    diameter: root.planetRadius * 2 * spread
    color: "transparent"
    lineWidth: Math.max(1, 1.2 * root.unit)
    lineColor: root.satelliteColor
    opacity: 0
    visible: opacity > 0
  }

  ParallelAnimation {
    id: waveAnim
    NumberAnimation { target: wave; property: "spread"; from: 1; to: 2.5; duration: Style.duration(700); easing.type: Easing.OutCubic }
    NumberAnimation { target: wave; property: "opacity"; from: 0.9; to: 0; duration: Style.duration(700); easing.type: Easing.InQuad }
  }

  SequentialAnimation {
    id: blinkAnim
    property bool fast: false
    NumberAnimation { target: ring; property: "opacity"; to: 0; duration: Style.duration(blinkAnim.fast ? 130 : 260); easing.type: Easing.OutQuad }
    PauseAnimation { duration: Style.duration(blinkAnim.fast ? 60 : 220) }
    NumberAnimation { target: ring; property: "opacity"; to: 1; duration: Style.duration(blinkAnim.fast ? 170 : 420); easing.type: Easing.InOutQuad }
  }

  SequentialAnimation {
    id: shakeAnim
    NumberAnimation { target: mark; property: "shift"; from: 0; to: -2; duration: Style.duration(60) }
    NumberAnimation { target: mark; property: "shift"; to: 2; duration: Style.duration(90) }
    NumberAnimation { target: mark; property: "shift"; to: -1.5; duration: Style.duration(80) }
    NumberAnimation { target: mark; property: "shift"; to: 1; duration: Style.duration(70) }
    NumberAnimation { target: mark; property: "shift"; to: 0; duration: Style.duration(60) }
  }
}
