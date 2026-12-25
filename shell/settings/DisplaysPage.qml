import QtQuick
import qs.ui
import qs.core
import "../panels"

Page {
    id: root
    readonly property var hw: Bridge.hardware
    readonly property var info: Bridge.displays
    readonly property var screens: info?.outputs ?? []
    readonly property bool outer: screens.some(o => !o.internal)
    Watch { topic: "displays" }
    Group {
        Item {
            width: parent.width; height: 150
            Row {
                anchors.centerIn: parent; spacing: 16
                Repeater {
                    model: root.screens
                    Item {
                        id: screen
                        required property var modelData
                        width: modelData.internal ? 128 : 150; height: 112
                        opacity: modelData.active === false ? .4 : 1
                        Rounded { x: 2; width: parent.width - 4; height: (parent.width - 4) * (screen.modelData.height / Math.max(1, screen.modelData.width)); radius: 7; Rectangle { anchors.fill: parent; color: "#101114" } Image { anchors { fill: parent; margins: 3 } source: Desk.wallpaper; sourceSize: Qt.size(450, 282); fillMode: Image.PreserveAspectCrop; asynchronous: true } }
                        Label { y: 92; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: screen.modelData.label; size: 12; color: Theme.ink2 }
                    }
                }
                Label { visible: !root.screens.length; text: root.info ? "没有读取到显示器" : "正在读取…"; color: Theme.ink2 }
            }
        }
        Entry { key: "brightness"; text: "内建显示屏亮度"; enabled: root.hw.brightness != null
            Symbol { name: "sun-low"; size: 17; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
            Slider { width: 190; value: (root.hw.brightness ?? 0) / 100; onMoved: v => Bridge.send("brightness", Math.max(1, Math.round(v * 100))); onFinished: v => Bridge.send("brightness", Math.max(1, Math.round(v * 100))) }
            Symbol { name: "sun-fill"; size: 18; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter } }
        Repeater { model: root.screens; Entry { required property var modelData; text: modelData.label; note: `${modelData.width} × ${modelData.height}` + (modelData.refresh ? ` · ${Math.round(modelData.refresh)} Hz` : ""); value: modelData.active === false ? "未使用" : `缩放 ${Math.round((modelData.scale || 1) * 100)}%` } }
    }
    Group {
        title: "外接显示器"
        note: root.outer ? "拔下外接显示器后会自动回到内建显示屏。" : "连接显示器或投影仪后，可以在这里选择扩展、镜像或仅使用外接显示器。"
        Entry { visible: !root.outer; key: "mode"; text: "未连接外接显示器"; enabled: false }
        Repeater {
            model: root.outer ? [{id: "extend", text: "扩展桌面", symbol: "extend"}, {id: "mirror", text: "镜像内建显示屏", symbol: "mirror"}, {id: "external", text: "仅使用外接显示器", symbol: "display"}, {id: "single", text: "仅使用内建显示屏", symbol: "laptop"}] : []
            Entry { required property var modelData; text: modelData.text; symbol: modelData.symbol; tint: root.info?.mode === modelData.id ? Theme.accent : Theme.gray; pickable: true; checked: root.info?.mode === modelData.id; onClicked: if (!checked) Bridge.send("display.mode", modelData.id) }
        }
    }

}
