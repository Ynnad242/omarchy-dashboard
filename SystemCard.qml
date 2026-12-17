import QtQuick
import qs.Commons

// The machine: CPU, GPU, memory, disk and temperature gauges, and the mouse
// Hubless manages. Temperatures show when the PC reports them.
GlassCard {
  id: card

  property var system: ({})
  readonly property var mouse: system.mouse || null

  title: "System"
  icon: ""
  iconColor: t.cyan

  Item {
    anchors.fill: parent

    // The rings, as big as the card allows: whichever grid of rows and
    // columns gives the biggest ones.
    Item {
      id: rings
      width: parent.width
      height: parent.height - (card.mouse ? card.t.px(62) + card.t.px(12) : 0) - (temps.visible ? temps.height + card.t.px(12) : 0)
      readonly property real g: card.t.px(14)
      readonly property var fit: {
        var w = width, h = height, g = rings.g, best = null
        var n = rings.items.length
        for (var c = 1; c <= n; c++) {
          var o = { cols: c, rows: Math.ceil(n / c) }, d = Math.min((w - g * (o.cols - 1)) / o.cols, (h - g * (o.rows - 1)) / o.rows)
          if (!best || d > best.d + 0.5) best = { cols: o.cols, rows: o.rows, d: d }
        }
        best.d = Math.max(card.t.px(48), Math.min(best.d, card.t.px(170)))
        return best
      }
      // Top-left of ring i, centered in the area; a lone last ring is centered too.
      function pos(i) {
        var f = fit, col = i % f.cols, row = Math.floor(i / f.cols)
        var inRow = Math.min(f.cols, rings.items.length - row * f.cols)
        var rowW = inRow * f.d + (inRow - 1) * g
        var totalH = f.rows * f.d + (f.rows - 1) * g
        return { x: (width - rowW) / 2 + col * (f.d + g), y: (height - totalH) / 2 + row * (f.d + g) }
      }
      readonly property var items: {
        var a = [{ v: card.system.cpu || 0, l: "CPU" }]
        if (card.system.gpu !== undefined && card.system.gpu >= 0) a.push({ v: card.system.gpu, l: "GPU" })
        a.push({ v: card.system.ram || 0, l: "RAM" }, { v: card.system.disk || 0, l: "Disk" })
        return a
      }
      Repeater {
        model: rings.items.length
        Ring {
          required property int index
          readonly property var p: rings.pos(index)
          t: card.t
          x: p.x; y: p.y
          width: rings.fit.d; height: width
          readonly property var it: rings.items[index] || ({ v: 0, l: "" })
          value: it.v
          label: it.l
          color: card.t.text
          progress: card.ease(card.progress * 1.3 - 0.1 * index)
        }
      }
    }

    // Temperatures, when the PC reports them: warm is yellow, hot is red.
    Row {
      id: temps
      readonly property var list: [{ l: "CPU", v: card.system.cpuTemp || 0 }, { l: "GPU", v: card.system.gpuTemp || 0 }].filter(function(x) { return x.v > 0 })
      visible: list.length > 0
      anchors.horizontalCenter: parent.horizontalCenter
      y: rings.height + card.t.px(12)
      height: card.t.px(32)
      spacing: card.t.px(8)
      opacity: card.ease(card.progress * 1.5 - 0.3)
      Repeater {
        model: temps.list.length
        Rectangle {
          required property int index
          readonly property var it: temps.list[index] || ({ l: "", v: 0 })
          readonly property color heat: it.v >= 85 ? card.t.red : it.v >= 70 ? card.t.yellow : card.t.textDim
          width: Math.min(card.t.px(120), ((card.width - card.t.px(48)) - card.t.px(8) * (temps.list.length - 1)) / temps.list.length)
          height: temps.height
          radius: card.t.radiusSmall
          color: card.t.glassInset
          InsetShade { t: card.t }
          Row {
            anchors.centerIn: parent
            spacing: card.t.px(6)
            JText { t: card.t; anchors.verticalCenter: parent.verticalCenter; text: String.fromCodePoint(0xF050F); size: 13; color: heat }
            JText { t: card.t; anchors.verticalCenter: parent.verticalCenter; text: it.l; size: 11; color: card.t.textDim }
            JText { t: card.t; anchors.verticalCenter: parent.verticalCenter; text: it.v + "\u00b0"; size: 13; font.weight: Font.Bold; color: it.v >= 70 ? heat : card.t.text
                    font.features: { "tnum": 1 } }
          }
          Accessible.name: it.l + " temperature " + it.v + " degrees"
        }
      }
    }

    // Hubless: the mouse, its battery and DPI.
    Rectangle {
      visible: !!card.mouse
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: card.t.px(62)
      radius: card.t.radiusSmall
      color: card.t.glassInset
      InsetShade { t: card.t }
      border.width: 1
      border.color: card.t.inkA(mh.hovered ? 0.14 : 0.06)
      opacity: card.ease(card.progress * 1.5 - 0.3)

      Rectangle {
        id: micon
        x: card.t.px(10)
        anchors.verticalCenter: parent.verticalCenter
        width: card.t.px(32); height: width
        radius: card.t.px(9)
        color: card.t.glassInset
        InsetShade { t: card.t }
        JText { t: card.t; anchors.centerIn: parent; text: String.fromCodePoint(0xF037D); size: 15; color: card.t.green }
      }
      JText {
        id: mname
        t: card.t
        anchors.left: micon.right
        anchors.leftMargin: card.t.px(12)
        anchors.right: parent.right
        anchors.rightMargin: card.t.px(12)
        y: card.t.px(11)
        text: card.mouse ? card.mouse.name : ""
        size: 11
        font.weight: Font.DemiBold
      }
      JText {
        id: mmeta
        t: card.t
        anchors.left: mname.left
        anchors.top: mname.bottom
        anchors.topMargin: card.t.px(2)
        text: card.mouse ? card.mouse.dpi + " DPI  ·  " + card.mouse.profile : ""
        size: 9
        color: card.t.textFaint
      }
      // Battery bar
      Rectangle {
        anchors.left: mname.left
        anchors.right: batt.left
        anchors.rightMargin: card.t.px(8)
        anchors.top: mmeta.bottom
        anchors.topMargin: card.t.px(4)
        height: card.t.px(4)
        radius: height / 2
        color: card.t.inkA(0.07)
        Rectangle {
          height: parent.height
          radius: height / 2
          readonly property real pct: card.mouse ? card.mouse.battery / 100 : 0
          width: parent.width * pct * card.ease(card.progress * 1.4 - 0.3)
          color: pct > 0.25 ? card.t.green : card.t.red
        }
      }
      JText {
        id: batt
        t: card.t
        anchors.right: parent.right
        anchors.rightMargin: card.t.px(12)
        anchors.verticalCenter: mmeta.bottom
        anchors.verticalCenterOffset: card.t.px(7)
        text: card.mouse ? card.mouse.battery + "%" : ""
        size: 9
        color: card.t.textDim
      }
      HoverHandler { id: mh; cursorShape: Qt.PointingHandCursor }
    }
  }
}
