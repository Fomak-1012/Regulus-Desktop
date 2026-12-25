import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.ui
import qs.core

// 全屏浮层。只在有内容时映射，关闭后立即释放输入与键盘焦点。
PanelWindow {
    id: win
    required property var modelData
    screen: modelData
    anchors { top: true; bottom: true; left: true; right: true }
    margins.top: -4
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "regulus-glass-popover"
    WlrLayershell.keyboardFocus: hold.focus
    Hold { id: hold; on: win.live }
    color: "transparent"
    surfaceFormat.opaque: false
    readonly property var views: ["center", "history", "launcher", "panel", "alert", "switcher"]
    readonly property string popup: views.includes(Desk.popup) && (Desk.popup !== "switcher" || Desk.racked) && (Desk.detail.screen || Desk.screen || modelData.name) === modelData.name ? Desk.popup : ""
    readonly property bool menus: Menus.active && (Menus.screen || Desk.screen || modelData.name) === modelData.name
    readonly property bool live: popup !== "" || menus
    readonly property var carry: Desk.carry?.screen === modelData.name ? Desk.carry : null
    property var last: ({x: 0, y: 0, size: 48})
    onCarryChanged: if (carry) last = carry
    visible: live || !!carry || !host.settled || center.active || history.active || launcher.active || panel.active || alert.active || switcher.active
    // 菜单与面板打开时，菜单栏仍可直接操作
    readonly property bool belowBar: menus || ["center", "history", "panel"].includes(popup)
    mask: Region { item: win.live ? field : none }
    Item { id: none; width: 0; height: 0 }
    Item { id: field; y: 4 + (win.belowBar && Desk.top > .5 ? Theme.bar : 0); width: parent.width; height: parent.height - y }
    Component.onCompleted: Menus.anchorTo(win, 0, -4, modelData.name)
    Component.onDestruction: Menus.forget(win)
    Strip {}

    FocusScope {
        id: stage
        y: 4; width: parent.width; height: parent.height - 4
        focus: true
        Keys.onEscapePressed: Desk.close()
        MouseArea { anchors.fill: parent; enabled: win.popup !== "" && win.popup !== "alert"; acceptedButtons: Qt.AllButtons; onPressed: Desk.close() }
        Reveal { id: center; anchors.fill: parent; on: win.popup === "center"; source: "ControlCenter.qml"; onPhaseChanged: if (item) item.phase = phase; onLoaded: { item.phase = phase; item.forceActiveFocus() } }
        Reveal { id: history; anchors.fill: parent; on: win.popup === "history"; source: "NotificationCenter.qml"; onPhaseChanged: if (item) item.phase = phase; onLoaded: { item.phase = phase; item.forceActiveFocus() } }
        Reveal { id: panel; anchors.fill: parent; on: win.popup === "panel"; source: "PanelHost.qml"; onPhaseChanged: if (item) item.phase = phase; onLoaded: { item.phase = phase; item.forceActiveFocus() } }
        Reveal { id: launcher; anchors.fill: parent; on: win.popup === "launcher"; source: "Search.qml"; onPhaseChanged: if (item) item.phase = phase; onLoaded: { item.phase = phase; item.forceActiveFocus() } }
        Reveal { id: switcher; anchors.fill: parent; on: win.popup === "switcher"; duration: 90; source: "Switcher.qml"; onPhaseChanged: if (item) item.phase = phase; onLoaded: { item.phase = phase; item.forceActiveFocus() } }
        Reveal { id: alert; anchors.fill: parent; on: win.popup === "alert"; source: "Alert.qml"; onPhaseChanged: if (item) item.phase = phase; onLoaded: { item.phase = phase; item.forceActiveFocus() } }
        // 拖离程序坞的图标与提示
        AppIcon { visible: !!win.carry?.lifted; icon: win.carry?.icon ?? ""; size: win.carry?.size ?? 48; x: (win.carry?.x ?? 0) - width / 2; y: (win.carry?.y ?? 0) - height / 2; opacity: .7 }
        Tip { target: win.carry?.off ? stage : null; delay: 0; text: "移除"; x: win.last.x - width / 2; y: win.last.y - win.last.size / 2 - height - 8 }
        MenuHost { id: host; screenName: win.modelData.name; over: win.popup !== ""; onSibling: d => { if (Menus.owner.startsWith("bar:")) Desk.siblingMenu(d) } }
    }
    onMenusChanged: if (!menus && live) stage.children.forEach(c => { if (c.item && c.on) c.item.forceActiveFocus() })
}
