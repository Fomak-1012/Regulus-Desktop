import QtQuick
import Quickshell
import qs.ui
import qs.core

Page {
    id: root
    readonly property bool auto_: !Prefs.wallpaper
    readonly property string day: Qt.resolvedUrl("../art/day.jpg").toString()
    readonly property string night: Qt.resolvedUrl("../art/night.jpg").toString()
    readonly property bool own: !auto_ && ![day, night].some(p => Prefs.wallpaper.endsWith(p.split("/shell/").pop()))
    function base(p) { return decodeURIComponent(p.split("/").pop()) }
    Connections { target: Bridge; function onReply(kind, data) { if (kind === "picked" && data) Prefs.set("wallpaper", data) } }
    Group {
        Item {
            width: parent.width; height: 138
            Rounded { x: 10; y: 10; width: 189; height: 118; radius: 9; Image { anchors.fill: parent; source: Desk.wallpaper; sourceSize: Qt.size(567, 354); fillMode: Image.PreserveAspectCrop; asynchronous: true } }
            Column {
                x: 214; width: parent.width - x - 14; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                Label { width: parent.width; text: root.own ? root.base(Prefs.wallpaper) : "深空"; weight: Font.Bold; size: 15; elide: Text.ElideMiddle }
                Label { width: parent.width; text: root.auto_ ? "随外观自动切换浅色与深色" : root.own ? "自选图片，不随外观变化" : "已固定为" + (Prefs.wallpaper.includes("night") ? "深色" : "浅色"); color: Theme.ink2; size: 12; wrapMode: Text.Wrap; maximumLineCount: 2 }
                Item { width: 1; height: 6 }
                Row {
                    spacing: 8
                    Button { text: "选择图片…"; onClicked: Bridge.send("pick.image", "选择壁纸") }
                    Button { text: "恢复自动"; enabled: !root.auto_; onClicked: Prefs.set("wallpaper", "") }
                }
            }
            DropArea { anchors.fill: parent; keys: ["text/uri-list"]; onDropped: d => { const u = d.urls[0]; if (u) { Prefs.set("wallpaper", u.toString()); d.accept() } }
                Plate { anchors.fill: parent; radius: 12; color: Theme.veil(Theme.accent, .12); border: Theme.accent; borderWidth: 2; visible: parent.containsDrag } }
        }
    }
    Group {
        title: "深空"; plain: true
        note: "本项目原创的渐变壁纸，清晨与夜空为同一构图。也可以把图片直接拖到上方。"
        Row {
            x: 10; spacing: 14
            Repeater {
                model: [{text: "自动", path: "", art: root.day, other: root.night}, {text: "浅色", path: root.day, art: root.day}, {text: "深色", path: root.night, art: root.night}]
                Item {
                    id: card
                    required property var modelData
                    readonly property bool on: modelData.path ? Prefs.wallpaper.endsWith(modelData.path.split("/shell/").pop()) && !root.auto_ : root.auto_
                    width: 137; height: 112
                    Plate { x: 0; width: 137; height: 88; radius: 10; color: "transparent"; border: Theme.accent; borderWidth: 3; visible: card.on }
                    Rounded {
                        x: 4.5; y: 4.5; width: 128; height: 79; radius: 7
                        Image { anchors.fill: parent; source: card.modelData.art; sourceSize: Qt.size(384, 240); fillMode: Image.PreserveAspectCrop; asynchronous: true }
                        Item { visible: !!card.modelData.other; x: 64; width: 64; height: 79; clip: true; Image { x: -64; width: 128; height: 79; source: card.modelData.other ?? ""; sourceSize: Qt.size(384, 240); fillMode: Image.PreserveAspectCrop; asynchronous: true } }
                    }
                    Label { y: 92; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: card.modelData.text; size: 12; weight: card.on ? Font.DemiBold : Font.Normal; color: card.on ? Theme.ink : Theme.ink2 }
                    TapHandler { onTapped: Prefs.set("wallpaper", card.modelData.path) }
                    Accessible.role: Accessible.RadioButton; Accessible.name: modelData.text
                }
            }
        }
    }
}
