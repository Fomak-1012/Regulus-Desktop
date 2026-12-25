import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ui
import qs.core

// 程序坞。一块玻璃底托，应用在左，最小化窗口、下载与废纸篓在右。
PanelWindow {
    id: win
    required property var modelData
    screen: modelData
    anchors { bottom: true; left: true; right: true }
    margins.bottom: -4
    implicitHeight: plate + Theme.dockGap + 4 + 118
    exclusionMode: ExclusionMode.Normal
    // 下缘负边距会从保留区中扣除，这里补回
    exclusiveZone: Prefs.dock === "pin" && !Desk.full ? plate + Theme.dockGap + 4 : 0
    WlrLayershell.layer: Desk.staged ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.namespace: "regulus-glass-dock"
    color: "transparent"
    surfaceFormat.opaque: false
    readonly property real unit: ({small: .84, medium: 1, large: 1.14})[Prefs.dockSize] ?? 1
    readonly property real plate: Math.round(Theme.dockPlate * unit)
    readonly property real pitch: Theme.dockPitch * unit
    readonly property bool shown: Desk.dock > .02
    readonly property real travel: plate + Theme.dockGap + 10
    readonly property real plateTop: height - 4 - Theme.dockGap - plate + travel * (1 - Desk.dock)
    readonly property bool here: Desk.screen === modelData.name || Quickshell.screens.length === 1
    mask: Region { item: win.shown ? touch : edge }
    Component.onCompleted: Menus.anchorTo(win, 0, modelData.height - implicitHeight + 4, modelData.name)
    onImplicitHeightChanged: Menus.anchorTo(win, 0, modelData.height - implicitHeight + 4, modelData.name)
    Component.onDestruction: Menus.forget(win)
    Strip { y: win.height - 4 }
    Item { id: edge; y: win.height - 6; width: parent.width; height: Desk.full || Prefs.dock === "hide" ? 0 : 2; HoverHandler { id: brush } }
    Timer { interval: 160; running: brush.hovered && !win.shown; onTriggered: Desk.peek("dock") }

    // —— 条目 ——
    readonly property var pins: Prefs.pins.filter(id => Apps.stamp >= 0 && Apps.info(id))
    readonly property var order: carried && slotAt >= 0 ? reorder(pins, carried.replace("app:", ""), slotAt) : pins
    readonly property var items: {
        const app = id => { const a = Apps.info(id) ?? {name: id, icon: id}; return {key: "app:" + id, kind: "app", id: id, name: a.name, icon: a.icon} }
        const extra = Apps.running.filter(id => !pins.includes(id) && id !== "regulus:quick" && id !== "regulus:capture" && Apps.info(id))
        const small = Prefs.minIcon ? [] : Apps.windows.filter(w => Apps.minimized(w))
        return [...order.map(app), ...(extra.length ? [{key: "line1", kind: "line"}, ...extra.map(app)] : []), {key: "line2", kind: "line"},
            ...small.map(w => ({key: "win:" + Apps.address(w), kind: "window", window: w, name: w.title || Apps.of(w).name})),
            {key: "downloads", kind: "folder", name: "下载", icon: "folder-download"}, {key: "trash", kind: "trash", name: "废纸篓"}]
    }
    readonly property var table: { const t = {}; for (const i of items) t[i.key] = i; return t }
    FolderListModel { id: bin; folder: "file://" + Quickshell.env("HOME") + "/.local/share/Trash/files"; showHidden: true; showOnlyReadable: false }
    readonly property bool trashFull: bin.count > 0 && String(bin.folder).endsWith("/Trash/files")

    // —— 布局：以未放大的位置为准，指针下的点始终不动，邻近图标不会跳 ——
    readonly property bool lens: over && Prefs.zoom && !Theme.still && !carried
    property real engage: 0
    onLensChanged: glide.running = true
    readonly property bool zooming: engage > 0
    readonly property real swell: .20                 // 指针下的图标放大两成
    readonly property real spread: 118 * unit         // 影响半径
    readonly property bool over: hover.hovered && !Menus.active
    property bool settled: false
    Timer { running: true; interval: 700; onTriggered: win.settled = true }
    property real aim: 0                              // 平滑后的指针位置
    property real point: 0
    onPointChanged: if (lens) glide.running = true
    // 放大量追随指针：进入时每帧靠近三成，离开时两成，停稳后不再请求新帧
    FrameAnimation {
        id: glide
        running: false
        onTriggered: {
            const step = Math.min(4, Math.max(.5, frameTime * 60)), a = 1 - Math.pow(1 - (win.lens ? .32 : .20), step)
            // 进入时 hovered 可能先于坐标更新。首帧直接从落点放大，离开时原地收回。
            const e = win.engage + ((win.lens ? 1 : 0) - win.engage) * a
            const x = !win.lens ? win.aim : !win.zooming ? win.point : win.aim + (win.point - win.aim) * (1 - Math.pow(.5, step))
            const still = Math.abs((win.lens ? 1 : 0) - e) < .004 && (!win.lens || Math.abs(win.point - x) < .2)
            win.aim = still && win.lens ? win.point : x
            win.engage = still ? (win.lens ? 1 : 0) : e
            if (still) running = false
        }
    }
    readonly property var base: {
        const w = items.map(i => i.kind === "line" ? 17 * unit : pitch), total = w.reduce((a, b) => a + b, 0), x = []
        let p = (win.width - total) / 2
        for (const v of w) { x.push(p); p += v }
        return {x: x, w: w, total: total}
    }
    readonly property var layout: {
        const n = items.length, s = [], w = []
        for (let i = 0; i < n; i++) {
            let k = 0
            if (engage > 0 && items[i].kind !== "line") { const d = Math.min(1, Math.abs(aim - base.x[i] - base.w[i] / 2) / spread); k = (Math.cos(d * Math.PI) + 1) / 2 }
            s.push(1 + swell * k * engage); w.push(base.w[i] * s[i])
        }
        let j = base.x.findIndex((x, i) => aim < x + base.w[i]); if (j < 0) j = n - 1
        const f = n ? Math.max(0, Math.min(1, (aim - base.x[j]) / base.w[j])) : 0
        let before = 0; for (let i = 0; i < j; i++) before += w[i]
        let p = engage > 0 ? base.x[j] + f * base.w[j] - before - f * w[j] : (n ? base.x[0] : 0)
        const x = []; for (const v of w) { x.push(p); p += v }
        return {x: x, w: w, s: s, end: p}
    }
    readonly property real pad: 9 * unit
    function indexAt(px) { for (let i = 0; i < items.length; i++) if (px >= base.x[i] && px < base.x[i] + base.w[i]) return i; return -1 }
    readonly property int hovered: hover.hovered && !carried ? indexAt(point) : -1
    property int pressed: -1

    Glass {
        id: glass
        x: (win.layout.x[0] ?? 0) - win.pad; y: win.plateTop
        width: (win.layout.end ?? 0) - (win.layout.x[0] ?? 0) + win.pad * 2; height: win.plate
        radius: Theme.dockRadius * win.unit
        preset: Theme.plate
        visible: win.shown
        Behavior on width { enabled: !win.zooming && win.settled; NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
        Behavior on x { enabled: !win.zooming && win.settled; NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
    }
    Item { id: touch; x: glass.x; y: win.plateTop - (win.zooming ? 12 : 0); width: glass.width; height: win.height - y
        HoverHandler { id: hover; onHoveredChanged: Desk.overDock = hovered; onPointChanged: if (hovered) win.point = point.scenePosition.x }
    }
    Repeater {
        id: icons
        model: ScriptModel { values: win.items.map(i => i.key) }
        DockIcon { dock: win; visible: win.shown }
    }

    // 名称气泡
    Glass {
        id: tip
        readonly property int target: win.hovered
        readonly property var item: target >= 0 ? win.items[target] : null
        property string text: ""
        property real middle: 0
        readonly property bool on: !!item && item.kind !== "line" && !Menus.active && win.pressed < 0 && !Desk.busy
        onItemChanged: if (item?.name) { text = item.name; middle = Qt.binding(() => tip.target >= 0 ? win.layout.x[tip.target] + win.layout.w[tip.target] / 2 : tip.middle) }
        visible: opacity > 0
        opacity: on ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 100 } }
        width: Math.min(320, name.implicitWidth) + 22; height: 27
        x: Math.max(6, Math.min(win.width - width - 6, middle - width / 2))
        y: win.plateTop - height - 10 - (win.zooming ? Theme.dockIcon * win.unit * win.swell * win.engage : 0)
        radius: height / 2; smoothing: 0
        preset: Theme.menu
        Label { id: name; anchors.centerIn: parent; width: Math.min(320, implicitWidth); text: tip.text }
    }

    // —— 窗口最小化的落点 ——
    // 默认收进应用图标。改为收在右侧时，已最小化的报告缩略图所在位置，其余报告收进来之后会占的位置。合成器据此安排形变的终点。
    // 程序坞隐藏时落到同一横向位置的屏幕下缘
    readonly property string berths: {
        if (!Desk.frames || !here) return ""
        const small = Prefs.minIcon ? [] : Apps.windows.filter(w => Apps.minimized(w)), line = items.findIndex(i => i.key === "line2"), y = Desk.dockOn ? Math.round(modelData.height - Theme.dockGap - plate / 2 - 2 * unit) : modelData.height - 4
        return Apps.windows.map(w => {
            const a = Apps.address(w).replace("address:", ""); if (!a) return ""
            if (Prefs.minIcon) { const i = items.findIndex(i => i.kind === "app" && i.id === Apps.idOf(w)); return i < 0 ? "" : `${a}=${Math.round(base.x[i] + pitch / 2)},${y}` }
            const at = small.indexOf(w)
            if (at >= 0) return `${a}=${Math.round(base.x[line + 1 + at] + pitch / 2)},${y}`
            const rank = Apps.windows.filter((o, i) => small.includes(o) && i < Apps.windows.indexOf(w)).length
            return `${a}=${Math.round(base.x[line] - pitch / 2 + base.w[line] + pitch * (rank + .5))},${y}`
        }).join(" ")
    }
    onBerthsChanged: tell.restart()
    Timer { id: tell; interval: 30; onTriggered: if (Desk.frames) Hyprland.dispatch(`regulus:dock ${win.modelData.name} ${win.berths}`) }

    // —— 输入 ——
    property string carried: ""
    property real carryX: 0
    property real carryY: 0
    property int slotAt: -1
    function reorder(list, id, at) { const r = list.filter(x => x !== id); if (at >= 0) r.splice(Math.min(at, r.length), 0, id); return r }
    MouseArea {
        id: mouse
        anchors.fill: touch
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property int from: -1
        property point start
        preventStealing: true
        pressAndHoldInterval: 420
        onPressed: e => {
            // 底托在放大时会向两边伸展，按下与拖动都用窗口坐标判断。
            from = win.indexAt(e.x + x); start = Qt.point(e.x + x, e.y + y)
            if (e.button === Qt.RightButton) { if (from >= 0) win.menu(from); return }
            win.pressed = from
        }
        onPositionChanged: e => {
            if (!(pressedButtons & Qt.LeftButton)) return
            const it = win.items[from]
            if (!win.carried && it?.kind === "app" && Math.hypot(e.x + x - start.x, e.y + y - start.y) > 7) { win.carried = it.key; win.pressed = -1; if (!win.pins.includes(it.id)) win.slotAt = -1 }
            if (win.carried) {
                win.carryX = e.x + x; win.carryY = e.y + y
                const n = win.pins.length, first = win.base.x[0]
                win.slotAt = e.y < -46 ? -1 : Math.max(0, Math.min(n, Math.round((win.carryX - first) / win.pitch - .5)))
            } else win.pressed = win.indexAt(e.x + x) === from ? from : -1
        }
        onReleased: e => {
            if (win.carried) {
                const id = win.carried.replace("app:", ""), next = win.reorder(win.pins, id, win.slotAt)
                win.carried = ""; win.slotAt = -1
                if (next.length && JSON.stringify(next) !== JSON.stringify(win.pins)) Prefs.set("pins", next)
            } else if (e.button === Qt.LeftButton && win.pressed >= 0) win.act(win.items[win.pressed], win.pressed)
            win.pressed = -1
        }
        onCanceled: { win.pressed = -1; win.carried = ""; win.slotAt = -1 }
        onPressAndHold: e => { if (!win.carried && win.pressed >= 0 && e.button === Qt.LeftButton) { win.menu(win.pressed); win.pressed = -1 } }
        onWheel: e => { const it = win.items[win.indexAt(e.x + x)]; if (it?.kind === "app") win.cycle(it.id, (e.angleDelta.y || e.pixelDelta.y) < 0 ? 1 : -1) }
    }
    // 拖动中的图标。离开本窗口的范围后由全屏浮层继续显示
    readonly property bool lifted: !!carried && carryY < 78 * unit
    AppIcon { visible: !!win.carried && !win.lifted; icon: Apps.info(win.carried.replace("app:", ""))?.icon ?? ""; size: Theme.dockIcon * win.unit; x: win.carryX - width / 2; y: win.carryY - height / 2; opacity: win.slotAt < 0 ? .7 : 1 }
    readonly property var carry: carried ? ({icon: Apps.info(carried.replace("app:", ""))?.icon ?? "", size: Theme.dockIcon * unit, x: carryX, y: modelData.height - height + 4 + carryY, off: slotAt < 0, lifted: lifted, screen: modelData.name}) : null
    onCarryChanged: Desk.carry = carry
    DropArea {
        anchors.fill: touch
        keys: ["text/uri-list"]
        onPositionChanged: d => { win.point = d.x + x }
        onDropped: d => {
            const it = win.items[win.indexAt(d.x + x)], paths = d.urls.map(u => decodeURIComponent(u.toString().replace("file://", "")))
            if (it?.kind === "trash") { Quickshell.execDetached(["gio", "trash", ...paths]); d.accept() }
            else if (it?.kind === "folder") Desk.say("请在“文件管理”中移动到“下载”")
            else if (it?.kind === "app" && it.id === "org.gnome.TextEditor") Quickshell.execDetached(["gnome-text-editor", ...paths])
        }
    }
    property var wheel: 0
    function cycle(id, d) {
        const now = Date.now(); if (now - wheel < 160) return; wheel = now
        const list = Apps.windowsOf(id).filter(w => !Apps.minimized(w)); if (!list.length) return
        const i = list.indexOf(Desk.front); Apps.focus(list[(i + d + list.length) % list.length])
    }
    function act(it, i) {
        Desk.closePanels()
        if (it.kind === "app") Apps.activate(it.id)
        else if (it.kind === "window") Apps.restore(it.window)
        else if (it.kind === "trash") { Apps.launching("org.gnome.Nautilus"); Apps.files("trash:///") }
        else if (it.kind === "folder") { const s = Menus.locate(icons.itemAt(i), icons.itemAt(i).width / 2, 0); Desk.show("panel", {kind: "stack", x: s.x, screen: win.modelData.name, below: false}) }
    }
    function menu(i) {
        const it = items[i], anchor = icons.itemAt(i)
        if (!it || !anchor) return
        Desk.closePanels()
        let list = []
        if (it.kind === "app") {
            const mine = Apps.windowsOf(it.id), pinned = pins.includes(it.id), info = Apps.info(it.id)
            for (const w of mine) list.push({text: (w.title || "未命名").substring(0, 44), checked: w === Desk.front ? true : Apps.minimized(w) ? "mixed" : false, action: () => Apps.focus(w)})
            if (mine.length) list.push({line: true})
            for (const a of info?.entry?.actions ?? []) list.push({text: names[a.id] ?? a.name, action: () => Apps.launch(it.id, a)})
            if (list.length && !list[list.length - 1].line) list.push({line: true})
            list.push({text: "选项", items: [{text: "在程序坞中保留", checked: pinned, action: () => Prefs.set("pins", pinned ? pins.filter(x => x !== it.id) : [...pins, it.id])}, {text: "程序坞设置…", action: () => Desk.settings("dock")}]}, {line: true})
            if (mine.length) {
                const live = mine.filter(w => !Apps.minimized(w))
                list.push({text: "显示所有窗口", action: () => Desk.show("overview")}, live.length ? {text: "隐藏", action: () => live.forEach(Apps.minimize)} : {text: "显示", action: () => mine.forEach(Apps.restore)}, {text: "退出", action: () => mine.forEach(w => w.close())})
            } else list.push({text: "打开", action: () => Apps.launch(it.id)})
        } else if (it.kind === "trash") list = [{text: "打开", action: () => Apps.files("trash:///")}, {line: true}, {text: "清倒废纸篓…", enabled: trashFull, action: empty}]
        else if (it.kind === "folder") list = [{text: "打开“下载”", action: () => Desk.place("DOWNLOAD")}, {text: "显示最近的项目", action: () => act(it, i)}]
        else if (it.kind === "window") list = [{text: "还原", action: () => Apps.restore(it.window)}, {text: "关闭窗口", action: () => it.window.close()}]
        else list = [{text: "启用放大", checked: Prefs.zoom, action: () => Prefs.set("zoom", !Prefs.zoom)}, {text: "自动隐藏", checked: Prefs.dock === "peek", action: () => Prefs.set("dock", Prefs.dock === "peek" ? "pin" : "peek")}, {text: "大小", items: [["小", "small"], ["中", "medium"], ["大", "large"]].map(p => ({text: p[0], checked: Prefs.dockSize === p[1], action: () => Prefs.set("dockSize", p[1])}))}, {line: true}, {text: "程序坞设置…", action: () => Desk.settings("dock")}]
        Menus.open(anchor, list, {mode: "above", owner: "dock"})
    }
    readonly property var names: ({"new-window": "新建窗口", "new-private-window": "新建无痕窗口", "new-empty-window": "新建空窗口", "new-document": "新建文稿"})
    function empty() {
        Desk.alert({icon: "user-trash-full", title: "要永久删除废纸篓中的项目吗？", text: `共 ${bin.count} 项。此操作无法撤销。`, buttons: [{text: "取消"}, {text: "清倒废纸篓", danger: true, action: () => Quickshell.execDetached(["gio", "trash", "--empty"])}]})
    }
}
