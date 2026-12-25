import QtQuick
import qs.ui
import qs.core
import "../panels"

Page {
    id: root
    readonly property var hw: Bridge.hardware
    readonly property var kinds: ({speaker: "speaker-3", headphones: "headphones", hdmi: "display", bluetooth: "headphones", usb: "hifi", microphone: "mic-fill", other: "hifi"})
    Watch { topic: "audio" }
    Group {
        Entry {
            key: "volume"; text: "输出音量"
            Symbol { name: root.hw.muted ? "speaker-off" : "speaker-0"; size: 16; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
            Slider { width: 210; enabled: root.hw.volume != null; opacity: root.hw.muted ? .5 : 1; value: (root.hw.volume ?? 0) / 100; onMoved: v => Bridge.send("volume", Math.round(v * 100)); onFinished: v => { Bridge.send("volume", Math.round(v * 100)); if (root.hw.muted && v > 0) Bridge.send("muted", false) } }
            Symbol { name: "speaker-3"; size: 17; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
        }
        Entry { text: "静音"; note: "静音不改变音量数值"; Toggle { checked: !!root.hw.muted; enabled: root.hw.muted != null; onToggled: v => Bridge.send("muted", v) } }
    }
    component Port: Entry {
        required property var modelData
        property string action
        text: modelData.label; symbol: root.kinds[modelData.kind] ?? "hifi"; tint: modelData.current ? Theme.accent : Theme.gray
        note: modelData.available === false ? "不可用" : ""
        enabled: modelData.available !== false; pickable: true; checked: !!modelData.current
        onClicked: if (!modelData.current) Bridge.send(action, modelData.id)
    }
    Group {
        title: "输出设备"
        Entry { visible: !(Bridge.audio?.outputs?.length); text: Bridge.audio ? "没有可用的输出设备" : "正在读取…"; enabled: false }
        Repeater { model: Bridge.audio?.outputs ?? []; Port { action: "audio.output" } }
    }
    Group {
        title: "输入设备"
        Entry { visible: !(Bridge.audio?.inputs?.length); text: Bridge.audio ? "没有可用的麦克风" : "正在读取…"; enabled: false }
        Repeater { model: Bridge.audio?.inputs ?? []; Port { action: "audio.input" } }
        Entry { visible: !!root.hw.mic; text: "关闭麦克风"; note: "也可按键盘上的麦克风键"; Toggle { checked: !!root.hw.mic?.muted; onToggled: v => Bridge.send("mic", v) } }
    }
}
