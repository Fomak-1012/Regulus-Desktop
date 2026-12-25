pragma Singleton
import QtQuick
import Quickshell

// 菜单栏与控制中心共用的网络概况。
Singleton {
    readonly property var hw: Bridge.hardware
    readonly property bool on: hw.wifi === true
    readonly property bool linked: hw.connected === true
    readonly property int strength: Bridge.network?.strength ?? hw.strength ?? (linked ? 80 : 0)
    readonly property string symbol: hw.wifi === null || hw.wifi === undefined ? "wifi-off" : !on ? "wifi-off" : !linked ? "wifi-0" : strength > 62 ? "wifi" : strength > 34 ? "wifi-2" : "wifi-1"
    readonly property string text: hw.wifi == null ? "不可用" : !on ? "已关闭" : Bridge.network?.state === "connecting" ? "正在连接" : linked ? (Bridge.network?.ssid || "已连接") : "未连接"
    function level(s) { return s > 62 ? "wifi" : s > 34 ? "wifi-2" : "wifi-1" }
}
