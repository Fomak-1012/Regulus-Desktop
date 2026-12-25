import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.SystemTray
import qs.ui
import qs.core
import "menus.js" as Table

// 贯穿全宽的透明菜单栏。左侧为系统入口与应用名，应用的菜单收在应用名里，右侧为状态。
PanelWindow {
    id: win
    required property var modelData
    screen: modelData
    anchors { top: true; left: true; right: true }
    margins.top: -4
    implicitHeight: Theme.bar + 4
    exclusionMode: ExclusionMode.Normal
    // 上缘负边距会从保留区中扣除，这里补回
    exclusiveZone: Prefs.top === "pin" && !Desk.full ? Theme.bar + 4 : 0
    WlrLayershell.layer: Desk.staged ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.namespace: "regulus-glass-bar"
    color: "transparent"
    surfaceFormat.opaque: false
    readonly property bool shown: Desk.top > .02
    mask: Region { item: win.shown ? bar : edge }
    Component.onCompleted: Menus.anchorTo(win, 0, -4, modelData.name)
    Component.onDestruction: Menus.forget(win)

    Strip {}
    // 隐藏时只留两个像素的感应边，停留片刻才呼出。全屏时不响应。
    Item { id: edge; y: 4; width: parent.width; height: Desk.full || Prefs.top === "hide" ? 0 : 2; HoverHandler { id: brush } }
    Timer { interval: 130; running: brush.hovered && !win.shown; onTriggered: Desk.peek("top") }

    // 壁纸上缘较亮时改用深色文字
    readonly property real light: Prefs.wallpaper ? Bridge.shade ?? .2 : Theme.dark ? .1 : .8
    // 覆盖在窗口之上时加一层玻璃，保证可读
    readonly property bool overlay: !(Prefs.top === "pin" && !Desk.full)
    readonly property bool plated: overlay || Lens.reduced
    readonly property color ink: plated ? Theme.ink : light > .62 ? "#e0000000" : "#ffffff"

    Item {
        id: bar
        width: parent.width; height: Theme.bar
        // 概览展开时让位给工作区栏
        y: 4 - (Theme.bar + 6) * Math.max(1 - Desk.top, Desk.staged ? Math.min(1, Desk.overview * 2) : 0)
        HoverHandler { onHoveredChanged: Desk.overTop = hovered }
        Glass {
            anchors { fill: parent; topMargin: -20 }
            visible: win.plated && win.shown
            radius: 0
            preset: Theme.menu
            shadow: .1; shadowSize: 12; rim: 0
        }

        // —— 左侧 ——
        readonly property var app: Desk.app ?? Apps.info("org.gnome.Nautilus")
        readonly property var table: Desk.front || (app?.id === "org.gnome.Nautilus") ? Table.of(app?.id ?? "") : ({})
        readonly property var titles: {
            const list = [{key: "system", logo: true}]
            if (app) list.push({key: "app", text: app.name, bold: true})
            return list
        }
        Row {
            id: left
            x: 9; height: parent.height
            Repeater {
                id: heads
                model: bar.titles
                Item {
                    id: head
                    required property var modelData
                    required property int index
                    readonly property bool open: Menus.active && Menus.owner === "bar:" + modelData.key
                    width: modelData.logo ? 36 : label.implicitWidth + 22
                    height: parent.height
                    Plate {
                        x: head.modelData.logo ? 0 : -4.5; width: parent.width - x * 2
                        height: Theme.barPill; radius: height / 2; smoothing: 0
                        anchors.verticalCenter: parent.verticalCenter
                        color: win.ink.hslLightness > .5 ? "#30ffffff" : "#1f000000"
                        opacity: head.open ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 80 } }
                    }
                    Symbol { visible: !!head.modelData.logo; name: "regulus"; size: 16.5; color: win.ink; anchors.centerIn: parent }
                    Label { id: label; visible: !head.modelData.logo; text: head.modelData.text ?? ""; weight: head.modelData.bold ? Font.Bold : Font.Medium; color: win.ink; anchors.centerIn: parent }
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: head.modelData.logo ? "系统菜单" : label.text
                }
            }
        }
        MouseArea {
            x: left.x; width: left.width; height: parent.height
            hoverEnabled: true
            property bool fresh: false
            function at(x) { for (let i = 0; i < heads.count; i++) { const h = heads.itemAt(i); if (x >= h.x && x < h.x + h.width) return i } return -1 }
            onPressed: e => { const i = at(e.x); if (i < 0) return; const key = "bar:" + bar.titles[i].key; fresh = !(Menus.active && Menus.owner === key); if (fresh) bar.unfold(i); else Menus.close(false) }
            onPositionChanged: e => {
                if (e.y > height && pressed) { const p = Menus.locate(this, e.x, e.y); Menus.pointer(p.x, p.y); return }
                const i = at(e.x)
                if (i >= 0 && Menus.active && Menus.owner.startsWith("bar:") && Menus.owner !== "bar:" + bar.titles[i].key) bar.unfold(i)
            }
            onReleased: e => { if (e.y > height + 4) { const p = Menus.locate(this, e.x, e.y); Menus.drop(p.x, p.y) } }
        }
        function unfold(i) {
            const t = titles[i], h = heads.itemAt(i)
            const items = t.key === "system" ? system() : main()
            Desk.closePanels()
            Menus.open(h, items, {owner: "bar:" + t.key, x: t.logo ? 0 : -5})
        }
        function step(d) {
            const i = titles.findIndex(t => "bar:" + t.key === Menus.owner)
            if (i >= 0) unfold((i + d + titles.length) % titles.length)
        }
        Connections { target: Desk; function onSiblingMenu(d) { if (win.screen.name === Desk.screen || Quickshell.screens.length === 1) bar.step(d) } function onMenuKey() { if (win.screen.name === Desk.screen || Quickshell.screens.length === 1) { Menus.byKeys = true; bar.unfold(0) } } }

        // 把数据表换成可执行的菜单项
        function bind(items) {
            const w = Desk.front, a = Apps.address(w)
            return items.filter(m => w || m.place || m.line || m.text === "新建窗口").map(m => {
                if (m.line) return m
                const o = {text: m.text, keys: m.keys, symbol: m.symbol}
                if (m.place) o.action = () => Desk.place(m.place)
                else if (m.run) o.action = () => Desk.run(m.run)
                else if (!w) o.action = () => Apps.launch("org.gnome.Nautilus")
                else { o.enabled = !!a; o.action = () => Desk.sendKeys(m.send, a) }
                return o
            }).filter((m, i, l) => !(m.line && (i === 0 || i === l.length - 1 || l[i - 1].line)))
        }
        function system() {
            const n = Bridge.versions?.ubuntu?.updates
            return [
                {text: "关于本机", symbol: "laptop", action: () => Desk.settings("about")}, {line: true},
                {text: "系统设置…", symbol: "gear", keys: "Super+,", action: () => Desk.settings("")},
                {text: "软件更新…", symbol: "sync", hint: n > 0 ? n + " 项更新" : "", action: () => Desk.settings("update")}, {text: "键盘快捷键", symbol: "keyboard", action: () => Desk.settings("keyboard")}, {line: true},
                {text: "最近使用的项目", symbol: "clock", enabled: Bridge.recent.length > 0, items: Bridge.recent.map(f => ({text: f.name, icon: Desk.fileIcon(f.kind), action: () => Bridge.send("open", f.path)}))}, {line: true},
                {text: "强制退出", symbol: "warning", enabled: Apps.running.length > 0, items: Apps.running.map(id => { const a = Apps.info(id) ?? {name: id, icon: id}; return {text: a.name, icon: a.icon, action: () => Desk.forceQuit(id)} })}, {line: true},
                {text: "睡眠", symbol: "moon", action: () => Desk.run("sleep")}, {text: "重新启动…", symbol: "refresh", action: () => Desk.run("restart")}, {text: "关机…", symbol: "power", action: () => Desk.run("shutdown")}, {line: true},
                {text: "锁定屏幕", symbol: "lock", keys: "Super+L", action: () => Desk.run("lock")}, {text: "退出登录…", symbol: "logout", action: () => Desk.run("logout")}
            ]
        }
        function main() {
            const id = app.id, w = Desk.front, t = table, list = []
            const own = (t.menus ?? []).filter(m => w || m.title === "前往" || m.title === "文件").map(m => ({text: m.title, items: bind(m.items)}))
            if (w) own.push({text: "窗口", items: window()})
            const guide = help()
            const call = c => () => Desk.activateAction(c)
            if (t.about && w) list.push({text: `关于“${app.name}”`, action: call(t.about)}, {line: true})
            if (id === "regulus:settings") list.push({text: "关于本机", action: () => Desk.settings("about")}, {line: true})
            if (w && (t.prefs || t.prefsKey)) list.push({text: "设置…", keys: t.prefsKey ? Table.shortcut(t.prefsKey) : undefined, symbol: "gear", action: t.prefs ? call(t.prefs) : () => Desk.sendKeys(t.prefsKey, Apps.address(w))}, {line: true})
            list.push(...own)
            if (guide.length) list.push({text: "帮助", items: guide})
            if (list.length) list.push({line: true})
            for (const a of app.entry?.actions ?? []) list.push({text: Table.actions[a.id] ?? a.name, action: () => Apps.launch(id, a)})
            if (list.length && !list[list.length - 1].line) list.push({line: true})
            if (w) {
                const others = Apps.windows.filter(x => Apps.idOf(x) !== id && !Apps.minimized(x)), hidden = Apps.windows.filter(x => Apps.minimized(x))
                list.push({text: `隐藏“${app.name}”`, action: () => Apps.windowsOf(id).filter(x => !Apps.minimized(x)).forEach(Apps.minimize)}, {text: "隐藏其他", enabled: others.length > 0, action: () => others.forEach(Apps.minimize)}, {text: "全部显示", enabled: hidden.length > 0, action: () => hidden.forEach(Apps.restore)}, {line: true},
                    {text: `退出“${app.name}”`, keys: Apps.windowsOf(id).length === 1 ? "Super+Q" : undefined, action: () => Apps.windowsOf(id).forEach(x => x.close())})
            } else list.push({text: "打开“文件管理”", action: () => Apps.launch("org.gnome.Nautilus")})
            return list
        }
        function window() {
            const w = Desk.front, a = Apps.address(w), n = Apps.peer(w), floating = !!n?.lastIpcObject?.floating
            const mine = w ? Apps.windowsOf(Apps.idOf(w)) : []
            const list = [
                {text: "最小化", symbol: "minus", keys: "Super+Shift+M", enabled: !!w, action: () => Apps.minimize(w)}, {text: "缩放", symbol: "expand", enabled: !!w, action: () => Desk.zoomWindow(w)}, {text: "进入全屏幕", keys: "Super+F", enabled: !!w, action: () => Hyprland.dispatch("fullscreen 0")}, {line: true},
                {text: "左半边", symbol: "split", enabled: !!w, action: () => Desk.tile(w, "left")}, {text: "右半边", symbol: "split", enabled: !!w, action: () => Desk.tile(w, "right")}, {text: floating ? "返回平铺" : "改为浮动", symbol: "window", keys: "Super+V", enabled: !!w, action: () => Hyprland.dispatch("togglefloating " + a)},
                {text: "移到桌面", symbol: "overview", enabled: !!w, items: [1, 2, 3].map(i => ({text: "桌面 " + i, checked: n?.workspace?.id === i, keys: "Super+Shift+" + i, action: () => Hyprland.dispatch(`movetoworkspace ${i},${a}`)}))}, {line: true},
                {text: "显示所有窗口", symbol: "overview", keys: "Super+Tab", action: () => Desk.show("overview")}
            ]
            if (mine.length) list.push({line: true}, ...mine.map(x => ({text: (x.title || "未命名").substring(0, 48), checked: x === w ? true : Apps.minimized(x) ? "mixed" : false, action: () => Apps.focus(x)})))
            return list
        }
        function help() {
            const list = []
            if (Desk.front && table.help) list.push({text: `“${app.name}”帮助`, symbol: "question", action: () => Desk.activateAction(table.help)}, {text: `“${app.name}”快捷键`, action: () => Desk.activateAction(table.keysheet)})
            return list
        }

        // —— 右侧 ——
        Row {
            anchors { right: parent.right; rightMargin: 8 }
            height: parent.height
            Repeater {
                model: SystemTray.items
                StatusItem {
                    id: tray
                    required property var modelData
                    visible: !/fcitx/i.test(modelData.id)
                    width: visible ? 32 : 0
                    ink: win.ink; tip: modelData.tooltipTitle || modelData.title || modelData.id
                    Image { width: 16; height: 16; y: 7; source: tray.modelData.icon; sourceSize: Qt.size(32, 32) }
                    onHit: if (modelData.hasMenu && modelData.onlyMenu) Desk.trayMenu(tray, modelData); else modelData.activate()
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: Desk.trayMenu(tray, tray.modelData) }
                }
            }
            StatusItem {
                panel: "input"; ink: win.ink; tip: "输入法"; visible: Ime.present; width: visible ? 36 : 0
                Item {
                    width: 18.5; height: parent.height
                    Plate { width: 18.5; height: 14.6; radius: 4; anchors.centerIn: parent; color: "transparent"; border: win.ink; borderWidth: 1.25 }
                    Label { text: Ime.badge; size: 10; weight: Font.DemiBold; color: win.ink; anchors.centerIn: parent }
                }
            }
            StatusItem { panel: "machine"; symbol: "chip"; glyph: 17; ink: win.ink; tip: "硬件"; pad: 8 }
            StatusItem {
                panel: "battery"; ink: win.ink; tip: "电池"; pad: 9
                Row {
                    height: parent.height; spacing: 5
                    Label { visible: Prefs.percent && Bridge.hardware.battery != null; text: (Bridge.hardware.battery ?? "–") + "%"; digits: true; size: 12.5; weight: Font.Medium; color: win.ink; height: parent.height }
                    Battery { level: Bridge.hardware.battery ?? -1; charging: !!Bridge.hardware.ac; saver: Bridge.hardware.profile === "power-saver"; ink: win.ink; anchors.verticalCenter: parent.verticalCenter }
                }
            }
            StatusItem { panel: "network"; symbol: Net.symbol; glyph: 18.5; ink: win.ink; tip: "Wi‑Fi"; pad: 9.2 }
            StatusItem { panel: "launcher"; symbol: "search"; glyph: 16.5; ink: win.ink; tip: "聚焦搜索" }
            StatusItem { panel: "center"; symbol: "switches"; glyph: 16.5; ink: win.ink; tip: "控制中心" }
            StatusItem {
                panel: "history"; ink: win.ink; tip: "通知中心"; pad: 11
                Label { text: Clock.text; digits: true; weight: Font.Medium; color: win.ink; height: parent.height }
            }
        }
        // 空白处双击回到桌面菜单的行为保留给系统，避免误触
    }
}
