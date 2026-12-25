import QtQuick
import QtQuick.Effects
import Quickshell

// 应用图标。自绘主题中已有的直接使用；第三方图标放到统一底板上，留白一致。
Item {
    id: root
    property string icon            // 图标名或绝对路径
    property real size: 48          // 可见尺寸
    property bool pressed: false
    readonly property real ratio: QsWindow.window?.devicePixelRatio ?? 1.5
    readonly property var fit: Icons.resolve(icon, size * 1024 / 824 * ratio)
    implicitWidth: size; implicitHeight: size
    // 自绘图标画布四周有留白：可见部分占 824/1024
    Image {
        id: art
        visible: root.fit.kind === "art" && status === Image.Ready
        anchors.centerIn: parent
        width: root.size / (root.fit.inset ?? 1); height: width
        source: root.fit.kind === "art" ? root.fit.source : ""
        sourceSize: Qt.size(Math.ceil(width * root.ratio), Math.ceil(height * root.ratio))
        smooth: true; mipmap: true; asynchronous: false
        layer.enabled: root.pressed
        layer.effect: MultiEffect { brightness: -.22 }
    }
    Plate {
        id: tile
        visible: root.fit.kind === "tile" || !art.visible && root.fit.kind !== "plain" && !brand.visible
        anchors.fill: parent
        radius: root.size * .2237
        color: root.fit.dark ? "#3a3c42" : "#ffffff"
        colorEnd: root.fit.dark ? "#1d1e22" : "#eceef2"
        gloss: root.size > 28 ? (root.fit.dark ? .5 : .25) : 0
        border: root.fit.dark ? "#33000000" : "#1f000000"; borderWidth: root.size > 28 ? .6 : .8
        shadow: root.size > 28 ? .2 : .1; shadowSize: root.size * .1; shadowY: root.size * .025
        layer.enabled: root.pressed
        layer.effect: MultiEffect { brightness: -.22 }
    }
    Image {
        id: brand
        visible: root.fit.kind !== "art" && status === Image.Ready
        anchors.centerIn: parent
        width: root.size * (root.fit.kind === "plain" ? 1 : root.fit.scale); height: width
        source: root.fit.kind !== "art" ? root.fit.source : ""
        sourceSize: Qt.size(Math.ceil(width * root.ratio), Math.ceil(height * root.ratio))
        fillMode: Image.PreserveAspectFit
        smooth: true; mipmap: true
        layer.enabled: root.pressed
        layer.effect: MultiEffect { brightness: -.22 }
    }
    Symbol { visible: !art.visible && !brand.visible; name: root.fit.symbol ?? "window"; size: root.size * .56; color: "#5a6472"; anchors.centerIn: parent }
}
