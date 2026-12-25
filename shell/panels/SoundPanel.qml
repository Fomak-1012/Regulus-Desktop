import QtQuick
import qs.ui
import qs.core

Panel {
    id: root
    title: "声音"
    footer: "声音设置…"
    onFoot: Desk.settings("sound")
    readonly property var kinds: ({speaker: "speaker-3", headphones: "headphones", hdmi: "display", bluetooth: "headphones", usb: "hifi", microphone: "mic-fill", other: "hifi"})
    readonly property var hw: Bridge.hardware
    Watch { topic: "audio" }
    Item {
        width: parent.width; height: 34
        Symbol { x: 10; name: root.hw.muted ? "speaker-off" : "speaker-0"; size: 16; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter; TapHandler { onTapped: Bridge.send("muted", !root.hw.muted) } }
        Slider { x: 34; width: parent.width - 70; anchors.verticalCenter: parent.verticalCenter; enabled: root.hw.volume != null; opacity: root.hw.muted ? .5 : 1; value: (root.hw.volume ?? 0) / 100; onMoved: v => Bridge.send("volume", Math.round(v * 100)); onFinished: v => { Bridge.send("volume", Math.round(v * 100)); if (root.hw.muted && v > 0) Bridge.send("muted", false) } }
        Symbol { x: parent.width - 28; name: "speaker-3"; size: 17; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
    }
    component Port: ListRow {
        required property var modelData
        property string action
        text: modelData.label
        note: modelData.available === false ? "不可用" : ""
        enabled: modelData.available !== false
        symbol: root.kinds[modelData.kind] ?? "hifi"
        active: !!modelData.current
        onClicked: if (!modelData.current) Bridge.send(action, modelData.id)
    }
    Head { text: "输出" }
    Label { visible: !(Bridge.audio?.outputs?.length); x: 10; height: 30; color: Theme.ink2; text: Bridge.audio ? "没有可用的输出设备" : "正在读取…" }
    Repeater { model: Bridge.audio?.outputs ?? []; Port { action: "audio.output" } }
    Head { visible: (Bridge.audio?.inputs?.length ?? 0) > 0; text: "输入" }
    Repeater { model: Bridge.audio?.inputs ?? []; Port { action: "audio.input" } }
    ListRow { visible: !!root.hw.mic; text: root.hw.mic?.muted ? "麦克风已静音" : "麦克风已开启"; symbol: root.hw.mic?.muted ? "mic-off" : "mic-fill"; active: !!root.hw.mic?.muted; tint: Theme.red; onClicked: Bridge.send("mic", !root.hw.mic.muted) }
}
