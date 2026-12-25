import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ui
import qs.core

// 桌面背景。深浅切换交叉淡化，结束后释放旧图，静止时不重绘。
PanelWindow {
    id: win
    required property var modelData
    screen: modelData
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "regulus-background"
    color: Prefs.dark ? "#0c2c5a" : "#4a9fdc"
    Component.onCompleted: { Menus.anchorTo(win, 0, 0, modelData.name); begin() }
    property bool ready: false
    property bool dark: false           // 上次换图时的深浅
    Component.onDestruction: Menus.forget(win)
    // 按屏幕物理尺寸解码一次，大图不会整张留在显存
    readonly property var monitor: Hyprland.monitorFor(modelData)
    readonly property size need: monitor?.width > 0 ? Qt.size(monitor.width, monitor.height) : Qt.size(0, 0)
    onNeedChanged: begin()
    function begin() { if (need.width <= 0) return; if (need.width > Desk.wallpaperNeed.width) Desk.wallpaperNeed = need; if (!ready) { front.source = Desk.wallpaper; dark = Prefs.dark; ready = true } }
    Image { id: back; anchors.fill: parent; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize: Desk.wallpaperNeed; smooth: true }
    Image {
        id: front
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: win.ready; sourceSize: Desk.wallpaperNeed; smooth: true
        onStatusChanged: {
            if (status === Image.Ready && opacity < 1) fade.restart()
            if (status === Image.Error && Prefs.wallpaper) Desk.say("壁纸无法读取，请在系统设置中恢复自动")
        }
    }
    Connections {
        target: Desk
        function onWallpaperChanged() {
            if (!win.ready) return
            if (!Prefs.ready || front.source == "") { front.source = Desk.wallpaper; win.dark = Prefs.dark; return }
            // 随深浅切换时由合成器负责整屏渐变，这里直接换图
            fade.duration = Theme.still || Desk.frames && !Prefs.wallpaper && win.dark !== Prefs.dark ? 0 : 420
            win.dark = Prefs.dark
            back.source = front.source; front.opacity = 0; front.source = Desk.wallpaper
        }
    }
    NumberAnimation { id: fade; target: front; property: "opacity"; to: 1; duration: 420; easing.type: Easing.InOutQuad; onFinished: back.source = "" }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: p => Menus.show([
            {text: "新建终端窗口", symbol: "terminal", keys: "Super+Enter", action: () => Desk.run("terminal")}, {text: "打开“文件管理”", symbol: "folder", action: () => Apps.launch("org.gnome.Nautilus")}, {line: true},
            {text: "更改壁纸…", symbol: "wallpaper", action: () => Desk.settings("wallpaper")}, {text: "显示器设置…", symbol: "display", action: () => Desk.settings("displays")}, {text: Prefs.dark ? "使用浅色外观" : "使用深色外观", symbol: "contrast", action: () => Prefs.set("theme", Prefs.dark ? "light" : "dark")}, {line: true},
            {text: "截图…", symbol: "camera", keys: "Super+Shift+S", action: () => Desk.run("capture")}
        ], {x: p.position.x, y: p.position.y, mode: "point"}, "desktop", win.modelData.name, null)
    }
    TapHandler { onTapped: Desk.close() }
}
