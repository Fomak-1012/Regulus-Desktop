import QtQuick
import qs.ui
import qs.core

// 菜单栏状态项与程序坞叠放的面板。从触发点展开，切换时沿水平方向滑到新位置。
FocusScope {
    id: root
    property real phase: 0
    anchors.fill: parent
    readonly property var at: Desk.popup === "panel" ? Desk.detail : last
    property var last: ({})
    onAtChanged: if (at.kind) last = at
    readonly property bool stack: at.kind === "stack"
    readonly property var files: ({battery: "Battery", network: "Network", sound: "Sound", bluetooth: "Bluetooth", display: "Display", input: "Input", machine: "Machine", stack: "Stack"})
    Glass {
        id: card
        preset: Theme.panel
        radius: root.stack ? 26 : 20
        width: body.item?.implicitWidth ?? 300
        height: body.item?.implicitHeight ?? 60
        x: Math.max(8, Math.min(root.width - width - 8, root.stack ? (root.at.x ?? root.width / 2) - width / 2 : (root.at.x ?? root.width) - 22))
        y: root.stack ? root.height - Theme.dockPlate - Theme.dockGap - 12 - height : Theme.bar + 2
        opacity: root.phase
        transformOrigin: root.stack ? Item.Bottom : Item.Top
        scale: Theme.still ? 1 : .95 + .05 * root.phase
        Behavior on height { enabled: root.phase === 1; NumberAnimation { duration: Theme.calm; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
        Behavior on x { enabled: root.phase === 1; NumberAnimation { duration: Theme.calm; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        Item {
            anchors.fill: parent; clip: true
            Loader {
                id: body
                width: parent.width; height: parent.height
                focus: true
                source: root.files[root.at.kind] ? "../panels/" + root.files[root.at.kind] + "Panel.qml" : ""
                onLoaded: item.forceActiveFocus()
            }
        }
    }
}
