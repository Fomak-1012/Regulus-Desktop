import QtQuick
import Quickshell
import qs.ui
import qs.core
import "../panels"

Page {
    id: root
    readonly property var net: Bridge.network
    readonly property var list: net?.list ?? []
    readonly property var now: list.find(n => n.state === "connected") ?? null
    Watch { topic: "network" }
    Group {
        Entry { key: "wifi"; symbol: "wifi"; tint: "#2f7cf6"; text: "Wi‑Fi"; note: !root.net ? "正在读取…" : root.net.state === "unavailable" ? "网络服务不可用" : root.net.state === "off" ? "已关闭" : root.now ? "已连接到 " + root.now.ssid : root.net.state === "connecting" ? "正在连接…" : "未连接"
            Toggle { checked: Net.on; enabled: Bridge.hardware.wifi != null; onToggled: v => Bridge.send("wifi", v) } }
        Entry { visible: !!root.net?.wired; symbol: "ethernet"; tint: Theme.green; text: "以太网"; value: "已连接" }
        Entry { visible: !!root.net?.vpn; symbol: "vpn"; tint: Theme.indigo; text: "VPN"; value: "已连接" }
    }
    component Station: Entry {
        required property var modelData
        text: modelData.ssid
        value: modelData.state === "connected" ? "已连接" : ""
        busy: modelData.state === "connecting"
        pickable: modelData.state !== "connected"
        onClicked: Bridge.send("network.connect", modelData.id)
        Symbol { visible: !!modelData.secure; name: "lock-fill"; size: 12; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
        Symbol { name: Net.level(modelData.strength); size: 16; anchors.verticalCenter: parent.verticalCenter }
    }
    Group { visible: root.list.some(n => n.known || n.state); title: "已知网络"; Repeater { model: root.list.filter(n => n.known || n.state); Station { } } }
    Group { visible: root.list.some(n => !n.known && !n.state); title: "其他网络"; note: "需要密码的新网络由系统网络工具连接，本桌面不收集密码。"; Repeater { model: root.list.filter(n => !n.known && !n.state); Station { } } }
    Group { Entry { text: "高级网络设置"; note: "编辑已保存的连接、代理与地址"; Button { text: "打开…"; onClicked: Apps.launch("nm-connection-editor") } } }
}
