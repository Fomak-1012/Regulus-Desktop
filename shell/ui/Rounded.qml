import QtQuick
import Quickshell

// 把内容裁成连续曲率圆角。只用于小图与静态内容，内容不变时不重绘。
Item {
    id: root
    property real radius: 8
    property real line: .12
    default property alias content: inner.data
    Item { id: inner; anchors.fill: parent; visible: false; layer.enabled: true; layer.smooth: true }
    ShaderEffect {
        anchors.fill: parent
        property var source: inner
        property vector4d box: Qt.vector4d(width, height, 0, root.QsWindow.window?.devicePixelRatio ?? 1.5)
        property vector4d form: Qt.vector4d(root.radius, 0, 1, root.line)
        property vector4d drop: Qt.vector4d(0, 0, 0, 0)
        property color rest: "transparent"
        fragmentShader: "../overview/snap.qsb"
    }
}
