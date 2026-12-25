import QtQuick

// 单行输入。输入法预编辑由 TextInput 原生处理。
Item {
    id: root
    property alias text: input.text
    property alias input: input
    property string hint
    property string symbol
    property bool capsule: false
    property bool clearable: true
    property real size: Theme.body
    signal accepted
    implicitWidth: 180; implicitHeight: 28
    Plate {
        anchors.fill: parent
        radius: root.capsule ? height / 2 : 8; smoothing: root.capsule ? 0 : 1
        color: Theme.dark ? "#1cffffff" : root.capsule ? "#12000000" : "white"
        border: root.capsule ? "transparent" : Theme.dark ? "#24ffffff" : "#24000000"; borderWidth: .7
    }
    Plate { anchors { fill: parent; margins: -2.5 } radius: root.capsule ? height / 2 : 10; smoothing: root.capsule ? 0 : 1; color: "transparent"; border: Theme.veil(Theme.accent, .5); borderWidth: 3; visible: input.activeFocus && !root.capsule }
    Symbol { id: icon; visible: !!root.symbol; name: root.symbol; size: 14; color: Theme.ink2; x: 9; anchors.verticalCenter: parent.verticalCenter }
    TextInput {
        id: input
        anchors { left: root.symbol ? icon.right : parent.left; leftMargin: root.symbol ? 6 : 10; right: parent.right; rightMargin: root.clearable && text ? 26 : 10; verticalCenter: parent.verticalCenter }
        color: Theme.ink
        selectionColor: Theme.veil(Theme.accent, .35); selectedTextColor: Theme.ink
        font.family: Theme.sans; font.pixelSize: root.size; font.hintingPreference: Font.PreferNoHinting
        renderType: Text.NativeRendering
        selectByMouse: true; clip: true
        onAccepted: root.accepted()
        Label { anchors.fill: parent; text: root.hint; color: Theme.ink3; size: root.size; visible: !input.text && !input.preeditText }
    }
    Symbol {
        visible: root.clearable && !!input.text
        name: "close-circle"; size: 14; color: Theme.ink3; cut: Theme.window
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        TapHandler { onTapped: { input.clear(); input.forceActiveFocus() } }
    }
}
