import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.ui
import qs.core

// 不抢焦点的提示层：音量亮度提示与通知横幅，输入区域仅限卡片本身。
PanelWindow {
    id: win
    required property var modelData
    screen: modelData
    anchors { top: true; right: true }
    margins.top: -4
    implicitWidth: 400
    implicitHeight: 4 + 420
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "regulus-glass-hud"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    color: "transparent"
    surfaceFormat.opaque: false
    readonly property bool here: (Desk.screen || modelData.name) === modelData.name || Quickshell.screens.length === 1
    visible: here && (level.shown > 0 || Notes.banners.length > 0 || cards.alive > 0)
    mask: Region { item: cards }
    Strip {}

    // —— 音量、亮度、麦克风 ——
    property var info: null
    Connections {
        target: Bridge
        function onHud(h) { if (Desk.popup === "center" || Desk.popup === "panel" && ["sound", "display"].includes(Desk.detail.kind)) return; win.info = h; hold.restart() }
    }
    Timer { id: hold; interval: 1500 }
    readonly property bool levelOn: hold.running && !!info
    Glass {
        id: level
        property real shown: win.levelOn ? 1 : 0
        Behavior on shown { NumberAnimation { duration: win.levelOn ? 130 : 260; easing.type: Easing.OutCubic } }
        width: 291; height: 64; radius: 24
        x: win.width - width - 14.5
        y: 4 + (Desk.top > .5 ? Theme.bar + 8 : 10) - (Theme.still ? 0 : 10 * (1 - shown))
        opacity: shown
        visible: shown > 0
        preset: Theme.tile
        readonly property bool muted: !!win.info?.muted
        readonly property string kind: win.info?.kind ?? "volume"
        Label { x: 18; y: 9; height: 18; weight: Font.DemiBold; color: Theme.onGlass; text: ({volume: "声音", brightness: "显示器", mic: "麦克风"})[level.kind] + (level.muted ? " · 已静音" : "") }
        Symbol { x: 17; y: 35; size: 16; color: Theme.onGlass; name: level.kind === "brightness" ? "sun-low" : level.kind === "mic" ? (level.muted ? "mic-off" : "mic-fill") : level.muted ? "speaker-off" : "speaker-0" }
        Slider { x: 42; y: 32; width: 207; onGlass: true; enabled: false; opacity: level.muted ? .45 : 1; value: (win.info?.value ?? 0) / 100 }
        Symbol { x: 257; y: 34.5; size: 18; color: Theme.onGlass; name: level.kind === "brightness" ? "sun-fill" : level.kind === "mic" ? "mic-fill" : "speaker-3" }
    }

    // —— 横幅 ——
    Item {
        id: cards
        property int alive: 0
        width: 344; height: stack.height
        x: win.width - width - 14
        y: 4 + (Desk.top > .5 ? Theme.bar + 8 : 10) + (level.shown > 0 ? 74 * level.shown : 0)
        Column {
            id: stack
            width: parent.width
            spacing: 10
            Repeater {
                model: ScriptModel { values: Notes.banners.map(n => String(n.key)) }
                NoteCard {
                    id: card
                    required property string modelData
                    readonly property var latest: Notes.banners.find(n => String(n.key) === modelData) ?? null
                    onLatestChanged: if (latest) note = latest
                    property bool on: false
                    Component.onCompleted: { cards.alive++; on = true }
                    Component.onDestruction: cards.alive--
                    enter: on ? 1 : 0
                    Behavior on enter { NumberAnimation { duration: Theme.still ? 0 : 290; easing.type: Easing.OutQuint } }
                    Timer { interval: card.note.brief ? 3200 : 5600; running: !card.hovered && !card.note.urgent; onTriggered: { card.on = false; gone.start() } }
                    Timer { id: gone; interval: Theme.calm; onTriggered: Notes.hide(card.note.key) }
                }
            }
        }
    }
}
