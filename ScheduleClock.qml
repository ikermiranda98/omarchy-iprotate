import QtQuick

// Countdown to the next scheduled change. One per bar, so the icon, the panel's
// planet and the counter move together. The ring blinks every two seconds in
// green, in yellow for the last fifth of the wait and in red for the last
// twentieth; in the last twenty seconds it blinks fast until the change.
Item {
  id: root

  property bool on: false
  property int minutes: 30
  // Epoch, in seconds, of the next change; 0 when none is due.
  property double next: 0
  // The IP is changing or there is no connection: keep counting, don't blink.
  property bool held: false
  // Someone is reading the counter: tick every second.
  property bool detailed: false

  property color green: "#9ece6a"
  readonly property color yellow: "#f5d04e"
  readonly property color red: "#f4505e"

  // Milliseconds left at the last tick, below zero once it is due.
  property double remaining: 0
  readonly property bool counting: on && next > 0
  readonly property int seconds: Math.max(0, Math.round(remaining / 1000))
  readonly property real share: remaining / (Math.max(1, minutes) * 60000)
  readonly property bool fast: remaining <= 20000
  // Something that is long overdue is waiting for WARP, not about to happen.
  readonly property bool blinking: counting && !held && remaining > -5000
  readonly property color tone: share <= 0.05 ? red : share <= 0.2 ? yellow : green

  signal blinked(bool fast)

  function pad(value) { return (value < 10 ? "0" : "") + value }
  readonly property string text: pad(Math.floor(seconds / 60)) + ":" + pad(seconds % 60)

  // Ticks fall on whole steps of the time left, whatever the timer drifts.
  function update() {
    timer.stop()
    if (!root.counting) {
      root.remaining = 0
      return
    }
    var exact = root.next * 1000 - Date.now()
    root.remaining = Math.round(exact / 100) * 100
    if (root.remaining <= -5000)
      return
    var step = root.fast ? 500 : root.detailed ? 1000 : 2000
    var wait = ((exact % step) + step) % step
    timer.interval = wait < 60 ? wait + step : wait
    timer.start()
  }

  onCountingChanged: update()
  onNextChanged: update()
  onDetailedChanged: update()
  Component.onCompleted: update()

  Timer {
    id: timer
    onTriggered: {
      root.update()
      if (root.blinking && (root.fast || root.seconds % 2 === 0))
        root.blinked(root.fast)
    }
  }
}
