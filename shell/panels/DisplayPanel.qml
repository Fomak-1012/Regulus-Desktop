import QtQuick
import qs.ui
import qs.core

Panel {
    id: root
    title: "显示器"
    footer: "显示器设置…"
    onFoot: Desk.settings("displays")
    readonly property var hw: Bridge.hardware
    readonly property var info: Bridge.displays
    readonly property bool outer: (info?.outputs ?? []).some(o => !o.internal)
    Watch { topic: "displays" }
    Item {
        width: parent.width; height: 34
        Symbol { x: 10; name: "sun-low"; size: 17; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
        Slider { x: 34; width: parent.width - 70; anchors.verticalCenter: parent.verticalCenter; enabled: root.hw.brightness != null; value: (root.hw.brightness ?? 0) / 100; onMoved: v => Bridge.send("brightness", Math.max(1, Math.round(v * 100))); onFinished: v => Bridge.send("brightness", Math.max(1, Math.round(v * 100))) }
        Symbol { x: parent.width - 28; name: "sun-fill"; size: 18; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
    }
    Head { text: "外观" }
    Segmented { x: 10; width: parent.width - 20; value: Prefs.theme; model: [{text: "浅色", value: "light"}, {text: "深色", value: "dark"}, {text: "自动", value: "auto"}]; onPicked: v => Prefs.set("theme", v) }
    Item { width: 1; height: 6 }
    Head { text: "外接显示器" }
    Repeater {
        model: root.outer ? [{id: "extend", text: "扩展桌面", symbol: "extend"}, {id: "mirror", text: "镜像内建显示屏", symbol: "mirror"}, {id: "external", text: "仅使用外接显示器", symbol: "display"}, {id: "single", text: "仅使用内建显示屏", symbol: "laptop"}] : []
        ListRow { required property var modelData; text: modelData.text; symbol: modelData.symbol; active: root.info?.mode === modelData.id; onClicked: if (!active) Bridge.send("display.mode", modelData.id) }
    }
    Label { visible: !root.outer; x: 10; height: 28; text: root.info ? "未连接外接显示器" : "正在读取…"; color: Theme.ink2; size: 12 }
}
