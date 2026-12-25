import QtQuick
import qs.ui
import qs.core

// 硬件信息。有上限的量用圆环，随时间变化的量用数字加细线，其余只写数字。
Panel {
    id: root
    title: "硬件"
    footer: "打开资源监视…"
    onFoot: { Desk.closePanels(); Apps.launch("net.nokyan.Resources") }
    Watch { topic: "sensors" }
    readonly property var d: Bridge.sensors
    readonly property var hw: Bridge.hardware
    readonly property var trail: d?.trail ?? ({})
    function size(n, base) { const k = base ?? 1000, u = ["B", "KB", "MB", "GB", "TB"]; let i = 0; while (n >= k && i < 4) { n /= k; i++ } return (i && n < 10 ? n.toFixed(1) : Math.round(n)) + " " + u[i] }
    function speed(n) { return n == null ? "–" : size(n) + "/s" }

    component Dial: Column {
        property alias value: gauge.value
        property alias text: gauge.text
        property alias tint: gauge.tint
        property string name
        property string note
        width: (parent.width - 8) / 3
        Gauge { id: gauge; unit: text === "–" ? "" : "%"; anchors.horizontalCenter: parent.horizontalCenter }
        Label { width: parent.width; height: 17; horizontalAlignment: Text.AlignHCenter; text: parent.name; size: 12; weight: Font.DemiBold }
        Label { width: parent.width; height: 15; horizontalAlignment: Text.AlignHCenter; text: parent.note; digits: true; size: 11; color: Theme.ink2 }
        Accessible.role: Accessible.StaticText; Accessible.name: `${name} ${text}% ${note}`
    }
    component Fact: Item {
        property string name
        property string value
        property alias points: spark.points
        property alias floor: spark.floor
        property alias ceil: spark.ceil
        property alias tint: spark.tint
        x: 10; width: parent.width - 20; height: 28
        Label { height: parent.height; text: parent.name }
        Spark { id: spark; x: 66; width: 88; anchors.verticalCenter: parent.verticalCenter }
        Label { anchors.right: parent.right; height: parent.height; text: parent.value; digits: true; color: Theme.ink2 }
        Accessible.role: Accessible.StaticText; Accessible.name: name + " " + value
    }

    Row {
        x: 4; width: parent.width; topPadding: 2; bottomPadding: 4
        Dial { name: "处理器"; value: (root.d?.cpu.use ?? -100) / 100; text: root.d?.cpu.use ?? "–"; note: root.d?.cpu.ghz ? root.d.cpu.ghz.toFixed(1) + " GHz" : ""; tint: value > .9 ? Theme.orange : Theme.accent }
        Dial { readonly property var m: root.d?.memory; name: "内存"; value: m ? m.used / m.total : -1; text: m ? Math.round(100 * m.used / m.total) : "–"; note: m ? (m.used / 2 ** 30).toFixed(1) + " / " + Math.round(m.total / 2 ** 30) + " GB" : ""; tint: value > .9 ? Theme.orange : Theme.accent }
        Dial { name: "电池"; value: (root.hw.battery ?? -100) / 100; text: root.hw.battery ?? "–"; note: root.hw.health ? "健康 " + root.hw.health + "%" : ""; tint: root.hw.battery != null && root.hw.battery <= 20 ? Theme.orange : Theme.green }
    }
    Line { }
    Fact { name: "温度"; value: root.d?.heat.cpu != null ? root.d.heat.cpu + "°C" : "–"; points: root.trail.heat ?? []; floor: 35; ceil: 70; tint: root.d?.heat.cpu >= 85 ? Theme.orange : Theme.accent }
    Fact {
        readonly property var p: root.d?.power
        name: "功耗"; points: p?.state === "discharging" ? root.trail.watts ?? [] : []; floor: 0; ceil: 15
        value: !p ? "–" : p.state === "charging" && p.watts ? "充电 " + p.watts.toFixed(1) + " W" : p.watts ? p.watts.toFixed(1) + " W" : p.state === "none" ? "没有电池" : "接电时无法测量"
    }
    Fact { name: "网络"; value: "↓ " + root.speed(root.d?.net.down) + "  ↑ " + root.speed(root.d?.net.up) }
    Spark { x: 10; width: parent.width - 20; height: 26; points: root.trail.down ?? []; ceil: 200000 }
    Line { }
    Fact { visible: root.d?.heat.fan != null; name: "风扇"; value: root.d?.heat.fan ? root.d.heat.fan + " 转/分" : "已停转" }
    Fact { name: "磁盘读写"; value: root.speed(root.d?.disk.read) + " · " + root.speed(root.d?.disk.write) }
    Fact { name: "磁盘空间"; value: root.d ? "剩余 " + root.size(root.d.disk.free) : "–" }
    Fact { visible: !!root.hw.cycles; name: "电池循环"; value: root.hw.cycles + " 次" }
    Line { }
    Head { text: "占用最高"; height: 22 }
    Repeater {
        model: 3
        Item {
            required property int index
            readonly property var task: root.d?.cpu.top[index]
            x: 10; width: parent.width - 20; height: 24
            Label { width: parent.width - 130; height: parent.height; text: parent.task?.name ?? "–"; elide: Text.ElideRight }
            Label { x: parent.width - 124; width: 60; horizontalAlignment: Text.AlignRight; height: parent.height; text: parent.task ? root.size(parent.task.size, 1024) : ""; digits: true; color: Theme.ink3 }
            Label { anchors.right: parent.right; height: parent.height; text: parent.task ? parent.task.use.toFixed(1) + "%" : ""; digits: true; color: Theme.ink2 }
        }
    }
}
