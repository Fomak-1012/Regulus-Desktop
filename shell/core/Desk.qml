pragma Singleton
import QtQuick
import QtCore
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ui

// 桌面状态机：菜单栏、程序坞、概览与各浮层的显隐、手势进度和焦点归还。
Singleton {
    id: desk
    readonly property bool frames: Quickshell.env("REGULUS_FRAME") === "1"
    // 0–1 进度。拖动时直接跟手，松开后用动画收束，可随时反向。
    // 三者由弹簧驱动，读取用这里的数值，改变一律经 go()
    readonly property real top: springs.top.value
    readonly property real dock: springs.dock.value
    readonly property real overview: springs.overview.value
    readonly property var springs: ({top: topSpring, dock: dockSpring, overview: overviewSpring})
    readonly property bool dockOn: dockSpring.goal > .5
    Spring { id: topSpring; value: 1; goal: 1; stiffness: 380; damping: 38 }
    Spring { id: dockSpring; value: 1; goal: 1; stiffness: 330; damping: 35 }
    Spring { id: overviewSpring; stiffness: 300; damping: 33 }
    function go(name, to, push) { springs[name].to(to, push) }
    property real offset: 0
    property string dragging: ""
    property real initial: 0
    property double dragStarted: 0
    property real dragPeak: 0
    property var trail: []              // 最近的手势位置，用来估计速度
    Behavior on offset { enabled: desk.dragging !== "workspace"; NumberAnimation { duration: Theme.calm; easing.type: Easing.OutCubic } }

    // 从程序坞拖出的图标
    property var carry: null
    // 当前浮层：center history launcher overview switcher panel alert capture
    property string popup: ""
    property var detail: ({})
    property int serial: 0
    readonly property bool busy: popup !== "" || Menus.active
    property string settingsPage: ""
    property bool settingsOpen: false
    property bool locked: false
    property bool staged: false         // 概览已铺满屏幕，程序坞随之上移一层

    readonly property bool full: !!ToplevelManager.activeToplevel?.fullscreen
    readonly property int space: Math.max(1, Hyprland.focusedWorkspace?.id ?? 1)
    readonly property string screen: Hyprland.focusedMonitor?.name ?? ""

    // 菜单打开时键盘焦点在浮层上，前台应用保持为打开前的窗口。
    property var front: null
    function pick() {
        if (busy) return
        const next = ToplevelManager.activeToplevel
        front = next
        Apps.touch(front)
    }
    Connections { target: ToplevelManager; function onActiveToplevelChanged() { regain.restart() } }
    Connections { target: Menus; function onActiveChanged() { regain.restart() } }
    onPopupChanged: regain.restart()
    Timer { id: regain; interval: 30; onTriggered: desk.pick() }
    readonly property var app: front ? Apps.of(front) : null

    signal said(string text)
    function say(text) { if (text) said(text) }

    function show(name, data) {
        Menus.close(false)
        // 同一面板再次呼出时收起，换成另一项则直接切换
        if (name === popup && !(data?.keep) && (name !== "panel" || data?.kind === detail.kind)) { close(); return }
        detail = data ?? {}
        popup = name
        serial++
        go("overview", name === "overview" ? 1 : 0)
        if (["center", "history", "panel"].includes(name) && !full) go("top", 1)
        if (name === "center") Bridge.send("refresh", true)
    }
    function close() {
        Menus.close(false)
        popup = ""
        go("overview", 0)
        rest()
    }
    function settings(page) { Menus.close(false); popup = ""; settingsPage = page || settingsPage || "appearance"; settingsOpen = true; settingsAsked() }
    // 快速预览的内容，null 为关闭。阅读位置按文件保留到本次会话结束。
    property var previewed: null
    property var papers: ({})
    function closePreview() { if (!previewed) return; previewed = null; Bridge.send("preview.close") }
    signal settingsAsked()
    signal settingsMark(string key)     // 搜索命中的条目短暂高亮

    // 没有固定的栏在离开后自动收回
    function rest() { if (full || Prefs.top !== "pin") topTimer.restart(); if (full || Prefs.dock !== "pin") dockTimer.restart() }
    property bool overTop: false
    property bool overDock: false
    Timer { id: topTimer; interval: 1100; onTriggered: { if (Prefs.top === "pin" && !desk.full) return; if (desk.overTop || desk.busy || desk.dragging) restart(); else desk.go("top", 0) } }
    Timer { id: dockTimer; interval: 1100; onTriggered: { if (Prefs.dock === "pin" && !desk.full) return; if (desk.overDock || desk.busy || desk.dragging) restart(); else desk.go("dock", 0) } }
    function peek(name) {
        if (busy || dragging || full) return
        go(name, 1)
        ;(name === "dock" ? dockTimer : topTimer).restart()
    }
    function flip(name) {
        const timer = name === "dock" ? dockTimer : topTimer
        timer.stop()
        if (name === "top" && ["center", "history", "panel"].includes(popup)) close()
        if (springs[name].goal > .5) go(name, 0)
        else { go(name, 1); if (Prefs[name] === "peek") timer.restart() }
    }
    onFullChanged: { go("top", !full && Prefs.top === "pin" ? 1 : 0); go("dock", !full && Prefs.dock === "pin" ? 1 : 0) }
    Connections {
        target: Prefs
        function onTopChanged() { topTimer.stop(); desk.go("top", Prefs.top === "pin" && !desk.full ? 1 : 0) }
        function onDockChanged() { dockTimer.stop(); desk.go("dock", Prefs.dock === "pin" && !desk.full ? 1 : 0) }
    }

    // 触控板手势。阈值以内回弹，取消时回到开始前的状态。
    function drag(g) {
        const [k, v, s] = g
        if (s === "begin") {
            dragging = k
            initial = k === "workspace" ? space : desk[k]
            dragStarted = Date.now()
            dragPeak = 0
            trail = []
            if (k === "dock") dockTimer.stop()
            if (k === "top") topTimer.stop()
            if (k === "overview" && popup !== "overview") { Menus.close(false); popup = ""; detail = {}; popup = "overview"; serial++ }
        }
        if (k !== dragging) return
        if (k === "workspace") { offset = s === "move" ? v : 0; if (s === "end" || s === "cancel") dragging = ""; return }
        const target = Math.max(0, Math.min(1, initial + v))
        const now = Date.now()
        if (s === "move") {
            if (k === "overview") dragPeak = Math.max(dragPeak, v)
            trail = [...trail.filter(p => now - p[0] < 90), [now, target]]
            if (!Prefs.still) springs[k].set(target)
            return
        }
        if (s !== "end" && s !== "cancel") return
        dragging = ""
        // 松手时的速度参与判断，并交给弹簧继续。样本太少或已停住时按位置决定
        const recent = trail.filter(p => now - p[0] < 90), first = recent[0], latest = recent[recent.length - 1]
        let push = s === "end" && recent.length > 2 ? (latest[1] - first[1]) / Math.max(.008, (latest[0] - first[0]) / 1000) : 0
        let threshold = .45
        if (k === "overview" && initial < .5 && s === "end") {
            // 快速上滑可能只有起止两包。用终点的累计位移判断，明显折返时不沿用上滑惯性。
            if (dragPeak - v > .06) push = Math.min(0, push)
            else threshold = now - dragStarted <= 150 ? .18 : .33
            if (v < .18) push = Math.min(0, push)
        }
        const last = s === "cancel" ? initial : target + Math.max(-.42, Math.min(.42, push * .16)) >= threshold ? 1 : 0
        go(k, last, Math.max(-12, Math.min(12, push)))
        if (k === "overview") popup = last > .5 ? "overview" : ""
        else if (k === "top" && !last && ["center", "history", "panel"].includes(popup)) close()
        else if (last && Prefs[k] === "peek") (k === "dock" ? dockTimer : topTimer).restart()
    }

    function run(name) {
        switch (name) {
        case "locked": locked = true; break
        case "unlocked": locked = false; break
        case "escape": if (Menus.active) Menus.close(false); else close(); break
        case "top": case "dock": flip(name); break
        case "overview": case "center": case "history": show(name); break
        case "launcher": show("launcher", {mode: ""}); break
        case "clipboard": show("launcher", {mode: "clip"}); break
        case "capture": Shots.begin(); break
        case "settings": settings(""); break
        case "switcher": cycle(1); break
        case "switcher-back": cycle(-1); break
        case "switcher-commit": commit(); break
        case "displays": show("panel", {kind: "display", x: (Hyprland.focusedMonitor?.width ?? 2160) / (Hyprland.focusedMonitor?.scale ?? 1.5) - 330, screen: screen}); break
        case "lock": case "sleep": case "restart": case "shutdown": case "logout": power(name); break
        case "quickterm": case "quick": Apps.workflow("quick"); break
        case "terminal": Apps.workflow("terminal"); break
        case "minimize": if (front) Apps.minimize(front); break
        }
    }
    // 应用切换。候选与选中项存在这里，轻按时松开 Alt 早于界面出现也能完成切换；按住片刻才显示界面。
    property var rack: []
    property int aim: 0
    property bool racked: false
    Timer { id: hang; interval: 110; onTriggered: desk.racked = desk.popup === "switcher" }
    function cycle(d) {
        if (popup !== "switcher") {
            const l = Apps.ordered(Apps.windows).map(w => Apps.idOf(w))
            rack = l.filter((id, i) => id && l.indexOf(id) === i); aim = 0
            racked = false; show("switcher"); hang.restart()
        }
        if (rack.length) aim = (aim + d + rack.length) % rack.length
    }
    function commit() { if (popup !== "switcher") return; const id = rack[aim], seen = racked; close(); if (!id) return; if (seen) later(() => Apps.activate(id)); else Apps.activate(id) }

    // 电源动作：测试环境只提示，不触碰真实会话。
    readonly property var asks: ({
        restart: {title: "要重新启动吗？", text: "所有打开的应用会收到关闭请求，请先存储未完成的工作。", yes: "重新启动"},
        shutdown: {title: "要关机吗？", text: "所有打开的应用会收到关闭请求，请先存储未完成的工作。", yes: "关机"},
        logout: {title: "要退出登录吗？", text: "桌面会话将结束并回到登录界面。终端中正在运行的任务会停止。", yes: "退出登录"}
    })
    function power(name) {
        const ask = asks[name]
        if (!ask) { close(); perform(name); return }
        alert({title: ask.title, text: ask.text, buttons: [{text: "取消"}, {text: ask.yes, prominent: true, action: () => perform(name)}]})
    }
    function perform(name) {
        if (Bridge.test) { say("预览中保留当前会话"); return }
        if (name === "lock") { locked = true; Quickshell.execDetached([Bridge.home + "/session", "lock"]) }
        else if (name === "sleep") Quickshell.execDetached(["systemctl", "suspend"])
        else if (name === "restart") Quickshell.execDetached(["systemctl", "reboot"])
        else if (name === "shutdown") Quickshell.execDetached(["systemctl", "poweroff"])
        else if (name === "logout") Hyprland.dispatch("exit")
    }
    function alert(options) { show("alert", Object.assign({keep: true}, options)) }

    function closePanels() { if (["center", "history", "panel", "launcher"].includes(popup)) { popup = ""; rest() } }
    signal siblingMenu(int step)
    signal menuKey()

    // —— 供菜单、程序坞与搜索共用的动作 ——
    readonly property var folders: ({
        HOME: Quickshell.env("HOME"), DESKTOP: local(StandardPaths.DesktopLocation), DOCUMENTS: local(StandardPaths.DocumentsLocation),
        DOWNLOAD: local(StandardPaths.DownloadLocation), PICTURES: local(StandardPaths.PicturesLocation)
    })
    function local(kind) { return decodeURIComponent(StandardPaths.writableLocation(kind).toString().replace("file://", "")) }
    function place(name) { Apps.launching("org.gnome.Nautilus"); Apps.files(folders[name] ?? name) }
    property var queued: null
    Timer { id: soon; interval: 70; onTriggered: { const q = desk.queued; desk.queued = null; if (q) q() } }
    function later(f) { queued = f; soon.restart() }
    // 浮层收起、焦点归还后再把快捷键送到目标窗口
    function sendKeys(send, target) { later(() => Hyprland.dispatch(`sendshortcut ${send[0]}, ${send[1]}, ${target || "activewindow"}`)) }
    // 剪贴板历史：写入剪贴板后，粘贴到浮层打开前的窗口
    property bool pasting: false
    function pasteItem(id, plain) { pasting = true; Bridge.send("clip.copy", {id: id, plain: !!plain}) }
    function paste() {
        if (!pasting) return
        pasting = false
        const w = front
        if (!w) { say("已拷贝"); return }
        sendKeys([/ghostty|org\.regulus\.(Quick|Terminal)/.test(w.appId ?? "") ? "CTRL SHIFT" : "CTRL", "v"], Apps.address(w))
    }
    function activateAction(c) { Quickshell.execDetached(["gdbus", "call", "--session", "--dest", c[0], "--object-path", c[1], "--method", "org.gtk.Actions.Activate", c[2], "[]", "{}"]) }
    readonly property var kinds: ({folder: "folder", pdf: "application-pdf", image: "image-x-generic", text: "text-x-generic", table: "text-csv", document: "x-office-document", sheet: "x-office-spreadsheet", slides: "x-office-presentation", code: "text-x-script", archive: "package-x-generic", audio: "audio-x-generic", video: "video-x-generic", other: "unknown"})
    function fileIcon(kind) { return kinds[kind] ?? "text-x-generic" }
    function forceQuit(id) {
        const a = Apps.info(id) ?? {name: id, icon: id}
        alert({icon: a.icon, title: `要强制“${a.name}”退出吗？`, text: "未存储的更改将会丢失。", buttons: [{text: "取消"}, {text: "强制退出", danger: true, action: () => Apps.windowsOf(id).forEach(w => Hyprland.dispatch("killwindow " + Apps.address(w)))}]})
    }
    function zoomWindow(w) { Apps.focus(w); Hyprland.dispatch(frames ? "regulus:zoom" : "fullscreen 1") }
    function tile(w, side) {
        const m = Hyprland.focusedMonitor, a = Apps.address(w); if (!m || !a) return
        if (frames) { Hyprland.dispatch(`regulus:tile ${side} ${a}`); return }
        const W = m.width / m.scale, H = m.height / m.scale, g = 8, t = (Prefs.top === "pin" ? Theme.bar : 0) + 4, b = Prefs.dock === "pin" ? Theme.dockPlate + Theme.dockGap + 6 : g
        const h = H - t - b, half = (W - g * 3) / 2
        const r = side === "left" ? [g, t, half, h] : side === "right" ? [g * 2 + half, t, half, h] : [(W - Math.min(1080, W * .72)) / 2, t + h * .07, Math.min(1080, W * .72), h * .84]
        if (!Apps.peer(w)?.lastIpcObject?.floating) Hyprland.dispatch("setfloating " + a)
        Hyprland.dispatch(`resizewindowpixel exact ${Math.round(r[2])} ${Math.round(r[3])},${a}`)
        Hyprland.dispatch(`movewindowpixel exact ${Math.round(m.x + r[0])} ${Math.round(m.y + r[1])},${a}`)
        Hyprland.dispatch("alterzorder top," + a)
    }

    // 壁纸：自动模式随深浅切换，自选图片则保持并据上缘亮度决定菜单栏文字
    readonly property string wallpaper: Prefs.wallpaper || Qt.resolvedUrl(Prefs.dark ? "../art/night.jpg" : "../art/day.jpg").toString()
    property size wallpaperNeed: Qt.size(0, 0)      // 屏幕物理尺寸，桌面与概览共用同一份解码结果

    function trayMenu(anchor, item) { trays.open(anchor, item) }
    TrayMenus { id: trays }

    Connections {
        target: Bridge
        function onCommand(name) { desk.run(name) }
        function onGesture(g) { desk.drag(g) }
        function onReply(kind, data) { if (kind === "preview") desk.previewed = data; else if (kind === "copied") desk.paste() }
        function onMessage(text) { desk.say(text) }
    }
}
