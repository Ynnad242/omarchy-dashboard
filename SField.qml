import QtQuick

// A one-line text field in the dashboard's style. `label` sits above the box
// (the placeholder is only an example, never the label). `error` turns the
// border red and says what went wrong under it. `secret` hides what's typed
// (for passwords and keys); nothing typed is ever logged or saved by this.
Item {
  id: f

  property var t
  property alias text: input.text
  property string label: ""
  property string placeholder: ""
  property string accessibleName: label
  property string error: ""
  property bool secret: false
  property int maxLength: 200
  signal submitted(string text)
  signal accepted()

  width: t.px(240)
  height: col.height

  function clear() { input.text = "" }
  function focusInput() { input.forceActiveFocus() }

  Column {
    id: col
    width: parent.width
    spacing: f.t.px(6)

    JText {
      visible: f.label.length > 0
      t: f.t
      text: f.label
      size: 11
      font.weight: Font.DemiBold
      color: f.t.textDim
    }
    Rectangle {
      id: box
      width: parent.width
      height: f.t.px(32)
      radius: f.t.radiusSmall
      color: f.t.glassInset
      border.width: f.error ? 1.5 : 1
      border.color: f.error ? f.t.red : input.activeFocus ? f.t.accent : f.t.border
      InsetShade { t: f.t }

      TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: f.t.px(12)
        anchors.rightMargin: f.t.px(12)
        verticalAlignment: TextInput.AlignVCenter
        color: f.t.text
        font.family: f.t.font
        font.pixelSize: f.t.px(13)
        selectionColor: f.t.alpha(f.t.accent, 0.35)
        echoMode: f.secret ? TextInput.Password : TextInput.Normal
        passwordCharacter: "•"
        inputMethodHints: f.secret ? Qt.ImhSensitiveData | Qt.ImhNoPredictiveText : Qt.ImhNone
        clip: true
        maximumLength: f.maxLength
        activeFocusOnTab: true
        Accessible.role: Accessible.EditableText
        Accessible.name: f.accessibleName
        Accessible.description: f.error
        Accessible.passwordEdit: f.secret
        onEditingFinished: f.submitted(text)
        Keys.onReturnPressed: f.accepted()
        Keys.onEnterPressed: f.accepted()
        JText {
          anchors.fill: parent
          visible: !input.text.length
          t: f.t
          text: f.placeholder
          size: 13
          color: f.t.textFaint
        }
      }
    }
    SError { t: f.t; width: parent.width; text: f.error }
  }
}
