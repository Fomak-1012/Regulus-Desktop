pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.ui

// 让应用、窗口框架与合成器跟随外观偏好。合成器重读配置后重新下发，失败时外壳照常工作。
Singleton {
    id: root
    property bool begun: false
    function begin() { begun = true; if (Prefs.ready) all.restart() }
    readonly property string stamp: [Prefs.dark, Prefs.opaque, Prefs.still, Prefs.clients, Prefs.arrange, Desk.wallpaper].join()
    onStampChanged: if (begun) all.restart()
    // 深浅切换：合成器先留住旧画面，外壳与应用在它下面换好后整屏渐变
    readonly property bool dark: Prefs.dark
    onDarkChanged: if (begun && Prefs.ready && Desk.frames && !Prefs.still && !Desk.locked) Hyprland.dispatch("regulus:veil 110")
    Connections { target: Prefs; function onReadyChanged() { if (root.begun) all.restart() } }
    // 插件读取配置时也会触发重读，合并短时间内的多次通知
    Connections {
        target: Hyprland
        function onRawEvent(e) {
            if (e.name === "configreloaded" && root.begun) all.restart()
            // 窗口插件在收起和还原时各发一次。无需转发窗口地址或逐帧通知。
            if (e.name === "minimized" && root.begun && Desk.frames && !Prefs.still && !Desk.locked)
                Bridge.send("window-motion")
        }
    }
    Timer { id: all; interval: 60; onTriggered: root.apply() }

    readonly property var compositor: [
        ["animations:enabled", Prefs.still ? 0 : 1],
        ["decoration:blur:enabled", Prefs.opaque ? 0 : 1],
        ["layerrule[regulus-fallback]:enable", !Lens.active && !Prefs.opaque ? 1 : 0],
        ["windowrule[regulus-free]:enable", Prefs.arrange === "free" ? 1 : 0]
    ]
    function apply() {
        if (Bridge.test && !Bridge.lab) return
        Quickshell.execDetached(["hyprctl", "--batch", compositor.map(c => `keyword ${c[0]} ${c[1]}`).join("; ")])
        // 上一次尚未结束时等它完成，再按最新取值执行一次
        if (dress.running) { again = true; return }
        dress.command = [Bridge.home + "/look/apply", Prefs.dark ? "dark" : "light", ...(Prefs.opaque ? ["--reduced"] : []), ...(Prefs.still ? ["--still"] : []), ...(Prefs.clients ? [] : ["--plain"]), "--paper", decodeURIComponent(Desk.wallpaper.replace(/^file:\/\//, ""))]
        dress.running = true
    }
    property bool again: false
    Process { id: dress; onExited: if (root.again) { root.again = false; all.restart() } }
}
