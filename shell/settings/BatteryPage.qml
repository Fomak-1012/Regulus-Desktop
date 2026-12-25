import QtQuick
import qs.ui
import qs.core
import "../panels"

Page {
    id: root
    readonly property var hw: Bridge.hardware
    Group {
        Item {
            width: parent.width; height: 82
            Item {
                x: 14; anchors.verticalCenter: parent.verticalCenter; width: 74; height: 36
                Plate { width: 68; height: 36; radius: 10; color: "transparent"; border: Theme.ink3; borderWidth: 1.6 }
                Rectangle { x: 70; y: 12; width: 3; height: 12; radius: 1.5; color: Theme.ink3 }
                Plate { x: 4; y: 4; width: Math.max(8, 60 * (root.hw.battery ?? 0) / 100); height: 28; radius: 6.5; color: (root.hw.battery ?? 100) <= 15 && !root.hw.ac ? Theme.red : root.hw.ac ? Theme.green : Theme.dark ? "#d9ffffff" : "#5a5b60" }
                Symbol { visible: root.hw.charging === "Charging"; name: "bolt"; size: 20; color: "white"; x: 24; y: 8 }
            }
            Column {
                x: 104; width: parent.width - x - 12; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                Row { spacing: 8; Label { text: root.hw.battery == null ? "没有检测到电池" : root.hw.battery + "%"; size: 20; weight: Font.DemiBold; digits: true } Label { visible: root.hw.battery != null; text: root.hw.ac ? "已接通电源" : "使用电池"; color: Theme.ink2; height: 26 } }
                Label { width: parent.width; text: Power.mood; color: Theme.ink2; size: 12 }
            }
        }
    }
    Group {
        title: "电源模式"
        note: Power.from === "manual" ? "当前为手动设定。" : Power.from === "other" ? "当前由其他程序设定，可点按“自动”恢复。" : "接通电源时使用性能模式，使用电池时使用平衡模式，电量低于 20% 时改用节能模式。"
        Repeater {
            model: Power.modes
            Entry { required property var modelData; key: modelData.id === "power-saver" ? "profile" : ""; symbol: modelData.symbol; tint: modelData.id === "power-saver" ? Theme.orange : Theme.accent; text: modelData.text; note: modelData.note; pickable: true; enabled: (root.hw.profiles ?? []).includes(modelData.id); checked: root.hw.profile === modelData.id; onClicked: if (!checked) Bridge.send("profile", modelData.id) }
        }
        Entry { symbol: "sync"; tint: Theme.green; text: "自动"; note: "随供电方式切换"; pickable: true; checked: Power.from === "auto"; onClicked: if (!checked) Bridge.send("profile", "auto") }
    }
    Group {
        title: "充电保护"
        note: Power.cap ? `长期接通电源时把电量保持在 ${root.hw.thresholds}，减缓电池老化。需要外出时可以临时充满一次，之后自动恢复。` : ""
        Entry { visible: !!Power.cap; key: "charge"; text: Power.filling ? "正在充满" : "本次充满电"; note: Power.filling ? "截止 " + Clock.zh.toString(new Date(root.hw.fullUntil * 1000), "H:mm") + "，之后恢复保护" : "只对这一次有效"; Toggle { checked: Power.filling; enabled: root.hw.canFull !== false; onToggled: v => Bridge.send("full", v) } }
        Entry { visible: !Power.cap; text: root.hw.battery == null ? "没有检测到电池" : "这台设备没有提供充电上限"; enabled: false }
    }
    Group {
        visible: root.hw.health != null || root.hw.cycles != null
        title: "电池健康"
        Entry { visible: root.hw.health != null; text: "最大容量"; note: "相对出厂设计容量"; value: root.hw.health + "%" }
        Entry { visible: root.hw.cycles != null; text: "循环次数"; value: String(root.hw.cycles) }
    }
}
