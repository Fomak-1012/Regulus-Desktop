import QtQuick
import qs.ui
import qs.core

Panel {
    id: root
    title: "蓝牙"
    footer: "蓝牙设置…"
    onFoot: Desk.settings("bluetooth")
    readonly property var data_: Bridge.devices
    Watch { topic: "bluetooth" }
    trailing: Toggle { checked: Bridge.hardware.bluetooth === true; enabled: Bridge.hardware.bluetooth != null; onToggled: v => Bridge.send("bluetooth", v); anchors.verticalCenter: parent.verticalCenter }
    readonly property var kinds: ({headphones: "headphones", headset: "headphones", speaker: "hifi", mouse: "mouse", keyboard: "keyboard", phone: "phone", computer: "laptop"})
    readonly property var words: ({connected: "已连接", connecting: "正在连接…", disconnecting: "正在断开…"})
    Label { visible: root.data_?.state !== "on" || !root.data_.list.length; x: 10; width: parent.width - 20; height: 40; color: Theme.ink2; text: !root.data_ ? "正在读取…" : root.data_.state === "off" ? "蓝牙已关闭" : root.data_.state === "unavailable" ? "蓝牙服务不可用" : "没有已配对的设备" }
    Repeater {
        model: root.data_?.state === "on" ? root.data_.list : []
        ListRow {
            required property var modelData
            text: modelData.name
            note: root.words[modelData.state] ?? ""
            symbol: root.kinds[modelData.kind] ?? "bluetooth"
            active: modelData.state === "connected"
            busy: modelData.state === "connecting" || modelData.state === "disconnecting"
            value: modelData.battery != null ? modelData.battery + "%" : ""
            onClicked: if (!busy) Bridge.send(active ? "bluetooth.disconnect" : "bluetooth.connect", modelData.id)
        }
    }
}
