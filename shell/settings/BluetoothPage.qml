import QtQuick
import qs.ui
import qs.core
import "../panels"

Page {
    id: root
    readonly property var info: Bridge.devices
    readonly property var kinds: ({headphones: "headphones", headset: "headphones", speaker: "hifi", mouse: "mouse", keyboard: "keyboard", phone: "phone", computer: "laptop"})
    readonly property var words: ({connected: "已连接", connecting: "正在连接…", disconnecting: "正在断开…"})
    Watch { topic: "bluetooth" }
    Group {
        Entry { key: "bluetooth"; symbol: "bluetooth"; tint: "#2f7cf6"; text: "蓝牙"; note: !root.info ? "正在读取…" : root.info.state === "unavailable" ? "蓝牙服务不可用" : root.info.state === "off" ? "已关闭" : "已打开"
            Toggle { checked: Bridge.hardware.bluetooth === true; enabled: Bridge.hardware.bluetooth != null; onToggled: v => Bridge.send("bluetooth", v) } }
    }
    Group {
        visible: root.info?.state === "on"
        title: "我的设备"
        note: "首次配对新设备需要确认配对码，请在 GNOME 设置的“蓝牙”中完成，配对后会出现在这里。"
        Entry { visible: !(root.info?.list?.length); text: "没有已配对的设备"; enabled: false }
        Repeater {
            model: root.info?.state === "on" ? root.info.list : []
            Entry {
                id: device
                required property var modelData
                readonly property bool on: modelData.state === "connected"
                symbol: root.kinds[modelData.kind] ?? "bluetooth"; tint: on ? Theme.accent : Theme.gray
                text: modelData.name; note: [root.words[modelData.state] ?? "未连接", modelData.battery != null ? "电量 " + modelData.battery + "%" : ""].filter(Boolean).join(" · ")
                busy: modelData.state === "connecting" || modelData.state === "disconnecting"
                Button { visible: !device.busy; text: device.on ? "断开" : "连接"; onClicked: Bridge.send(device.on ? "bluetooth.disconnect" : "bluetooth.connect", device.modelData.id) }
            }
        }
    }
}
