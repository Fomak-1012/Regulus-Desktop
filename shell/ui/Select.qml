import QtQuick

// 弹出式选择。点按后在当前位置展开菜单，选中项对齐。
Item {
    id: root
    property var model: []              // [{text, value, enabled}]
    property var value
    signal picked(var value)
    readonly property var current: model.find(m => m.value === value) ?? null
    implicitHeight: 24
    implicitWidth: label.implicitWidth + 34
    activeFocusOnTab: true
    opacity: enabled ? 1 : .42
    Accessible.role: Accessible.ComboBox
    Accessible.name: current?.text ?? ""
    Plate { anchors.fill: parent; radius: 7; color: hover.hovered || tap.pressed ? Theme.fill2 : "transparent" }
    Ring { radius: 9; shown: root.activeFocus }
    Label { id: label; text: root.current?.text ?? "未设置"; color: Theme.ink; anchors { right: parent.right; rightMargin: 26; verticalCenter: parent.verticalCenter } }
    Plate {
        width: 16; height: 16; radius: 5
        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
        color: Theme.fill2
        Symbol { name: "updown"; size: 11; anchors.centerIn: parent }
    }
    HoverHandler { id: hover }
    function open() {
        Menus.open(root, root.model.map(m => ({text: m.text, enabled: m.enabled !== false, checked: m.value === root.value, action: () => root.picked(m.value)})), {over: Math.max(0, root.model.indexOf(root.current)), right: true})
    }
    TapHandler { id: tap; onTapped: root.open() }
    Keys.onSpacePressed: open()
    Keys.onDownPressed: open()
}
