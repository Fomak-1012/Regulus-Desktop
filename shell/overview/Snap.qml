import QtQuick
import Quickshell.Wayland

// 一个窗口的画面。概览存在期间才截取，同一纹理供主视图与工作区缩略图共用。
Item {
    id: root
    property var window: null
    property bool live: false
    property real grain: 1                  // 纹理相对原始尺寸的比例
    readonly property bool ready: view.hasContent
    readonly property alias texture: film
    readonly property size full: view.sourceSize
    width: Math.max(1, full.width); height: Math.max(1, full.height)
    ScreencopyView { id: view; anchors.fill: parent; captureSource: root.window; live: root.live }
    ShaderEffectSource {
        id: film
        sourceItem: view; hideSource: true
        mipmap: true; smooth: true
        textureSize: Qt.size(Math.max(1, Math.round(root.full.width * root.grain)), Math.max(1, Math.round(root.full.height * root.grain)))
    }
}
