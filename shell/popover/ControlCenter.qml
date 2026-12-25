import QtQuick
import qs.ui
import qs.core

// 控制中心。各模块独立成块，二级面板从被点按的模块原位展开，返回时收回原处。
FocusScope {
    id: root
    property real phase: 0
    anchors.fill: parent
    readonly property var hw: Bridge.hardware
    readonly property var media: Bridge.media
    property string sub: Desk.detail.sub ?? ""
    property rect from: Qt.rect(0, 0, 292, 64)
    property real morph: sub ? 1 : 0
    Behavior on morph { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
    Component.onCompleted: { Bridge.watch("media", true); Bridge.watch("network", true) }
    Component.onDestruction: { Bridge.watch("media", false); Bridge.watch("network", false) }
    function unfold(tile, kind) { from = Qt.rect(tile.x, tile.y, tile.width, tile.height); origin = tile; sub = kind }
    property Item origin: null
    function fold() { sub = ""; if (origin) origin.forceActiveFocus(); else grid.forceActiveFocus() }
    readonly property var modes: ({"power-saver": "节能", balanced: "平衡", performance: "性能"})

    Item {
        id: sheet
        width: Theme.unit * 4 + Theme.gap * 3
        height: grid.height
        x: parent.width - width - 14.5
        y: (Desk.top > .5 ? Theme.bar : 0) + 12 - 8 * (1 - root.phase)
        opacity: root.phase
        transformOrigin: Item.TopRight
        scale: .97 + .03 * root.phase
        // 只虚化单元之间的内容，不改变明暗，边缘逐渐消失
        Glass { visible: Lens.active && !Lens.reduced; preset: Theme.halo; radius: 40; ceiling: Desk.top > .5 ? Theme.bar + 4 : 0; anchors { fill: parent; margins: -22 } }

        FocusScope {
            id: grid
            width: parent.width; height: pill.y + pill.height
            focus: !root.sub
            opacity: 1 - root.morph
            visible: opacity > .01
            enabled: !root.sub
            readonly property real u: Theme.unit + Theme.gap
            readonly property var stops: children.filter(c => c.stop && c.visible && c.enabled)
            // 方向键按几何位置移动
            function roam(dx, dy) {
                const now = stops.find(s => s.activeFocus) ?? stops[0]
                if (!stops.some(s => s.activeFocus)) { Menus.byKeys = true; now.forceActiveFocus(); return }
                const c = [now.x + now.width / 2, now.y + now.height / 2]
                let best = null, score = 1e9
                for (const s of stops) {
                    if (s === now) continue
                    const v = [s.x + s.width / 2 - c[0], s.y + s.height / 2 - c[1]], along = v[0] * dx + v[1] * dy, off = Math.abs(v[0] * dy) + Math.abs(v[1] * dx)
                    if (along > 8 && along + off * 2 < score) { score = along + off * 2; best = s }
                }
                if (best) best.forceActiveFocus()
            }
            Keys.onPressed: e => {
                const k = {[Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1]}[e.key]
                if (k) { roam(k[0], k[1]); e.accepted = true }
            }

            Tile { id: wifi; focus: true; x: 0; y: 0; symbol: Net.symbol === "wifi-0" ? "wifi" : Net.symbol; text: "Wi‑Fi"; note: Net.text; on: Net.on; enabled: root.hw.wifi != null; detail: "network"; onToggled: Bridge.send("wifi", !root.hw.wifi); onExpand: root.unfold(wifi, "network") }
            Tile { id: blue; x: 0; y: grid.u; round: true; symbol: root.hw.bluetooth ? "bluetooth" : "bluetooth"; tip: "蓝牙"; on: root.hw.bluetooth === true; enabled: root.hw.bluetooth != null; detail: "bluetooth"; onToggled: Bridge.send("bluetooth", !root.hw.bluetooth); onExpand: root.unfold(blue, "bluetooth") }
            Tile { id: look; x: grid.u; y: grid.u; round: true; symbol: "contrast"; tip: Prefs.dark ? "深色外观" : "浅色外观"; on: Prefs.dark; tint: "#1c1c1e"; onToggled: Prefs.set("theme", Prefs.dark ? "light" : "dark") }

            // 正在播放
            Glass {
                id: now
                x: grid.u * 2; width: Theme.unit * 2 + Theme.gap; height: width
                radius: 28; preset: Theme.tile
                readonly property bool live: !!root.media
                Plate { x: 14; y: 14; width: 42; height: 42; radius: 9; color: "#2effffff"
                    Symbol { name: "headphones"; size: 22; color: Theme.onGlass2; anchors.centerIn: parent }
                    Image { anchors.fill: parent; source: root.media?.art ?? ""; visible: status === Image.Ready; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(126, 126) }
                }
                Label { x: 14; y: 63; width: parent.width - 28; text: now.live ? root.media.title || root.media.app : "未在播放"; weight: Font.DemiBold; color: Theme.onGlass; size: 12.5 }
                Label { x: 14; y: 79; width: parent.width - 28; visible: now.live && !!root.media.artist; text: root.media?.artist ?? ""; size: 11.5; color: Theme.onGlass2 }
                Row {
                    y: 100; anchors.horizontalCenter: parent.horizontalCenter; spacing: 9
                    component Key: Item {
                        id: key
                        property alias symbol: glyph.name
                        property bool on: true
                        property string act
                        property bool stop: false
                        width: 30; height: 28; opacity: on ? 1 : .35
                        Plate { anchors.fill: parent; radius: 14; smoothing: 0; color: "#2effffff"; visible: hit.pressed }
                        Symbol { id: glyph; size: key.act === "toggle" ? 22 : 19; color: Theme.onGlass; anchors.centerIn: parent }
                        TapHandler { id: hit; enabled: key.on; onTapped: Bridge.send("media", key.act) }
                    }
                    Key { symbol: "previous"; act: "previous"; on: now.live && !!root.media.previous }
                    Key { symbol: root.media?.playing ? "pause" : "play"; act: "toggle"; on: now.live }
                    Key { symbol: "next"; act: "next"; on: now.live && !!root.media.next }
                }
            }

            Tile { id: quiet; x: 0; y: grid.u * 2; symbol: "moon-fill"; text: "勿扰"; note: Prefs.quiet ? "已开启" : "已关闭"; on: Prefs.quiet; tint: Theme.indigo; onToggled: Prefs.set("quiet", !Prefs.quiet) }
            Tile { id: power; x: grid.u * 2; y: grid.u * 2; symbol: ({"power-saver": "leaf", performance: "bolt"})[root.hw.profile] ?? "gauge"; text: "电源模式"; note: root.modes[root.hw.profile] ?? "不可用"; on: root.hw.profile === "power-saver" || root.hw.profile === "performance"; tint: root.hw.profile === "power-saver" ? Theme.orange : Theme.accent; enabled: !!root.hw.profile; detail: "battery"; onToggled: root.unfold(power, "battery"); onExpand: root.unfold(power, "battery") }

            component Level: Glass {
                id: level
                property string text
                property string low
                property string high
                property string kind
                property string side
                property real value: 0
                property bool faded: false
                signal moved(real value)
                signal finished(real value)
                signal muted
                property bool stop: true
                width: parent.width; height: Theme.unit; radius: 26; preset: Theme.tile
                activeFocusOnTab: true
                Accessible.role: Accessible.Slider; Accessible.name: text
                Label { x: 18; y: 9; height: 18; text: level.text; weight: Font.DemiBold; color: Theme.onGlass }
                Symbol { x: 17; y: 35; size: 17; name: level.low; color: Theme.onGlass; TapHandler { onTapped: level.muted() } }
                Slider { id: bar; x: 42; y: 33; width: 170; onGlass: true; activeFocusOnTab: false; opacity: level.faded ? .45 : 1; value: level.value; onMoved: v => level.moved(v); onFinished: v => level.finished(v) }
                Symbol { x: 220; y: 34; size: 18; name: level.high; color: Theme.onGlass }
                Item {
                    x: parent.width - 42; y: 17; width: 30; height: 30
                    Plate { anchors.fill: parent; radius: 15; smoothing: 0; color: "#2effffff" }
                    Symbol { name: level.side; size: 16; color: Theme.onGlass; anchors.centerIn: parent }
                    TapHandler { onTapped: root.unfold(level, level.kind) }
                }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: root.unfold(level, level.kind) }
                Ring { radius: 26; shown: level.activeFocus }
                Keys.onPressed: e => { const d = e.key === Qt.Key_Left ? -1 : e.key === Qt.Key_Right ? 1 : 0; if (d) { finished(Math.max(0, Math.min(1, value + d * .05))); e.accepted = true } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Space) { root.unfold(level, kind); e.accepted = true } }
            }
            Level { id: light; y: grid.u * 3; text: "显示器"; low: "sun-low"; high: "sun-fill"; kind: "display"; side: "display"; enabled: root.hw.brightness != null; value: (root.hw.brightness ?? 0) / 100; onMoved: v => Bridge.send("brightness", Math.max(1, Math.round(v * 100))); onFinished: v => Bridge.send("brightness", Math.max(1, Math.round(v * 100))) }
            Level { id: loud; y: grid.u * 4; text: root.hw.muted ? "声音 · 已静音" : "声音"; low: root.hw.muted ? "speaker-off" : "speaker-0"; high: "speaker-3"; kind: "sound"; side: "audio-output"; faded: root.hw.muted === true; enabled: root.hw.volume != null; value: (root.hw.volume ?? 0) / 100; onMuted: Bridge.send("muted", !root.hw.muted); onMoved: v => Bridge.send("volume", Math.round(v * 100)); onFinished: v => { Bridge.send("volume", Math.round(v * 100)); if (root.hw.muted && v > 0) Bridge.send("muted", false) } }


            Glass {
                id: pill
                property bool stop: true
                y: grid.u * 5 + 2; width: words.implicitWidth + 26; height: 24; radius: 12; smoothing: 0
                anchors.horizontalCenter: parent.horizontalCenter
                preset: Theme.tile; lift: tapped.pressed ? .1 : 0
                activeFocusOnTab: true
                Label { id: words; anchors.centerIn: parent; text: "系统设置…"; size: 11.5; weight: Font.Medium; color: Theme.onGlass }
                Ring { radius: 12; smoothing: 0; shown: pill.activeFocus }
                TapHandler { id: tapped; onTapped: Desk.settings("") }
                Keys.onReturnPressed: Desk.settings("")
                Accessible.role: Accessible.Button; Accessible.name: "系统设置"
            }
        }

        // 二级面板：几何从模块连续过渡到整幅
        Glass {
            id: card
            readonly property real k: root.morph
            readonly property real tall: body.item?.implicitHeight ?? 200
            property real goal: Math.max(0, Math.min(root.from.y, sheet.height - tall))
            visible: k > .01
            preset: Theme.panel
            x: root.from.x * (1 - k); width: root.from.width + (sheet.width - root.from.width) * k
            y: root.from.y + (goal - root.from.y) * k; height: root.from.height + (tall - root.from.height) * k
            radius: root.from.height / 2 * (1 - k) + 26 * k
            opacity: Math.min(1, k * 4)
            Behavior on goal { enabled: root.morph === 1; NumberAnimation { duration: Theme.calm; easing.type: Easing.OutCubic } }
            Item {
                anchors.fill: parent; clip: true
                opacity: Math.max(0, (card.k - .3) / .7)
                Loader {
                    id: body
                    property string kind: ""
                    width: sheet.width; height: card.tall
                    focus: !!root.sub
                    readonly property string wanted: root.sub
                    onWantedChanged: if (wanted) kind = wanted
                    Component.onCompleted: if (wanted) kind = wanted
                    active: root.morph > 0 || !!root.sub
                    source: kind ? "../panels/" + kind[0].toUpperCase() + kind.slice(1) + "Panel.qml" : ""
                    onLoaded: { item.nested = true; item.forceActiveFocus() }
                }
                Connections { target: body.item; function onBack() { root.fold() } }
            }
        }
        Tip {
            id: tips
            readonly property Item over: grid.stops.find(s => s.round && s.hovered) ?? null
            target: root.sub ? null : over
            text: over?.tip ?? ""
            x: over ? Math.max(0, Math.min(sheet.width - width, over.x + over.width / 2 - width / 2)) : 0
            y: over ? over.y + over.height + 5 : 0
        }
    }
    Keys.onEscapePressed: if (sub && !Desk.detail.sub) fold(); else Desk.close()
}
