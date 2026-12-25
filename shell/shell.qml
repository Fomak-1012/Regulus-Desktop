//@ pragma AppId org.regulus.desk
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.ui
import qs.core
import "bar"
import "capture"
import "dock"
import "files"
import "hud"
import "overview"
import "popover"
import "preview"
import "settings"

ShellRoot {
    id: root
    Binding { target: Theme; property: "dark"; value: Prefs.dark }
    Binding { target: Theme; property: "still"; value: Prefs.still }
    Binding { target: Theme; property: "opaque"; value: Prefs.opaque }
    Binding { target: Lens; property: "reduced"; value: Prefs.opaque }
    Component.onCompleted: Look.begin()

    // 快捷键经合成器全局快捷键协议直达，不为每次按键创建进程。
    component Key: GlobalShortcut { appid: "regulus"; onPressed: Desk.run(name) }
    Key { name: "launcher"; description: "聚焦搜索" }
    Key { name: "clipboard"; description: "剪贴板历史" }
    Key { name: "center"; description: "控制中心" }
    Key { name: "history"; description: "通知中心" }
    Key { name: "overview"; description: "概览" }
    Key { name: "settings"; description: "系统设置" }
    Key { name: "top"; description: "显示或隐藏菜单栏" }
    Key { name: "dock"; description: "显示或隐藏程序坞" }
    Key { name: "escape"; description: "关闭浮层" }
    Key { name: "capture"; description: "截图" }
    Key { name: "minimize"; description: "最小化窗口" }
    Key { name: "switcher"; description: "切换应用" }
    Key { name: "switcher-back"; description: "反向切换应用" }
    // 合成器在松开 Alt 时发出的是 released
    GlobalShortcut { appid: "regulus"; name: "switcher-commit"; description: "确认切换"; onReleased: Desk.run(name) }
    Key { name: "displays"; description: "显示器与投屏" }
    component Media: GlobalShortcut { property string key; appid: "regulus"; onPressed: Bridge.send("key", key) }
    Media { name: "volume-up"; key: "vol+"; description: "调高音量" }
    Media { name: "volume-down"; key: "vol-"; description: "调低音量" }
    Media { name: "mute"; key: "mute"; description: "静音" }
    Media { name: "mic"; key: "mic"; description: "麦克风静音" }
    Media { name: "bright-up"; key: "bright+"; description: "调高亮度" }
    Media { name: "bright-down"; key: "bright-"; description: "调低亮度" }
    Media { name: "play"; key: "play"; description: "播放或暂停" }
    Media { name: "next"; key: "next"; description: "下一首" }
    Media { name: "previous"; key: "previous"; description: "上一首" }
    GlobalShortcut { appid: "regulus"; name: "menubar"; description: "聚焦菜单栏"; onPressed: Desk.menuKey() }

    IpcHandler {
        target: "regulus"
        function state(): string {
            if (!Bridge.lab) return "仅用于隔离回归"
            const h = Bridge.hardware
            return JSON.stringify({top: Desk.top, dock: Desk.dock, overview: Desk.overview, center: Desk.popup === "center" ? 1 : 0, modal: Desk.popup, menu: Menus.active, owner: Menus.owner,
                workspace: Desk.space, history: Notes.list.length, banners: Notes.banners.length, full: Desk.full, profile: h.profile, battery: h.battery, net: h.connected, muted: h.muted, volume: h.volume,
                still: Prefs.still, opaque: Prefs.opaque, theme: Prefs.theme, dark: Prefs.dark, app: Desk.app?.name ?? "", glass: Lens.active, settings: Desk.settingsOpen, page: Desk.settingsPage,
                minimized: Apps.windows.filter(w => Apps.minimized(w)).length, windows: Apps.windows.length})
        }
        function run(name: string): void { if (Bridge.lab) Desk.run(name) }
        function probe(code: string): string { return Bridge.lab && Quickshell.env("REGULUS_EVAL") === "1" ? String(Function("Desk", "Menus", "Apps", "Prefs", "Bridge", "Notes", "Lens", "Theme", "Shots", "return " + code)(Desk, Menus, Apps, Prefs, Bridge, Notes, Lens, Theme, Shots)) : "" }
    }

    // 普通窗口按需创建，关闭即释放
    LazyLoader { active: Desk.settingsOpen; Settings { } }
    LazyLoader { active: !!Desk.previewed; Preview { } }
    LazyLoader { active: !!Shots.editing; Editor { } }
    Variants { model: Asks.list; Chooser { } }

    Variants {
        model: Quickshell.screens
        Scope {
            id: display
            required property var modelData
            Wallpaper { modelData: display.modelData }
            MenuBar { modelData: display.modelData }
            Dock { modelData: display.modelData }
            Overview { modelData: display.modelData }
            Popover { modelData: display.modelData }
            Hud { modelData: display.modelData }
            Shot { modelData: display.modelData }
            Capture { modelData: display.modelData }
        }
    }
}
