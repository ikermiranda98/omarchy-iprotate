import QtQuick
import qs.Commons
import qs.Ui
import qs.Commons as Commons

// Scheduled rotation: a switch of three positions, like Chrome's (off, one
// rotation or again and again) and, once on, how many minutes to wait. The
// backend owns the values; this only asks for changes.
BorderSurface {
  id: root

  readonly property var repeats: ["off", "once", "on"]
  property string repeat: "off"
  readonly property int position: Math.max(0, repeats.indexOf(repeat))
  readonly property bool on: position > 0
  property int minutes: 30
  // Counts down to the next change, or stands still while WARP is off.
  property var clock: null
  property bool available: false
  property color foreground: Commons.Color.popups.text
  property color tone: Commons.Color.accent
  property var strings: null

  signal changed(string repeat, int minutes)

  // Chosen and on its way to the backend, or 0: keeps the knob in place.
  property int pending: 0
  readonly property int shownMinutes: Math.round(slider.liveValue)
  readonly property color dim: Util.alpha(foreground, 0.6)

  function t(key) { return strings ? strings.t(key) : "" }
  function duration(value) {
    return value >= 60 ? root.t("schedule.hour") : root.t("schedule.minutes").replace("%1", value)
  }

  readonly property bool counting: root.on && !!root.clock && root.clock.counting && root.clock.remaining > 0
  readonly property string detail: {
    if (!root.on)
      return ""
    if (!root.clock || !root.clock.counting)
      return root.t("schedule.paused")
    return root.counting ? root.clock.text : root.t("schedule.soon")
  }

  // Pointing at another position previews what it does, as in Chrome's row.
  readonly property int previewed: repeatSwitch.hoveredPosition >= 0 && root.available
    ? repeatSwitch.hoveredPosition : root.position

  onMinutesChanged: pending = 0

  implicitHeight: content.implicitHeight + Style.space(12)
  radius: Style.cornerRadius
  color: Util.alpha(root.on ? root.tone : root.foreground, root.on ? 0.06 : 0.04)
  borderSpec: Border.flat(Util.alpha(root.on ? root.tone : root.foreground, root.on ? 0.22 : 0.12), 1)

  Behavior on color { ColorAnimation { duration: Style.duration(200) } }

  Column {
    id: content
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.leftMargin: Style.space(12)
    anchors.rightMargin: Style.space(12)

    Item {
      width: parent.width
      height: Style.space(38)

      Text {
        id: glyph
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(20)
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: "󰔛"
        color: root.on ? root.tone : root.dim
        font.family: Style.font.family
        font.pixelSize: Style.font.title
      }

      Column {
        anchors.left: glyph.right
        anchors.leftMargin: Style.space(9)
        anchors.right: repeatSwitch.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(1)

        Item {
          width: parent.width
          height: title.implicitHeight

          Text {
            id: title
            width: Math.min(implicitWidth, parent.width)
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.t("schedule.title")
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.weight: Font.Medium
          }

          Text {
            anchors.left: title.right
            anchors.leftMargin: Style.space(8)
            anchors.baseline: title.baseline
            width: Math.min(implicitWidth, Math.max(0, parent.width - x))
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.detail
            color: root.counting ? root.clock.tone : root.dim
            font.family: Style.font.family
            font.pixelSize: root.counting ? Style.font.body : Style.font.bodySmall
            font.weight: root.counting ? Font.DemiBold : Font.Normal
          }
        }

        Text {
          width: parent.width
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: root.t("schedule." + root.repeats[root.previewed])
          color: root.dim
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      TriSwitch {
        id: repeatSwitch
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        position: root.position
        busy: !root.available
        opacity: root.available ? 1 : 0.45
        trackHeight: Math.max(18, Math.round(Style.spacing.controlHeight * 0.75))
        foreground: root.foreground
        accent: root.tone
        names: root.repeats.map(function(repeat) { return root.t("schedule." + repeat) })
        onSelected: function(position) {
          root.changed(root.repeats[position], root.pending > 0 ? root.pending : root.minutes)
        }
      }
    }

    Item {
      visible: root.on
      width: parent.width
      height: slider.implicitHeight + Style.space(4)
      enabled: root.available
      opacity: enabled ? 1 : 0.45

      QtObject {
        id: sliderColors
        readonly property color foreground: root.foreground
        readonly property color background: Commons.Color.popups.background
      }

      PanelSlider {
        id: slider
        anchors.left: parent.left
        anchors.right: valueText.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        bar: sliderColors
        fillColor: root.tone
        trackColor: Util.alpha(root.foreground, 0.15)
        minimum: 1
        maximum: 60
        step: 1
        integer: true
        value: root.pending > 0 ? root.pending : root.minutes
        onReleased: function(value) {
          var chosen = Math.round(value)
          if (chosen === root.minutes)
            return
          root.pending = chosen
          pendingTimer.restart()
          root.changed(root.repeat, chosen)
        }
        Accessible.role: Accessible.Slider
        Accessible.name: root.t("schedule.interval")
      }

      Text {
        id: valueText
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(widest.advanceWidth, implicitWidth)
        horizontalAlignment: Text.AlignRight
        textFormat: Text.PlainText
        text: root.duration(root.shownMinutes)
        color: root.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.DemiBold
      }

      // Keeps the slider from changing length with the number.
      TextMetrics {
        id: widest
        font: valueText.font
        text: root.duration(58)
      }
    }
  }

  // The backend did not take it: show the real value again.
  Timer {
    id: pendingTimer
    interval: 2000
    onTriggered: root.pending = 0
  }
}
