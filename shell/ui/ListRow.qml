import QtQuick

// 面板与设置中的一行：图标徽标、标题、说明、状态。
Item {
    id: root
    property string text
    property string note
    property string value
    property string symbol
    property string icon
    property string trailing
    property bool active: false
    property bool busy: false
    property bool badge: true
    property bool danger: false
    property bool pickable: true
    property color tint: Theme.accent
    default property alias content: slot.data
    signal clicked
    readonly property bool hovered: hover.hovered
    width: parent?.width ?? 280
    implicitHeight: note ? 42 : 34
    activeFocusOnTab: pickable
    opacity: enabled ? 1 : .45
    Accessible.role: Accessible.Button
    Accessible.name: text + (note ? "，" + note : "")
    Plate { anchors.fill: parent; radius: 9; color: tap.pressed ? Theme.fill2 : Theme.fill; visible: root.pickable && root.enabled && (hover.hovered || tap.pressed) }
    Ring { radius: 9; shown: root.activeFocus }
    Plate {
        visible: !!root.symbol && root.badge
        width: 26; height: 26; radius: 13; smoothing: 0
        x: 8; anchors.verticalCenter: parent.verticalCenter
        color: root.active ? root.tint : Theme.fill2
        Behavior on color { ColorAnimation { duration: Theme.quick } }
    }
    Symbol { visible: !!root.symbol; name: root.symbol; size: root.badge ? 15 : 16; color: root.badge && root.active ? "white" : root.danger ? Theme.red : Theme.glyph; x: 21 - width / 2; anchors.verticalCenter: parent.verticalCenter }
    AppIcon { visible: !!root.icon; icon: root.icon; size: 24; x: 9; anchors.verticalCenter: parent.verticalCenter }
    Column {
        anchors { left: parent.left; leftMargin: root.symbol || root.icon ? 43 : 12; right: tail.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
        Label { width: parent.width; text: root.text; color: root.danger ? Theme.red : Theme.ink; weight: root.active ? Font.Medium : Font.Normal }
        Label { visible: !!root.note; width: parent.width; text: root.note; size: 11; color: Theme.ink2 }
    }
    Row {
        id: tail
        anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
        spacing: 8
        Label { visible: !!root.value; text: root.value; color: Theme.ink2; digits: true; anchors.verticalCenter: parent.verticalCenter }
        Row { id: slot; spacing: 8; anchors.verticalCenter: parent.verticalCenter }
        Spinner { visible: root.busy; size: 15; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
        Symbol { visible: !!root.trailing && !root.busy; name: root.trailing; size: 13; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
    }
    HoverHandler { id: hover; enabled: root.pickable }
    TapHandler { id: tap; enabled: root.pickable; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.clicked() }
    Keys.onReturnPressed: root.clicked()
    Keys.onSpacePressed: root.clicked()
}
