import QtQuick
import Quickshell
import qs.ui
import qs.core

Page {
    id: root
    readonly property var m: Bridge.versions?.machine
    readonly property var u: Bridge.versions?.ubuntu
    Component.onCompleted: if (!Bridge.versions) Bridge.send("versions")
    function size(n) { return n >= 1e12 ? (n / 1e12).toFixed(2) + " TB" : Math.round(n / 1e9) + " GB" }
    Item {
        width: parent.width; height: 216
        // 笔记本示意：屏幕中为当前壁纸
        Item {
            width: 206; height: 134; anchors.horizontalCenter: parent.horizontalCenter; y: 4
            Rounded { x: 20; width: 166; height: 108; radius: 9; line: .3; Rectangle { anchors.fill: parent; color: "#0c0d10" } Image { anchors { fill: parent; margins: 4 } source: Desk.wallpaper; sourceSize: Qt.size(498, 312); fillMode: Image.PreserveAspectCrop; asynchronous: true } }
            Plate { y: 107; width: 206; height: 9; radius: 4.5; color: Theme.dark ? "#77797f" : "#d9dbe0"; colorEnd: Theme.dark ? "#4c4e54" : "#a3a6ad"; shadow: .25; shadowSize: 10 }
            Plate { x: 86; y: 107; width: 34; height: 3; radius: 1.5; color: Theme.dark ? "#4c4e54" : "#b4b7bd" }
        }
        Label { y: 146; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: root.m?.model ?? "这台电脑"; size: 22; weight: Font.Bold }
        Label { y: 182; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: root.u?.release ?? ""; color: Theme.ink2 }
    }
    Group {
        Entry { visible: !!root.m?.chip; text: "处理器"; value: root.m?.chip ?? "" }
        Entry { visible: !!root.m?.memory; text: "内存"; value: (root.m?.memory ?? 0) + " GB" }
        Entry { text: "显示器"; value: Quickshell.screens.length > 1 ? Quickshell.screens.length + " 台" : "内建显示屏"; chevron: true; onClicked: Desk.settings("displays") }
        Entry { visible: !!root.m?.disk; text: "存储空间"; note: root.m?.disk ? `可用 ${root.size(root.m.disk.free)}，共 ${root.size(root.m.disk.total)}` : ""
            Item { width: 150; height: 10; anchors.verticalCenter: parent.verticalCenter
                Plate { anchors.fill: parent; radius: 5; smoothing: 0; color: Theme.fill2 }
                Plate { width: Math.max(10, parent.width * (1 - (root.m?.disk?.free ?? 0) / Math.max(1, root.m?.disk?.total ?? 1))); height: 10; radius: 5; smoothing: 0; color: Theme.accent } } }
    }
    Group {
        Entry { text: "桌面版本"; value: Bridge.versions?.project?.release ? Bridge.versions.project.release.slice(0, 8) : "开发目录"; chevron: true; onClicked: Desk.settings("update") }
        Entry { text: "内核"; value: root.u?.kernel ?? "" }
        Entry { text: "主机名"; value: root.m?.host ?? "" }
    }
}
