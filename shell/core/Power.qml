pragma Singleton
import QtQuick
import Quickshell

// 电池与电源模式的文字说明，面板与设置共用。
Singleton {
    id: root
    readonly property var hw: Bridge.hardware
    readonly property string from: hw.source ?? ""
    readonly property bool filling: (hw.fullUntil ?? 0) * 1000 > Clock.now.getTime()
    readonly property var limits: (hw.thresholds ?? "").match(/\d+/g)
    readonly property string cap: limits?.[1] ?? ""
    readonly property var modes: [{id: "power-saver", text: "节能", symbol: "leaf", note: "延长续航，降低后台活动"}, {id: "balanced", text: "平衡", symbol: "gauge", note: "性能与续航兼顾"}, {id: "performance", text: "性能", symbol: "bolt", note: "接通电源时的默认模式"}]
    function span(s) { const h = Math.floor(s / 3600), m = Math.round(s % 3600 / 60); return (h ? h + " 小时 " : "") + (m ? m + " 分钟" : "") }
    readonly property string mood: hw.battery == null ? "没有检测到电池"
        : hw.charging === "Charging" ? (hw.remaining ? `约 ${span(hw.remaining)}后${cap && !filling ? "达到 " + cap + "%" : "充满"}` : "正在充电")
        : hw.charging === "Discharging" ? (hw.remaining ? `预计还可使用 ${span(hw.remaining)}` : "正在使用电池")
        : hw.ac ? (cap && hw.battery >= limits[0] - 1 && hw.battery < 96 ? "已暂停充电，正在保护电池" : hw.battery >= 96 ? "已充满" : "已接通电源，未在充电") : "正在使用电池"
}
