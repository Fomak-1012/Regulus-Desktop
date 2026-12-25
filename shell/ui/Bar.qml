import QtQuick

// 细滚动条。只在滚动时出现，停止后淡出，可直接拖动。
Plate {
    id: root
    required property Flickable view
    property real edge: 3
    visible: view.contentHeight > view.height + 1 && opacity > 0
    opacity: hide.running || grab.active ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 220 } }
    z: 10
    width: grab.active || over.hovered ? 9 : 7
    height: Math.max(30, view.height * view.height / Math.max(1, view.contentHeight) - edge * 2)
    x: view.width - width - edge
    y: edge + (view.height - height - edge * 2) * (view.contentY - view.originY) / Math.max(1, view.contentHeight - view.height)
    radius: width / 2; smoothing: 0
    color: Theme.dark ? "#73ffffff" : "#66000000"
    Connections { target: root.view; function onContentYChanged() { hide.restart() } }
    Timer { id: hide; interval: 850 }
    HoverHandler { id: over }
    DragHandler {
        id: grab
        target: null
        property real from: 0
        onActiveChanged: from = root.view.contentY
        onTranslationChanged: if (active) root.view.contentY = Math.max(root.view.originY, Math.min(root.view.originY + root.view.contentHeight - root.view.height, from + translation.y * (root.view.contentHeight - root.view.height) / Math.max(1, root.view.height - root.height)))
    }
}
