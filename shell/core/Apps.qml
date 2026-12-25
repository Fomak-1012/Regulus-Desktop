pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ui

// 应用目录：中文名、图标、窗口归属与启动。窗口类名、桌面文件与项目入口在此统一。
Singleton {
    id: root
    // 发行版剥离了桌面文件的中文翻译，常用应用在这里给出名称。
    readonly property var known: ({
        "org.gnome.Nautilus": {name: "文件管理"}, "com.mitchellh.ghostty": {name: "终端", full: "Ghostty"}, "google-chrome": {name: "Chrome", full: "Google Chrome"},
        "antigravity-app": {name: "Antigravity"}, "com.microsoft.VSCode": {name: "Code", full: "Visual Studio Code"}, "md.obsidian.Obsidian": {name: "Obsidian"},
        "zotero": {name: "Zotero"}, "firefox_firefox": {name: "Firefox"}, "org.gnome.TextEditor": {name: "文本编辑"}, "org.gnome.Papers": {name: "文稿阅读"},
        "org.gnome.Loupe": {name: "图片查看"}, "org.gnome.Calculator": {name: "计算器"}, "org.gnome.clocks": {name: "时钟"}, "org.gnome.Characters": {name: "字符"},
        "org.gnome.DiskUtility": {name: "磁盘"}, "org.gnome.baobab": {name: "磁盘用量"}, "org.gnome.font-viewer": {name: "字体"}, "org.gnome.Logs": {name: "日志"},
        "org.gnome.Settings": {name: "GNOME 设置"}, "org.gnome.Software": {name: "软件"}, "org.gnome.seahorse.Application": {name: "密码与密钥"}, "org.gnome.tweaks": {name: "优化"},
        "org.gnome.Yelp": {name: "帮助"}, "net.nokyan.Resources": {name: "资源监视"}, "org.gnome.Ptyxis": {name: "Ptyxis 终端"}, "org.flameshot.Flameshot": {name: "Flameshot"},
        "mpv": {name: "mpv 播放器"}, "snap-store_snap-store": {name: "应用中心"}, "timeshift-gtk": {name: "Timeshift 备份"}, "update-manager": {name: "软件更新"},
        "Clash Verge": {name: "Clash Verge"}, "nm-connection-editor": {name: "网络连接"}, "gnome-language-selector": {name: "语言支持"}, "org.gnome.Tecla": {name: "键盘布局"},
        "btop": {name: "btop"}, "vim": {name: "Vim"}, "org.gnome.Sysprof": {name: "性能分析"}, "com.mattjakeman.ExtensionManager": {name: "扩展管理"},
        "org.fcitx.fcitx5-config-qt": {name: "输入法设置"}, "fcitx5-configtool": {name: "输入法配置"}, "org.fcitx.Fcitx5": {name: "Fcitx 5"}, "firmware-updater_firmware-updater": {name: "固件更新"},
        "orca": {name: "屏幕阅读器"}, "info": {name: "Info 手册"}, "python3.14": {name: "Python 3.14"}, "rygel": {name: "媒体共享"}, "desktop-security-center_desktop-security-center": {name: "安全中心"}
    })
    // 项目自带的入口，与普通应用同等对待。
    readonly property var own: ({
        "regulus:apps": {name: "应用", icon: "org.regulus.apps", run: () => Desk.show("launcher", {mode: "apps"})},
        "regulus:settings": {name: "系统设置", icon: "org.regulus.settings", classes: ["org.regulus.desk:settings"], run: () => Desk.settings("")},
        "regulus:writer": {name: "文稿", icon: "libreoffice-writer", classes: ["libreoffice-writer"], run: () => root.workflow("writer")},
        "regulus:sheet": {name: "表格", icon: "libreoffice-calc", classes: ["libreoffice-calc"], run: () => root.workflow("sheet")},
        "regulus:slides": {name: "演示文稿", icon: "libreoffice-impress", classes: ["libreoffice-impress"], run: () => root.workflow("slides")},
        "regulus:draw": {name: "绘图", icon: "libreoffice-draw", classes: ["libreoffice-draw"], run: () => root.workflow("draw")},
        "regulus:quick": {name: "快捷终端", icon: "com.mitchellh.ghostty", classes: ["org.regulus.Quick"], run: () => root.workflow("quick")},
        "regulus:preview": {name: "快速预览", icon: "org.regulus.preview", classes: ["org.regulus.desk:preview"]},
        "regulus:capture": {name: "截图", icon: "org.regulus.capture", classes: ["org.regulus.desk:capture"], run: () => Desk.run("capture")}
    })
    readonly property var defaults: ["org.gnome.Nautilus", "regulus:apps", "google-chrome", "antigravity-app", "com.mitchellh.ghostty", "regulus:writer", "regulus:settings"].filter(id => stamp >= 0 && info(id))
    // 不在应用列表中显示的辅助项
    readonly property var hidden: /-handler$|-panel$|Panel|url-?handler|geo-handler|installer|previewer|agent|Zenity|gcr-|prompting-client|user-dirs|IBus|ibus-|im-config|fcitx5-(migrator|qt|wayland)|disk-image|sendto|local-file|autorun|xdg-desktop-portal|Xwayland|GSConnect|snapd-desktop|hplj|OAuth2|goa-daemon|kbd-layout|apport|gnome-(initial|about)/i

    property int stamp: 0
    Connections { target: DesktopEntries; function onApplicationsChanged() { root.cache = {}; root.stamp++ } }
    readonly property var all: {
        stamp
        const list = []
        for (const id in own) if (own[id].run && id !== "regulus:apps" && id !== "regulus:quick") list.push(info(id))
        for (const e of DesktopEntries.applications.values) if (!e.noDisplay && !hidden.test(e.id)) list.push(info(e.id))
        const seen = new Set()
        return list.filter(a => a && !seen.has(a.id) && seen.add(a.id)).sort((a, b) => a.name.localeCompare(b.name, "zh"))
    }
    property var cache: ({})
    function info(id) {
        if (!id) return null
        if (own[id]) return {id: id, name: own[id].name, full: own[id].name, icon: own[id].icon, entry: null}
        const e = DesktopEntries.byId(id) ?? (cache[id] === undefined ? cache[id] = DesktopEntries.heuristicLookup(id) : cache[id])
        if (!e) return null
        const k = known[e.id] ?? {}
        return {id: e.id, name: k.name ?? e.name, full: k.full ?? k.name ?? e.name, icon: k.icon ?? (e.icon || e.id), entry: e}
    }
    // 由窗口得到应用标识
    function idOf(w) {
        if (!w) return ""
        let c = w.appId ?? ""
        if (c === "org.regulus.desk" && Asks.owner(w.title)) return Asks.owner(w.title)
        if (c === "org.regulus.desk") c += ":" + ({"系统设置": "settings", "截图标注": "capture"}[w.title] ?? "preview")
        for (const id in own) if (own[id].classes?.includes(c)) return id
        if (c === "org.regulus.Terminal") return "com.mitchellh.ghostty"
        const known = {"code": "com.microsoft.VSCode", "Code": "com.microsoft.VSCode", "obsidian": "md.obsidian.Obsidian", "firefox": "firefox_firefox", "Zotero": "zotero", "clash-verge": "Clash Verge"}[c]
        if (known && DesktopEntries.byId(known)) return known
        return info(c)?.id ?? c
    }
    function of(w) { const id = idOf(w); return info(id) ?? {id: id, name: w?.title || id || "应用", full: w?.title || id, icon: id, entry: null} }
    readonly property var windows: ToplevelManager.toplevels.values
    function windowsOf(id) { return windows.filter(w => idOf(w) === id) }
    readonly property var running: { const s = []; for (const w of windows) { const id = idOf(w); if (id && !s.includes(id)) s.push(id) } return s }

    // Hyprland 侧句柄：地址、工作区、几何
    function peer(w) { return Hyprland.toplevels.values.find(t => t.wayland === w) ?? null }
    function address(w) { const n = peer(w); return n?.address ? "address:0x" + n.address.replace(/^0x/, "") : "" }
    function minimized(w) { return peer(w)?.workspace?.name === "special:minimized" }
    property var homes: ({})
    function minimize(w) {
        const a = address(w); if (!a) return
        if (Desk.frames) { Hyprland.dispatch("regulus:minimize " + a); return }
        homes[a] = peer(w)?.workspace?.id ?? Desk.space
        Hyprland.dispatch("movetoworkspacesilent special:minimized," + a)
    }
    function restore(w) {
        const a = address(w); if (!a) return
        if (Desk.frames) { Hyprland.dispatch("regulus:restore " + a); return }
        Hyprland.dispatch("movetoworkspace " + (homes[a] > 0 ? homes[a] : Desk.space) + "," + a)
        delete homes[a]
    }
    function focus(w) {
        if (!w) return
        if (minimized(w)) { restore(w); return }
        const a = address(w)
        if (a) { Hyprland.dispatch("focuswindow " + a); Hyprland.dispatch("alterzorder top," + a) } else w.activate()
    }
    property var recentFocus: []
    function touch(w) { if (w) recentFocus = [w, ...recentFocus.filter(x => x && x !== w && windows.includes(x))] }
    function ordered(list) { const r = recentFocus; return list.slice().sort((a, b) => { const i = r.indexOf(a), j = r.indexOf(b); return (i < 0 ? 999 : i) - (j < 0 ? 999 : j) }) }

    // 程序坞点按：有窗口则聚焦最近使用的一个，全部最小化则还原，否则启动。
    function activate(id) {
        const list = ordered(windowsOf(id))
        const live = list.filter(w => !minimized(w))
        if (live.length) { focus(live[0]); return true }
        if (list.length) { restore(list[0]); return true }
        return launch(id)
    }
    signal launching(string id)
    function launch(id, action) {
        const o = own[id]
        if (o) { if (o.run) { if (id !== "regulus:apps") launching(id); o.run() } return true }
        const a = info(id)
        if (!a?.entry) { Desk.say("应用未安装"); return false }
        if (Bridge.test && Quickshell.env("REGULUS_LAUNCH") !== "1") { Desk.say("隔离预览不启动外部应用"); return false }
        launching(id)
        const run = action ?? a.entry
        if (a.entry.runInTerminal || !run.command.length) { run.execute(); return true }
        Quickshell.execDetached({command: run.command, workingDirectory: a.entry.workingDirectory || Quickshell.env("HOME"), environment: hints()})
        return true
    }
    // 只传给新启动的应用。已运行或不采纳这些提示的应用保持原样。
    function hints() { return Prefs.clients ? {QT_QUICK_CONTROLS_MATERIAL_THEME: Prefs.dark ? "Dark" : "Light", ELECTRON_OZONE_PLATFORM_HINT: "auto"} : {} }
    function workflow(...args) { Quickshell.execDetached([Bridge.home + "/workflow/run", ...args]) }
    function files(path) { if (Bridge.test && !Bridge.lab) return; Quickshell.execDetached(["nautilus", "--new-window", path]) }
}
