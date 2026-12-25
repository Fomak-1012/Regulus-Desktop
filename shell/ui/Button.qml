import QtQuick

// 按钮。普通、强调、危险三种语气；capsule 用于对话框与大按钮。
Item {
    id: root
    property string text
    property string symbol
    property bool prominent: false
    property bool danger: false
    property bool capsule: false
    property bool bare: false           // 无底，仅悬停显示
    property bool onGlass: false
    property bool busy: false
    property real symbolSize: capsule ? 15 : 14
    readonly property bool hovered: hover.hovered
    readonly property alias pressed: tap.pressed
    signal clicked
    implicitHeight: capsule ? 32 : 24
    implicitWidth: Math.max(text ? 58 : height, row.implicitWidth + (text ? (capsule ? 32 : 22) : 0))
    activeFocusOnTab: true
    opacity: enabled ? 1 : .42
    Accessible.role: Accessible.Button
    Accessible.name: text || symbol
    readonly property color ink: prominent ? Theme.accentInk : danger ? Theme.red : onGlass ? Theme.onGlass : bare ? Theme.ink : Theme.ink
    Plate {
        anchors.fill: parent
        radius: root.capsule ? height / 2 : root.text ? 7 : height / 2
        color: root.prominent ? (root.danger ? Theme.red : Theme.pick) : root.bare ? (root.hovered || root.pressed ? Theme.fill2 : "transparent") : root.onGlass ? "#2effffff" : Theme.control
        colorEnd: root.prominent ? (root.danger ? Qt.darker(Theme.red, 1.12) : Theme.pickEnd) : color
        border: root.prominent || root.bare || root.onGlass ? "transparent" : Theme.dark ? "#1fffffff" : "#24000000"
        borderWidth: root.prominent || root.bare || root.onGlass ? 0 : .7
        shadow: root.prominent || root.bare || root.onGlass || Theme.dark ? 0 : .09
        shadowSize: 3
        shadowY: 1
        smoothing: root.capsule || !root.text ? 0 : 1
    }
    Plate {
        anchors.fill: parent
        radius: root.capsule ? height / 2 : root.text ? 7 : height / 2
        smoothing: root.capsule || !root.text ? 0 : 1
        color: Theme.dark && !root.prominent ? "#26ffffff" : "#1f000000"
        visible: root.pressed
    }
    Ring { radius: root.capsule ? height / 2 : root.text ? 7 : height / 2; shown: root.activeFocus }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Symbol { visible: !!root.symbol && !root.busy; name: root.symbol; size: root.symbolSize; color: root.prominent || root.danger || root.onGlass ? root.ink : Theme.glyph; anchors.verticalCenter: parent.verticalCenter }
        Spinner { visible: root.busy; size: 14; color: root.ink; anchors.verticalCenter: parent.verticalCenter }
        Label { visible: !!root.text; text: root.text; color: root.prominent && root.danger ? "white" : root.ink; weight: root.prominent || root.capsule ? Font.Medium : Font.Normal; anchors.verticalCenter: parent.verticalCenter }
    }
    HoverHandler { id: hover }
    TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { root.clicked() } }
    Keys.onSpacePressed: root.clicked()
    Keys.onReturnPressed: root.clicked()
    Keys.onEnterPressed: root.clicked()
}
