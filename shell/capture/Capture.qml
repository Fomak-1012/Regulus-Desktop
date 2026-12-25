import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ui
import qs.core

// 选取截图范围。选取层与工具条分属两个图层，工具条的玻璃因此不会被压暗。
Scope {
    id: root
    required property var modelData
    readonly property var monitor: Hyprland.monitorFor(modelData)
    readonly property bool here: (Desk.screen || modelData.name) === modelData.name || Quickshell.screens.length === 1
    readonly property bool on: Desk.popup === "capture" && here
    readonly property string mode: Shots.mode
    // 键盘焦点随指针在两层之间移动，两层共用这一组按键
    Hold { id: hold; on: root.on && !Menus.active }
    function key(e) {
        const far = e.modifiers & Qt.ShiftModifier ? 10 : 1, size = !!(e.modifiers & Qt.AltModifier)
        e.accepted = true
        if (e.key === Qt.Key_Escape) Desk.close()
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) shoot()
        else if (e.key === Qt.Key_Space) Shots.mode = mode === "window" ? "region" : "window"
        else if (e.key === Qt.Key_1) Shots.mode = "screen"
        else if (e.key === Qt.Key_2) Shots.mode = "window"
        else if (e.key === Qt.Key_3) Shots.mode = "region"
        else if (mode === "window" && (e.key === Qt.Key_Tab || e.key === Qt.Key_Right)) { const l = veil.list; if (l.length) veil.aim = l[(l.findIndex(w => w.address === veil.aim?.address) + 1) % l.length] }
        else if (mode === "region" && e.key === Qt.Key_Left) veil.nudge(-far, 0, size)
        else if (mode === "region" && e.key === Qt.Key_Right) veil.nudge(far, 0, size)
        else if (mode === "region" && e.key === Qt.Key_Up) veil.nudge(0, -far, size)
        else if (mode === "region" && e.key === Qt.Key_Down) veil.nudge(0, far, size)
        else e.accepted = false
    }
    function shoot() {
        const m = monitor, ox = m?.x ?? 0, oy = m?.y ?? 0
        if (mode === "screen") Shots.take({mode: "screen", output: modelData.name})
        else if (mode === "window") { const w = veil.aim; if (w) Shots.take({mode: "window", rect: w.rect, address: w.address}) }
        else { const s = veil.sel; if (s.width > 4) { Shots.area = s; Shots.take({mode: "region", rect: [Math.round(ox + s.x), Math.round(oy + s.y), Math.round(s.width), Math.round(s.height)]}) } }
    }

    PanelWindow {
        id: veil
        screen: root.modelData
        visible: root.on
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "regulus-capture"
        WlrLayershell.keyboardFocus: hold.focus
        color: "transparent"
        surfaceFormat.opaque: false
        property rect sel: Qt.rect(0, 0, 0, 0)
        property var aim: null
        readonly property var list: Shots.windows.map(w => ({address: w.address, title: w.title, rect: w.rect, round: w.full ? 0 : Theme.windowRadius, x: w.rect[0] - (root.monitor?.x ?? 0), y: w.rect[1] - (root.monitor?.y ?? 0), w: w.rect[2], h: w.rect[3]}))
        onVisibleChanged: if (visible) {
            aim = null
            const a = Shots.area, w = width || 1440, h = height || 900
            sel = a.width > 4 && a.x + a.width <= w && a.y + a.height <= h ? a : Qt.rect(Math.round(w / 2 - 320), Math.round(h * .42 - 200), 640, 400)
            stage.forceActiveFocus()
        }
        function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
        function nudge(dx, dy, size) { sel = size ? Qt.rect(sel.x, sel.y, clamp(sel.width + dx, 8, width - sel.x), clamp(sel.height + dy, 8, height - sel.y)) : Qt.rect(clamp(sel.x + dx, 0, width - sel.width), clamp(sel.y + dy, 0, height - sel.height), sel.width, sel.height) }

        FocusScope {
            id: stage
            anchors.fill: parent
            focus: true
            Keys.onPressed: e => root.key(e)
            // 选区之外压暗
            Repeater {
                model: root.mode === "region" ? 4 : 0
                Rectangle {
                    required property int index
                    readonly property rect s: veil.sel
                    color: "#6b000000"
                    x: index === 1 ? s.x + s.width : 0; y: index === 0 ? 0 : index === 3 ? s.y + s.height : s.y
                    width: index === 0 || index === 3 ? parent.width : index === 1 ? parent.width - x : s.x
                    height: index === 0 ? s.y : index === 3 ? parent.height - y : s.height
                }
            }
            Item {
                visible: root.mode === "region"
                x: veil.sel.x; y: veil.sel.y; width: veil.sel.width; height: veil.sel.height
                Rectangle { anchors { fill: parent; margins: -1 } color: "transparent"; border { width: 1; color: "#d9ffffff" } }
                Rectangle { anchors { fill: parent; margins: -2 } color: "transparent"; border { width: 1; color: "#40000000" } }
                Repeater {
                    model: 8
                    Plate {
                        required property int index
                        readonly property int i: index < 4 ? index : index + 1
                        x: parent.width * (i % 3) / 2 - 5; y: parent.height * Math.floor(i / 3) / 2 - 5
                        width: 10; height: 10; radius: 5; smoothing: 0; color: "#f7ffffff"; border: "#4d000000"; borderWidth: .8; shadow: .3; shadowSize: 3; shadowY: .5
                    }
                }
                Label {
                    readonly property real k: root.monitor?.scale ?? 1.5
                    anchors.horizontalCenter: parent.horizontalCenter; y: parent.y > 34 ? -29 : 8; height: 20; leftPadding: 8; rightPadding: 8
                    text: `${Math.round(parent.width * k)} × ${Math.round(parent.height * k)}`; size: 11.5; digits: true; color: "white"
                    Plate { z: -1; anchors.fill: parent; radius: 10; smoothing: 0; color: "#b3202226" }
                }
            }
            Plate {
                visible: root.mode === "window" && !!veil.aim
                x: veil.aim?.x ?? 0; y: veil.aim?.y ?? 0; width: veil.aim?.w ?? 0; height: veil.aim?.h ?? 0
                radius: veil.aim?.round ?? Theme.windowRadius; color: Theme.veil(Theme.accent, .32); border: Theme.veil(Theme.accent, .9); borderWidth: 2
            }
            Rectangle { visible: root.mode === "screen"; anchors.fill: parent; color: "#1f0a7aff"; border { width: 3; color: "#e60a7aff" } }
            MouseArea {
                id: hand
                anchors.fill: parent
                hoverEnabled: true
                property string grip: "new"
                property point start
                property rect old
                function find(x, y) {
                    const s = veil.sel, m = 10
                    if (x < s.x - m || x > s.x + s.width + m || y < s.y - m || y > s.y + s.height + m) return "new"
                    const l = Math.abs(x - s.x) < m, r = Math.abs(x - s.x - s.width) < m, t = Math.abs(y - s.y) < m, b = Math.abs(y - s.y - s.height) < m
                    return (t ? "n" : b ? "s" : "") + (l ? "w" : r ? "e" : "") || "move"
                }
                cursorShape: root.mode !== "region" ? Qt.PointingHandCursor : ({new: Qt.CrossCursor, move: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor, n: Qt.SizeVerCursor, s: Qt.SizeVerCursor, w: Qt.SizeHorCursor, e: Qt.SizeHorCursor, nw: Qt.SizeFDiagCursor, se: Qt.SizeFDiagCursor, ne: Qt.SizeBDiagCursor, sw: Qt.SizeBDiagCursor})[grip]
                onPressed: e => { start = Qt.point(e.x, e.y); old = veil.sel; if (root.mode === "region") grip = find(e.x, e.y) }
                onPositionChanged: e => {
                    if (root.mode === "window") { veil.aim = veil.list.find(w => e.x >= w.x && e.x < w.x + w.w && e.y >= w.y && e.y < w.y + w.h) ?? null; return }
                    if (root.mode !== "region") return
                    if (!pressed) { grip = find(e.x, e.y); return }
                    const W = veil.width, H = veil.height, x = veil.clamp(e.x, 0, W), y = veil.clamp(e.y, 0, H), dx = x - start.x, dy = y - start.y
                    if (grip === "move") { veil.sel = Qt.rect(Math.round(veil.clamp(old.x + dx, 0, W - old.width)), Math.round(veil.clamp(old.y + dy, 0, H - old.height)), old.width, old.height); return }
                    let l = old.x, t = old.y, r = l + old.width, b = t + old.height
                    if (grip === "new") { if (Math.hypot(dx, dy) < 4) return; l = start.x; t = start.y; r = x; b = y }
                    else { if (grip.includes("w")) l = x; if (grip.includes("e")) r = x; if (grip.includes("n")) t = y; if (grip.includes("s")) b = y }
                    veil.sel = Qt.rect(Math.round(Math.min(l, r)), Math.round(Math.min(t, b)), Math.max(1, Math.round(Math.abs(r - l))), Math.max(1, Math.round(Math.abs(b - t))))
                }
                onReleased: e => grip = find(e.x, e.y)
                onClicked: if (root.mode !== "region") root.shoot()
                onDoubleClicked: e => { if (root.mode === "region" && find(e.x, e.y) === "move") root.shoot() }
            }
        }
    }

    PanelWindow {
        id: bar
        screen: root.modelData
        readonly property bool waiting: Shots.left > 0 && root.here
        visible: root.on && veil.backingWindowVisible || waiting
        anchors.top: true
        margins.top: -4
        implicitWidth: 460
        implicitHeight: root.modelData.height + 4
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "regulus-glass-capture"
        WlrLayershell.keyboardFocus: hold.focus
        color: "transparent"
        surfaceFormat.opaque: false
        mask: Region { item: card }
        Component.onCompleted: Menus.anchorTo(bar, (root.modelData.width - 460) / 2, -4, root.modelData.name)
        Component.onDestruction: Menus.forget(bar)
        Strip {}
        FocusScope {
        anchors.fill: parent
        focus: true
        Keys.onPressed: e => root.key(e)
        Glass {
            id: card
            preset: Theme.panel
            width: bar.waiting ? 172 : tools.width + 24; height: 56; radius: 28; smoothing: 0
            x: Math.round((parent.width - width) / 2); y: parent.height - Theme.dockPlate - Theme.dockGap - 34 - height
            component Key: Item {
                id: key
                property string glyph
                property string name
                property bool on: false
                signal clicked
                width: 44; height: 40
                Plate { anchors.fill: parent; radius: 12; color: key.on ? Theme.fill3 : press.pressed ? Theme.fill3 : Theme.fill; visible: key.on || near.hovered }
                Symbol { name: key.glyph; size: 23; weight: .92; color: key.on ? Theme.accent : Theme.glyph; anchors.centerIn: parent }
                HoverHandler { id: near }
                TapHandler { id: press; onTapped: key.clicked() }
                Accessible.role: Accessible.RadioButton; Accessible.name: name; Accessible.checked: on
            }
            Row {
                id: tools
                visible: !bar.waiting
                x: 12; height: parent.height; spacing: 4
                Item {
                    width: 34; height: 56
                    Plate { anchors.centerIn: parent; width: 22; height: 22; radius: 11; smoothing: 0; color: off.pressed ? Theme.fill3 : Theme.fill2 }
                    Symbol { name: "close"; size: 11; weight: 1.5; anchors.centerIn: parent }
                    TapHandler { id: off; onTapped: Desk.close() }
                    Accessible.role: Accessible.Button; Accessible.name: "取消截图"
                }
                Rectangle { width: 1; height: 24; color: Theme.hair; anchors.verticalCenter: parent.verticalCenter }
                Repeater {
                    model: [{glyph: "display", name: "整个屏幕", mode: "screen"}, {glyph: "window", name: "一个窗口", mode: "window"}, {glyph: "region", name: "所选部分", mode: "region"}]
                    Key { required property var modelData; glyph: modelData.glyph; name: modelData.name; on: root.mode === modelData.mode; onClicked: Shots.mode = modelData.mode; anchors.verticalCenter: parent.verticalCenter }
                }
                Rectangle { width: 1; height: 24; color: Theme.hair; anchors.verticalCenter: parent.verticalCenter }
                Item {
                    id: more
                    width: 76; height: 56
                    Plate { anchors.centerIn: parent; width: 70; height: 34; radius: 10; color: Theme.fill; visible: moreNear.hovered || Menus.owner === "capture" }
                    Label { x: 14; height: 56; text: "选项"; size: 13.5 }
                    Symbol { name: "down"; size: 10; weight: 1.5; x: 50; anchors.verticalCenter: parent.verticalCenter }
                    HoverHandler { id: moreNear }
                    TapHandler {
                        onTapped: Menus.open(more, [
                            {header: "存储到"}, {text: "截图文件夹", checked: Prefs.shotTo === "file", action: () => Prefs.set("shotTo", "file")}, {text: "剪贴板", checked: Prefs.shotTo === "clipboard", action: () => Prefs.set("shotTo", "clipboard")}, {line: true},
                            {header: "定时器"}, {text: "无", checked: Prefs.shotDelay === 0, action: () => Prefs.set("shotDelay", 0)}, {text: "5 秒", checked: Prefs.shotDelay === 5, action: () => Prefs.set("shotDelay", 5)}, {text: "10 秒", checked: Prefs.shotDelay === 10, action: () => Prefs.set("shotDelay", 10)}, {line: true},
                            {header: "选项"}, {text: "显示浮动缩略图", checked: Prefs.shotThumb, action: () => Prefs.set("shotThumb", !Prefs.shotThumb)}, {text: "显示鼠标指针", checked: Prefs.shotCursor, action: () => Prefs.set("shotCursor", !Prefs.shotCursor)}
                        ], {mode: "above", x: 36, owner: "capture"})
                    }
                    Accessible.role: Accessible.ButtonMenu; Accessible.name: "选项"
                }
                Button { text: "拍照"; capsule: true; prominent: true; enabled: root.mode !== "window"; onClicked: root.shoot(); anchors.verticalCenter: parent.verticalCenter }
                Item { width: 4; height: 1 }
            }
            Row {
                visible: bar.waiting
                anchors.centerIn: parent; spacing: 16
                Label { width: 34; height: 56; text: Shots.left; size: 26; weight: Font.DemiBold; digits: true; horizontalAlignment: Text.AlignHCenter }
                Button { text: "取消"; capsule: true; onClicked: Shots.cancel(); anchors.verticalCenter: parent.verticalCenter }
            }
        }
        }
    }
}
