import QtQuick
import Quickshell
import qs.ui
import qs.core

// 图片。默认适合窗口，双击在适合与实际大小之间切换，双指开合或按住 Ctrl 滚动缩放。
Item {
    id: root
    required property var file
    required property var win
    readonly property real ratio: QsWindow.window?.devicePixelRatio ?? 1.5
    readonly property real full: file.width / ratio
    readonly property real fit: Math.min(width / full, height / (file.height / ratio))
    property real zoom: 1               // 相对“适合窗口”
    readonly property real wide: full * Math.min(1, fit) * zoom
    readonly property var tools: [{glyph: "minus", name: "缩小", act: () => scaleBy(.8)}, {glyph: "plus", name: "放大", act: () => scaleBy(1.25)}]
    function scaleBy(k, x, y) {
        const next = k === 0 ? 1 : Math.max(1, Math.min(12, zoom * k)), px = x ?? width / 2, py = y ?? height / 2, r = next / zoom
        const cx = (view.contentX + px) * r - px, cy = (view.contentY + py) * r - py
        zoom = next
        view.contentX = Math.max(0, Math.min(view.contentWidth - width, cx)); view.contentY = Math.max(0, Math.min(view.contentHeight - height, cy))
    }
    Rounded {
        anchors.fill: parent; radius: 13; line: Theme.dark ? .5 : .1
        Rectangle { anchors.fill: parent; color: Theme.dark ? "#17181a" : "#e9edf1" }
        Flickable {
            id: view
            anchors.fill: parent; clip: true; boundsBehavior: Flickable.StopAtBounds
            contentWidth: Math.max(width, art.width); contentHeight: Math.max(height, art.height)
            Image {
                id: art
                x: Math.max(0, (view.width - width) / 2); y: Math.max(0, (view.height - height) / 2)
                width: root.wide; height: width * root.file.height / Math.max(1, root.file.width)
                source: "file://" + root.file.image.split("/").map(encodeURIComponent).join("/")
                sourceSize.width: root.file.image.endsWith(".svg") ? Math.ceil(root.width * root.ratio * Math.min(4, root.zoom)) : Math.min(root.file.width, 4096)
                asynchronous: true; smooth: true; mipmap: true
            }
        }
    }
    Spinner { visible: art.status === Image.Loading; size: 24; anchors.centerIn: parent }
    Label { visible: art.status === Image.Error; anchors.centerIn: parent; text: "图片无法显示"; color: Theme.ink2 }
    PinchHandler { target: null; onScaleChanged: d => root.scaleBy(d, centroid.position.x, centroid.position.y) }
    WheelHandler { acceptedModifiers: Qt.ControlModifier; onWheel: e => root.scaleBy(e.angleDelta.y > 0 ? 1.12 : 1 / 1.12, point.position.x, point.position.y) }
    TapHandler { onDoubleTapped: p => root.scaleBy(root.zoom > 1 ? 0 : Math.max(2, 1 / Math.min(1, root.fit)), p.position.x, p.position.y) }
    Label { anchors { right: parent.right; bottom: parent.bottom; margins: 10 } visible: root.zoom > 1; text: Math.round(root.wide / root.full * 100) + "%"; size: 12; color: "white"; style: Text.Raised; styleColor: "#66000000" }
}
