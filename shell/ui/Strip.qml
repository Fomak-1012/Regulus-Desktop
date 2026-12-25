import QtQuick
import QtQuick.Window
import Quickshell

// 位于窗口最上方 4 个逻辑像素，由图层的负边距放到屏幕之外。
Item {
    id: strip
    readonly property var host: Window.window
    // 屏幕对象在分数缩放下只给出整数倍率，必须取窗口自身的真实比例
    readonly property real ratio: QsWindow.window?.devicePixelRatio ?? Screen.devicePixelRatio
    property var slots: []
    height: 4
    width: (2 + slots.length * 20) / ratio
    z: 1000
    function take(owner) {
        let i = slots.indexOf(null)
        const next = slots.slice()
        if (i < 0) { i = next.length; next.push(owner) } else next[i] = owner
        slots = next
        return i
    }
    function give(owner) {
        const next = slots.map(s => s === owner ? null : s)
        while (next.length && next[next.length - 1] === null) next.pop()
        slots = next
    }
    Component.onCompleted: Lens.add(strip)
    Component.onDestruction: Lens.remove(strip)
    Rectangle {
        width: 2 / strip.ratio
        height: strip.height
        color: Qt.rgba(0x52 / 255, 0x47 / 255, Math.min(32, strip.slots.length) / 255, 1)
    }
}
