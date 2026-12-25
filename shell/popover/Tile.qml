import QtQuick
import qs.ui

// 控制中心模块。圆形为开关，胶囊为图标加文字，矩形承载滑块或媒体。
Glass {
    id: root
    property string symbol
    property string text
    property string note
    property string tip
    property bool on: false
    property bool round: false
    property bool stop: true            // 参与键盘移动
    property color tint: Theme.accent
    property string detail
    signal toggled
    signal expand
    preset: Theme.tile
    width: round ? Theme.unit : Theme.unit * 2 + Theme.gap
    height: Theme.unit
    radius: height / 2; smoothing: 0
    lift: tap.pressed ? .10 : 0
    activeFocusOnTab: stop
    property real show: 1
    opacity: (enabled ? 1 : .55) * show
    Accessible.role: Accessible.CheckBox
    Accessible.name: (tip || text) + (note ? "，" + note : "")
    Accessible.checked: on
    // 圆形开启时整块变白，胶囊只点亮图标圆
    Plate { visible: opacity > 0; opacity: root.round && root.on ? 1 : 0; anchors.fill: parent; radius: height / 2; smoothing: 0; color: "white"; Behavior on opacity { NumberAnimation { duration: Theme.still ? 0 : 180 } } }
    Symbol { visible: root.round; name: root.symbol; size: 25; anchors.centerIn: parent; color: root.on ? root.tint : Theme.onGlass }
    Item {
        visible: !root.round && !!root.symbol
        width: 36; height: 36; x: 14; y: 14
        Plate { anchors.fill: parent; radius: 18; smoothing: 0; color: root.on ? "white" : "#2effffff"; Behavior on color { ColorAnimation { duration: Theme.still ? 0 : 180 } } }
        Symbol { name: root.symbol; size: 20; anchors.centerIn: parent; color: root.on ? root.tint : Theme.onGlass }
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.toggled() }
    }
    Column {
        visible: !root.round && !!root.text
        x: 58; width: parent.width - 66; anchors.verticalCenter: parent.verticalCenter
        spacing: 0
        Label { width: parent.width; text: root.text; weight: Font.DemiBold; color: Theme.onGlass }
        Label { visible: !!root.note; width: parent.width; text: root.note; size: 11.5; color: Theme.onGlass2 }
    }
    Ring { radius: root.radius; smoothing: root.smoothing; shown: root.activeFocus }
    readonly property alias hovered: hover.hovered
    HoverHandler { id: hover }
    TapHandler {
        id: tap
        enabled: !!root.symbol
        acceptedButtons: Qt.LeftButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: p => { if (root.round) root.toggled(); else if (p.position.x > 52) { if (root.detail) root.expand(); else root.toggled() } }
        onLongPressed: if (root.detail) root.expand()
    }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (root.detail) root.expand() }
    Keys.onReturnPressed: root.toggled()
    Keys.onSpacePressed: root.toggled()
    Keys.onMenuPressed: if (root.detail) root.expand()
}
