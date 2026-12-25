import QtQuick
import Quickshell

// 缩略图形体。尺寸按窗口原样给出，由外层缩放，动画期间纹理与几何都不重建。
ShaderEffect {
    id: root
    property Item snap: null
    property real frame: 0                  // 标题栏高
    property real radius: 18
    property real shrink: 1                 // 外层缩放，用于抗锯齿与投影
    property real shade: .3
    property real line: .22
    property real wide: 100
    property real tall: 100
    readonly property real pad: shade > 0 ? 62 : 2
    readonly property real ratio: QsWindow.window?.devicePixelRatio ?? 1.5
    x: -pad; y: -pad
    width: wide + pad * 2; height: tall + pad * 2
    fragmentShader: "snap.qsb"
    property var source: snap?.texture ?? null
    property vector4d box: Qt.vector4d(wide, tall, pad, ratio * shrink)
    property vector4d form: Qt.vector4d(radius, frame, snap?.ready ? 1 : 0, line)
    property vector4d drop: Qt.vector4d(shade, 46, 13, 0)
    property color rest: "#808890"
}
