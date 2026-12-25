import QtQuick

// 滚动区域。滚动条只在滚动时出现，停止后淡出。
Flickable {
    id: root
    property real edge: 3
    property bool bar: true
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.VerticalFlick
    maximumFlickVelocity: 5200
    flickDeceleration: 4200
    function reveal(y, h) {
        if (y < contentY) contentY = Math.max(0, y)
        else if (y + h > contentY + height) contentY = Math.min(Math.max(0, contentHeight - height), y + h - height)
    }
    Loader { parent: root; active: root.bar; z: 10; sourceComponent: Bar { view: root; edge: root.edge } }
}
