import QtQuick
import qs.ui
import qs.core

Panel {
    id: root
    title: "Wi‑Fi"
    footer: "网络设置…"
    onFoot: Desk.settings("network")
    readonly property var net: Bridge.network
    readonly property var list: net?.list ?? []
    readonly property var mine: list.filter(n => n.known || n.state)
    readonly property var other: list.filter(n => !n.known && !n.state)
    Watch { topic: "network" }
    trailing: Toggle { checked: Net.on; enabled: Bridge.hardware.wifi != null; onToggled: v => Bridge.send("wifi", v); anchors.verticalCenter: parent.verticalCenter }
    component Station: ListRow {
        required property var modelData
        text: modelData.ssid
        note: ({connected: "已连接", connecting: "正在连接…"})[modelData.state] ?? ""
        symbol: Net.level(modelData.strength)
        active: modelData.state === "connected"
        busy: modelData.state === "connecting"
        trailing: modelData.secure ? "lock-fill" : ""
        onClicked: if (modelData.state !== "connected") Bridge.send("network.connect", modelData.id)
    }
    Label { visible: !root.net || root.net.state === "unavailable" || root.net.state === "off"; x: 10; width: parent.width - 20; height: 40; color: Theme.ink2; text: !root.net ? "正在读取…" : root.net.state === "off" ? "Wi‑Fi 已关闭" : "网络服务不可用" }
    ListRow { visible: !!root.net?.wired; text: "以太网"; note: "已连接"; symbol: "ethernet"; active: true; pickable: false }
    ListRow { visible: !!root.net?.vpn; text: "VPN"; note: "已连接"; symbol: "vpn"; active: true; pickable: false }
    Repeater { model: root.mine; Station { } }
    Head { visible: root.other.length > 0; text: "其他网络" }
    Repeater { model: root.other; Station { } }
}
