import QtQuick

// An error message: a red mark and a sentence that says what went wrong and
// what to do about it. Hidden when there's no text.
Item {
  id: e

  property var t
  property string text: ""

  visible: text.length > 0
  height: visible ? Math.max(mark.height, msg.implicitHeight) : 0

  Rectangle {
    id: mark
    width: e.t.px(15); height: width; radius: width / 2
    y: Math.max(0, (msg.lineHeight * msg.font.pixelSize - height) / 2) + e.t.px(1)
    color: e.t.red
    JText { anchors.centerIn: parent; t: e.t; text: "!"; size: 9; font.weight: Font.Bold; color: e.t.base }
  }
  JText {
    id: msg
    t: e.t
    anchors.left: mark.right
    anchors.leftMargin: e.t.px(8)
    anchors.right: parent.right
    text: e.text
    size: 11
    color: e.t.red
    wrapMode: Text.Wrap
    elide: Text.ElideNone
    lineHeight: 1.2
    Accessible.role: Accessible.AlertMessage
  }
}
