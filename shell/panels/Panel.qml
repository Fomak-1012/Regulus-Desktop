import QtQuick
import qs.ui

// 二级面板骨架：标题行、内容、底部设置入口。在控制中心内展开时带返回。
FocusScope {
    id: root
    property string title
    property bool nested: false
    property string footer
    property real limit: 560
    default property alias content: column.data
    property alias trailing: tail.data
    signal back
    signal foot
    implicitHeight: Math.min(limit, head.height + column.implicitHeight + (footer ? 47 : 10))
    implicitWidth: 300
    Item {
        id: head
        width: parent.width; height: 44
        Item {
            id: arrow
            visible: root.nested
            width: 26; height: 26; x: 9; anchors.verticalCenter: parent.verticalCenter
            activeFocusOnTab: visible
            Plate { anchors.fill: parent; radius: 13; smoothing: 0; color: Theme.fill2; opacity: near.hovered ? 1 : .6 }
            Symbol { name: "left"; size: 13; weight: 1.2; anchors.centerIn: parent; anchors.horizontalCenterOffset: -1 }
            Ring { radius: 13; smoothing: 0; shown: arrow.activeFocus }
            HoverHandler { id: near }
            TapHandler { onTapped: root.back() }
            Keys.onReturnPressed: root.back()
            Keys.onSpacePressed: root.back()
            Accessible.role: Accessible.Button; Accessible.name: "返回"
        }
        Label { x: root.nested ? 44 : 18; height: parent.height; text: root.title; weight: Font.Bold; size: 13.5 }
        Row { id: tail; anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter } spacing: 8 }
    }
    Scroll {
        y: head.height; width: parent.width
        height: parent.height - y - (root.footer ? 41 : 6)
        contentHeight: column.implicitHeight
        contentWidth: width
        Column { id: column; x: 8; width: parent.width - 16 }
    }
    Hair { visible: !!root.footer; x: 18; width: parent.width - 36; y: parent.height - 41 }
    ListRow { visible: !!root.footer; x: 8; width: parent.width - 16; y: parent.height - 37; implicitHeight: 30; text: root.footer; onClicked: root.foot() }
    Keys.onPressed: e => { if (nested && (e.key === Qt.Key_Left || e.key === Qt.Key_Backspace) || nested && e.key === Qt.Key_Escape) { root.back(); e.accepted = true } }
}
