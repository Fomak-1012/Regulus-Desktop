import QtQuick
import Quickshell.Wayland
import qs.ui
import qs.core

// 程序坞中的一个条目。位置与大小由 Dock 统一计算，自身只管图形与反馈。
Item {
    id: root
    // 以字符串键作模型，插入与移除才会落在正确的条目上，内容按键取用，移除后保留最后一次的内容
    required property string modelData
    property var entry: ({kind: ""})
    readonly property var latest: dock.table[modelData] ?? null
    onLatestChanged: if (latest) entry = latest
    required property int index
    property var dock
    readonly property string kind: entry.kind
    readonly property bool live: kind === "app" && Apps.running.includes(entry.id)
    readonly property bool held: dock.pressed === index
    readonly property real scaleNow: dock.layout.s[index] ?? 1
    // 始终按最大尺寸加载。逐帧改变图片尺寸会触发居中取整，并在不同分辨率的图源间切换。
    readonly property real baseSide: Theme.dockIcon * dock.unit
    readonly property real side: baseSide * (1 + dock.swell)
    property real hop: 0
    property real born: 0
    x: dock.layout.x[index] ?? 0
    width: dock.layout.w[index] ?? 0
    y: dock.plateTop
    height: dock.plate
    opacity: born * (dock.carried === modelData ? .001 : 1)
    Behavior on x { enabled: !dock.zooming && dock.settled; NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
    // 最小化窗口的缩略图等形变落定后才出现，位置则提前让出
    Component.onCompleted: if (modelData.startsWith("win:") && dock.settled && Desk.frames && !Theme.still) arrive.start(); else born = 1
    SequentialAnimation { id: arrive; PauseAnimation { duration: 430 * Theme.pace } NumberAnimation { target: root; property: "born"; to: 1; duration: 130 * Theme.pace; easing.type: Easing.OutCubic } }
    Behavior on born { enabled: !root.modelData.startsWith("win:"); NumberAnimation { duration: Theme.calm } }

    Rectangle { visible: root.kind === "line"; width: 1; height: root.dock.plate * .72; anchors.centerIn: parent; anchors.alignWhenCentered: false; color: Theme.dark ? "#38ffffff" : "#33000000" }

    Item {
        id: body
        width: root.side; height: root.side
        x: (parent.width - width) / 2
        // 悬停时只缩放整幅图，底边不动。新条目仍从自身中心出现。
        readonly property real bottomEdge: (root.dock.plate + root.baseSide) / 2 - 2 * root.dock.unit
        y: bottomEdge - (height + root.baseSide * root.scaleNow) / 2 - root.hop
        scale: root.scaleNow / (1 + root.dock.swell) * (root.kind === "window" ? .8 + .2 * root.born : .4 + .6 * root.born)
        AppIcon {
            visible: root.kind === "app" || root.kind === "trash" || root.kind === "folder"
            anchors.centerIn: parent
            anchors.alignWhenCentered: false
            icon: root.kind === "trash" ? (root.dock.trashFull ? "user-trash-full" : "user-trash") : root.entry.icon ?? ""
            size: root.side * (root.kind === "app" ? 1 : 1.06)
            pressed: root.held
        }
        // 最小化窗口：静态缩略图加应用角标
        Loader {
            active: root.kind === "window"
            anchors.fill: parent
            sourceComponent: Item {
                ScreencopyView {
                    id: shot
                    captureSource: root.entry.window
                    live: false
                    constraintSize: Qt.size(root.side, root.side)
                    anchors.centerIn: parent
                    width: implicitWidth; height: implicitHeight
                }
                Plate { anchors.fill: shot; visible: !shot.hasContent; radius: 5; color: Theme.window; border: Theme.hair; borderWidth: .8 }
                AppIcon { icon: Apps.of(root.entry.window).icon; size: root.side * .42; anchors { right: parent.right; bottom: parent.bottom; margins: -2 } }
            }
        }
    }
    Rectangle {
        width: 4; height: 4; radius: 2
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.alignWhenCentered: false
        y: root.dock.plate - 8
        color: Theme.dark ? "#b3ffffff" : "#99000000"
        opacity: root.live ? 1 : 0
        scale: root.live ? 1 : .3
        Behavior on opacity { NumberAnimation { duration: Theme.still ? 0 : 250; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Theme.still ? 0 : 250; easing.type: Easing.OutCubic } }
    }
    // 启动时跳一次，落地后再轻弹一下
    SequentialAnimation {
        id: bounce
        NumberAnimation { target: root; property: "hop"; to: 24; duration: 202 * Theme.pace; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "hop"; to: 0; duration: 202 * Theme.pace; easing.type: Easing.InQuad }
        NumberAnimation { target: root; property: "hop"; to: 8; duration: 130 * Theme.pace; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "hop"; to: 0; duration: 186 * Theme.pace; easing.type: Easing.InQuad }
    }
    Connections {
        target: Apps
        function onLaunching(id) { if (root.entry.id === id && !Theme.still) bounce.restart() }
    }
    Accessible.role: Accessible.Button
    Accessible.name: entry.name ?? ""
}
