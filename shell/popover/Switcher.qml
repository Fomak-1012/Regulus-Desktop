import QtQuick
import qs.ui
import qs.core

// 应用切换器的界面。候选、选中项与确认都在 Desk，按最近使用排序，松开 Alt 即切换。
FocusScope {
    id: root
    property real phase: 0
    anchors.fill: parent
    readonly property real side: Math.min(102, (root.width - 160) / Math.max(1, Desk.rack.length) - 16)
    Glass {
        preset: Theme.panel
        anchors.centerIn: parent
        width: Math.max(180, row.width + 40); height: root.side + 72
        radius: 38
        opacity: root.phase
        Label { visible: !Desk.rack.length; anchors.centerIn: parent; text: "没有打开的应用"; color: Theme.ink2 }
        Plate { visible: Desk.rack.length > 0; width: root.side + 16; height: root.side + 16; radius: 30; color: Theme.fill2; y: row.y - 8; x: row.x + Desk.aim * (root.side + 16); Behavior on x { NumberAnimation { duration: Theme.quick; easing.type: Easing.OutCubic } } }
        Row {
            id: row
            x: 20; y: 22
            Repeater {
                model: Desk.rack
                Item {
                    required property string modelData
                    required property int index
                    width: root.side + 16; height: root.side
                    AppIcon { icon: Apps.info(modelData)?.icon ?? modelData; size: root.side * .92; anchors.centerIn: parent }
                    MouseArea { anchors.fill: parent; hoverEnabled: true; property bool moved: false; onPositionChanged: { if (moved) Desk.aim = index; moved = true } onClicked: { Desk.aim = index; Desk.commit() } }
                }
            }
        }
        Label {
            y: root.side + 36; text: Apps.info(Desk.rack[Desk.aim])?.name ?? ""
            weight: Font.DemiBold; size: 13.5
            x: Math.max(14, Math.min(parent.width - width - 14, row.x + Desk.aim * (root.side + 16) + (root.side + 16) / 2 - width / 2))
        }
    }
    Keys.onPressed: e => {
        e.accepted = true
        if (e.key === Qt.Key_Escape) Desk.close()
        else if (e.key === Qt.Key_Right || e.key === Qt.Key_Tab) Desk.cycle(1)
        else if (e.key === Qt.Key_Left || e.key === Qt.Key_Backtab) Desk.cycle(-1)
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Space) Desk.commit()
        else if (e.key === Qt.Key_Q) { const id = Desk.rack[Desk.aim]; Apps.windowsOf(id).forEach(w => w.close()); Desk.rack = Desk.rack.filter(x => x !== id); Desk.aim = Math.min(Desk.aim, Math.max(0, Desk.rack.length - 1)) }
        else e.accepted = false
    }
    Keys.onReleased: e => { if (e.key === Qt.Key_Alt || e.key === Qt.Key_Meta) { Desk.commit(); e.accepted = true } }
}
