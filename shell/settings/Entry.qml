import QtQuick
import qs.ui
import qs.core

// 设置中的一行：左侧文字与说明，右侧放控件。
Item {
    id: root
    property string text
    property string note
    property string value
    property string key             // 搜索命中时据此定位
    property string symbol
    property string icon
    property color tint: Theme.gray
    property bool chevron: false
    property bool pickable: chevron
    property bool danger: false
    property bool checked: false
    property bool busy: false
    default property alias content: slot.data
    signal clicked
    width: parent?.width ?? 460
    implicitHeight: 2 * Math.ceil(Math.max(38, words.implicitHeight + 20, slot.implicitHeight + 14) / 2)
    opacity: enabled ? 1 : .45
    activeFocusOnTab: pickable
    Accessible.role: pickable ? Accessible.Button : Accessible.StaticText
    Accessible.name: text + (note ? "，" + note : "") + (value ? "，" + value : "")
    readonly property real lead: symbol || icon ? 42 : 10
    Hair { visible: root.y > 1; x: 10; width: parent.width - 20 }
    Plate { id: flash; anchors { fill: parent; margins: 2 } radius: 10; color: Theme.veil(Theme.accent, .22); opacity: 0
        SequentialAnimation on opacity { id: glow; running: false; NumberAnimation { to: 1; duration: 160 } PauseAnimation { duration: 700 } NumberAnimation { to: 0; duration: 500 } }
    }
    Connections { target: Desk; enabled: !!root.key; function onSettingsMark(key) { if (key === root.key) glow.restart() } }
    Plate { anchors { fill: parent; margins: 2 } radius: 10; color: tap.pressed ? Theme.fill2 : Theme.fill; visible: root.pickable && root.enabled && (hover.hovered || tap.pressed) }
    Ring { anchors.margins: 0; radius: 11; shown: root.activeFocus }
    Badge { visible: !!root.symbol; symbol: root.symbol; tint: root.tint; size: 22; x: 10; anchors.verticalCenter: parent.verticalCenter }
    AppIcon { visible: !!root.icon; icon: root.icon; size: 24; x: 9; anchors.verticalCenter: parent.verticalCenter }
    Column {
        id: words
        anchors { left: parent.left; leftMargin: root.lead; right: tail.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
        spacing: 2
        Label { width: parent.width; text: root.text; color: root.danger ? Theme.red : Theme.ink }
        Label { visible: !!root.note; width: parent.width; text: root.note; size: 11; color: Theme.ink2; wrapMode: Text.Wrap; maximumLineCount: 4; lineHeight: 1.2 }
    }
    Row {
        id: tail
        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
        spacing: 8
        Label { visible: !!root.value; text: root.value; color: Theme.ink2; digits: true; anchors.verticalCenter: parent.verticalCenter }
        Spinner { visible: root.busy; size: 15; anchors.verticalCenter: parent.verticalCenter }
        Symbol { visible: root.checked; name: "check"; size: 14; color: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
        Row { id: slot; spacing: 8; anchors.verticalCenter: parent.verticalCenter }
        Symbol { visible: root.chevron; name: "right"; size: 12; color: Theme.ink3; weight: 1.2; anchors.verticalCenter: parent.verticalCenter }
    }
    HoverHandler { id: hover; enabled: root.pickable }
    TapHandler { id: tap; enabled: root.pickable; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.clicked() }
    Keys.onReturnPressed: if (pickable) root.clicked()
    Keys.onSpacePressed: if (pickable) root.clicked()
}
