import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.ui
import qs.core

// 截图后的浮动缩略图。停留五秒后存储，点按打开标注，向右拖走立即存储。
PanelWindow {
    id: win
    required property var modelData
    screen: modelData
    readonly property bool here: (Desk.screen || modelData.name) === modelData.name || Quickshell.screens.length === 1
    property var shot: null
    readonly property bool on: here && !!Shots.fresh && !Desk.locked
    onOnChanged: if (on) { shot = Shots.fresh; card.pull = 0; life.restart() }
    Connections { target: Shots; function onFreshChanged() { if (Shots.fresh && win.here) { win.shot = Shots.fresh; card.pull = 0; life.restart() } } }
    visible: !Desk.locked && (on || card.shown > 0)
    anchors { bottom: true; right: true }
    implicitWidth: 280; implicitHeight: 220
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "regulus-shot"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    color: "transparent"
    surfaceFormat.opaque: false
    mask: Region { item: card }
    Component.onCompleted: Menus.anchorTo(win, modelData.width - 280, modelData.height - 220, modelData.name)
    Component.onDestruction: Menus.forget(win)
    function finish() { const s = Shots.fresh; if (!s) return; Shots.fresh = null; Shots.save(s) }
    Timer { id: life; interval: 5000; running: false; onTriggered: { if (over.hovered || Menus.owner === "shot" || drag.active || Shots.stuck) restart(); else win.finish() } }
    Item {
        id: card
        property real shown: win.on ? 1 : 0
        property real pull: 0
        Behavior on shown { NumberAnimation { duration: Theme.still ? 0 : Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
        readonly property real k: win.shot ? Math.min(208 / win.shot.width, 150 / win.shot.height) : 1
        width: Math.max(56, Math.round((win.shot?.width ?? 1) * k)); height: Math.max(40, Math.round((win.shot?.height ?? 1) * k))
        x: parent.width - 18 - width + (1 - shown) * (width + 40) + pull; y: parent.height - 18 - height
        opacity: Math.max(0, 1 - pull / 200)
        Plate { anchors { fill: parent; margins: -4 } radius: 15; color: Theme.dark ? "#4a4b50" : "#fdfdfe"; border: Theme.dark ? "#40ffffff" : "#1f000000"; borderWidth: .7; shadow: .3; shadowSize: 20; shadowY: 6 }
        Rounded { anchors.fill: parent; radius: 11; line: 0; Image { anchors.fill: parent; source: win.shot ? "file://" + win.shot.path : ""; sourceSize.width: 640; asynchronous: true; smooth: true; mipmap: true; fillMode: Image.PreserveAspectCrop } }
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
        DragHandler { id: drag; target: null; yAxis.enabled: false; onActiveTranslationChanged: if (active) card.pull = Math.max(0, activeTranslation.x); onActiveChanged: if (!active) { if (card.pull > 70) win.finish(); else card.pull = 0 } }
        TapHandler { onTapped: Shots.edit(win.shot) }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: p => { const s = win.shot, at = Menus.locate(card, p.position.x, p.position.y); Menus.show([{text: "标注…", symbol: "pencil", action: () => Shots.edit(s)}, {text: "拷贝", symbol: "copy", action: () => { Shots.fresh = null; Shots.save(s, "clipboard") }}, {text: "存储到截图文件夹", symbol: "download", action: () => { Shots.fresh = null; Shots.save(s, "file") }}, {line: true}, {text: "删除", symbol: "trash", danger: true, action: () => Shots.discard(s)}], {x: at.x, y: at.y, mode: "point"}, "shot", at.screen, card) }
        }
        Accessible.role: Accessible.Button; Accessible.name: "刚才的截图，点按进行标注"
    }
}
