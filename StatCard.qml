import QtQuick
import qs.Commons

// One metric across the top: a quiet label, the number, the change against
// a reference in plain colored text, and a thin trend line. Color appears
// only when it means something (up/down). `ticker` cycles the watchlist.
GlassCard {
  id: stat

  property var model: ({})
  property var ticker: model.ticker || []
  property int tickerIndex: 0
  signal clicked()

  // Trend lines are neutral unless the metric itself is a gain or loss.
  // The watchlist's chart fills the tile: edge to edge, under the number,
  // at whatever size the card is.
  readonly property bool bigChart: ticker.length > 0
  // The stock on show: the number, the chart and the ticker all follow it.
  readonly property var cur: ticker.length > 0 ? ticker[tickerIndex % ticker.length] : null
  readonly property real shownValue: cur ? cur.change : (model.value || 0)
  readonly property var shownSpark: cur && cur.spark && cur.spark.length > 1 ? cur.spark : (model.spark || [])
  readonly property color lineColor: cur ? (cur.change >= 0 ? t.green : t.red)
    : model.tone === "green" || model.tone === "red" ? t.tone(model.tone) : t.textDim

  function format(kind, v) {
    switch (kind) {
      case "duration":
        var m = Math.round(v)
        return m < 60 ? m + "m" : Math.floor(m / 60) + "h " + (m % 60 < 10 ? "0" : "") + (m % 60) + "m"
      case "fraction":
        return Math.round(v) + " / " + (model.total || 0)
      case "text":
        return model.text || "—"
      case "percent":
        return (v >= 0 ? "+" : "") + v.toFixed(2) + "%"
      default:
        return String(Math.round(v))
    }
  }

  Item {
    anchors.fill: parent

    JText {
      id: label
      t: stat.t
      anchors.left: parent.left
      anchors.right: stat.bigChart ? tickBox.left : parent.right
      anchors.rightMargin: stat.bigChart ? stat.t.px(8) : 0
      anchors.top: parent.top
      text: stat.model.title || ""
      size: 13
      font.weight: Font.DemiBold
      color: stat.t.textDim
    }

    JText {
      id: value
      t: stat.t
      anchors.left: parent.left
      anchors.top: label.bottom
      anchors.topMargin: stat.t.px(12)
      text: stat.format(stat.model.kind, stat.shownValue * stat.ease(stat.progress * 1.25))
      size: stat.model.kind === "text" ? 20 : 28
      font.weight: Font.DemiBold
      color: stat.model.kind === "text" ? stat.t.textFaint : stat.cur ? stat.lineColor : stat.t.text
    }

    // Change, as plain text: "↓ 8% vs your average".
    JText {
      id: delta
      visible: stat.model.delta !== undefined && stat.ticker.length === 0
      anchors.left: parent.left
      anchors.bottom: parent.bottom
      readonly property bool good: (stat.model.delta || 0) >= 0 ? !stat.model.lowerIsBetter : !!stat.model.lowerIsBetter
      t: stat.t
      // No arrow for "no change": "Same as yesterday" rather than "↑ 0 vs yesterday".
      text: (stat.model.delta || 0) === 0 ? "Same " + String(stat.model.deltaLabel || "").replace(/^vs /, "as ")
        : ((stat.model.delta || 0) > 0 ? "↑ " : "↓ ") + Math.abs(stat.model.delta || 0) + (stat.model.deltaUnit || "") + "  " + (stat.model.deltaLabel || "")
      size: 11
      color: (stat.model.delta || 0) === 0 ? stat.t.textFaint : good ? stat.t.green : stat.t.red
    }

    // A short note under the number, when there's no change to show.
    JText {
      visible: !!stat.model.note && stat.model.delta === undefined && stat.ticker.length === 0
      anchors.left: parent.left
      anchors.bottom: parent.bottom
      t: stat.t
      text: stat.model.note || ""
      size: 11
      color: stat.t.yellow
    }

    // Watchlist ticker
    Item {
      id: tickBox
      visible: stat.ticker.length > 0
      // Top right, level with the title, so the chart has the rest.
      anchors.right: parent.right
      anchors.verticalCenter: label.verticalCenter
      width: Math.min(parent.width * 0.55, tickText.implicitWidth)
      height: stat.t.px(16)
      clip: true

      JText {
        id: tickText
        t: stat.t
        width: parent.width
        height: parent.height
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        size: 11
        property var row: stat.ticker.length > 0 ? stat.ticker[stat.tickerIndex % stat.ticker.length] : null
        text: row ? row.sym + "  " + row.price.toFixed(2) : ""
        font.weight: Font.DemiBold
        color: !row ? stat.t.textFaint : stat.t.text
      }

      SequentialAnimation {
        id: tickSwap
        ParallelAnimation {
          NumberAnimation { target: tickText; property: "opacity"; to: 0; duration: Style.duration(140) }
          NumberAnimation { target: value; property: "opacity"; to: 0; duration: Style.duration(140) }
          NumberAnimation { target: bigSpark; property: "opacity"; to: 0; duration: Style.duration(140) }
        }
        ScriptAction { script: stat.tickerIndex++ }
        ParallelAnimation {
          NumberAnimation { target: tickText; property: "opacity"; to: 1; duration: Style.duration(180) }
          NumberAnimation { target: value; property: "opacity"; to: 1; duration: Style.duration(180) }
          NumberAnimation { target: bigSpark; property: "opacity"; to: 1; duration: Style.duration(180) }
        }
      }
      Timer {
        interval: 6000
        repeat: true
        running: stat.shown && stat.ticker.length > 1
        onTriggered: tickSwap.restart()
      }
    }

    Sparkline {
      id: bigSpark
      visible: stat.bigChart
      z: -1
      readonly property real side: stat.t.swiss ? 0 : stat.pad
      x: -side + 1
      y: value.y + value.height * 0.55
      width: stat.width - 2
      height: parent.height - y + side - 1
      cornerRadius: Math.max(0, stat.t.radius - 1)
      values: stat.shownSpark
      color: stat.lineColor
      lineWidth: 2
      progress: stat.progress
    }

    TapHandler { onTapped: stat.clicked() }
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    Sparkline {
      visible: !stat.bigChart
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      width: Math.min(stat.t.px(110), parent.width * 0.42)
      height: stat.t.px(36)
      values: stat.model.spark || []
      color: stat.lineColor
      lineWidth: 1.5
      progress: stat.progress
    }
  }
}
