import QtQuick
import QtQuick.Window
import Quickshell

// 连续曲率圆角形体。颜色支持上下渐变，可带描边、高光与投影。
Item {
    id: root
    property color color: "white"
    property color colorEnd: color
    property real radius: 8
    property real smoothing: 1
    property color border: "transparent"
    property real borderWidth: 0
    property real gloss: 0
    property real shadow: 0
    property real shadowSize: 0
    property real shadowY: shadowSize * .3
    ShaderEffect {
        readonly property real pad: Math.ceil(root.shadow > 0 ? root.shadowSize * 1.8 + root.shadowY : 1)
        x: -pad; y: -pad
        width: root.width + pad * 2; height: root.height + pad * 2
        visible: root.width > 0 && root.height > 0
        fragmentShader: "plate.qsb"
        property vector4d box: Qt.vector4d(root.width, root.height, pad, root.QsWindow.window?.devicePixelRatio ?? Screen.devicePixelRatio)
        property vector4d form: Qt.vector4d(root.radius, root.smoothing, root.borderWidth, root.gloss)
        property color from: root.color
        property color to: root.colorEnd
        property color line: root.border
        property vector4d drop: Qt.vector4d(root.shadow, root.shadowSize, root.shadowY, 0)
    }
}
