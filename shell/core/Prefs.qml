pragma Singleton
import QtQuick
import Quickshell

// 用户偏好的只读视图。写入统一经由桥接，由它校验并落盘。
Singleton {
    id: root
    readonly property var data: Bridge.settings ?? ({})
    readonly property bool ready: Bridge.settings !== null
    readonly property string theme: data.theme ?? "auto"
    readonly property bool dark: theme === "dark" || theme === "auto" && (clock.hours >= 19 || clock.hours < 7)
    readonly property string top: data.top ?? "pin"
    readonly property string dock: data.dock ?? "pin"
    readonly property bool opaque: !!data.opaque
    readonly property bool still: !!data.still
    readonly property bool quiet: !!data.quiet
    readonly property bool percent: data.percent !== false
    readonly property bool seconds: !!data.seconds
    readonly property bool zoom: data.zoom !== false
    readonly property bool minIcon: data.minIcon !== false
    readonly property string dockSize: data.dockSize ?? "medium"
    readonly property bool status: data.status !== false
    readonly property bool clipboard: !!data.clipboard
    readonly property bool clients: data.clients !== false
    readonly property string arrange: data.arrange ?? "free"
    readonly property string terminal: data.terminal ?? "original"
    readonly property string shotTo: data.shotTo ?? "file"
    readonly property int shotDelay: data.shotDelay ?? 0
    readonly property bool shotThumb: data.shotThumb !== false
    readonly property bool shotCursor: !!data.shotCursor
    readonly property string wallpaper: data.wallpaper ?? ""
    readonly property var pins: data.pins?.length ? data.pins : Apps.defaults
    function set(key, value) { Bridge.send(key, value) }
    SystemClock { id: clock; precision: SystemClock.Minutes }
}
