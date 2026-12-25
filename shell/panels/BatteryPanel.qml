import QtQuick
import qs.ui
import qs.core

Panel {
    id: root
    title: "电池"
    footer: "电池设置…"
    onFoot: Desk.settings("battery")
    readonly property var hw: Bridge.hardware
    trailing: Label { text: root.hw.battery == null ? "–" : root.hw.battery + "%"; digits: true; color: Theme.ink2 }
    Column {
        x: 10; width: parent.width - 20; bottomPadding: 4; spacing: 2
        Label { text: "电源：" + (root.hw.ac ? "电源适配器" : "电池"); size: 12; color: Theme.ink2 }
        Label { width: parent.width; text: Power.mood; size: 12; color: Theme.ink2 }
    }
    Line { }
    Head { text: "电源模式"; height: 20 }
    Repeater {
        model: Power.modes
        ListRow {
            required property var modelData
            text: modelData.text; note: modelData.note; symbol: modelData.symbol
            active: root.hw.profile === modelData.id
            enabled: (root.hw.profiles ?? []).includes(modelData.id)
            tint: modelData.id === "power-saver" ? Theme.orange : Theme.accent
            onClicked: if (!active) Bridge.send("profile", modelData.id)
        }
    }
    ListRow {
        readonly property string from: Power.from
        text: from === "manual" ? "恢复自动选择" : "自动选择"
        note: from === "manual" ? "当前为手动设定" : from === "other" ? "当前由其他程序设定，点按恢复自动" : "随供电方式切换"
        symbol: "sync"; active: from === "auto"; tint: Theme.green
        onClicked: if (from !== "auto") Bridge.send("profile", "auto")
    }
    Line { }
    ListRow {
        visible: !!Power.cap
        text: Power.filling ? "恢复充电保护" : "本次充满电"
        note: Power.filling ? `本次充满至 ${Clock.zh.toString(new Date(root.hw.fullUntil * 1000), "H:mm")}，之后回到 ${root.hw.thresholds}` : `平时保持在 ${root.hw.thresholds}，减缓电池老化`
        symbol: Power.filling ? "shield" : "battery"; active: Power.filling; tint: Theme.green
        enabled: root.hw.canFull !== false
        onClicked: Bridge.send("full", !Power.filling)
    }
    Label { visible: !Power.cap && root.hw.battery != null; x: 10; height: 30; text: "这台设备没有提供充电上限"; size: 12; color: Theme.ink2 }
}
