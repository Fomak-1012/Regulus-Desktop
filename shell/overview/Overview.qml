import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ui
import qs.core
import "arrange.js" as Plan

// 窗口概览。真实窗口的画面从原位置展开，进度由手势或动画给出，任意位置都能停下或反向。
// 自带壁纸底，合成器中的窗口被完全遮住，因此首尾两帧与桌面重合。
PanelWindow {
    id: win
    required property var modelData
    screen: modelData
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "regulus-overview"
    // 菜单打开时让出键盘，两层同时独占会互相抢焦点
    WlrLayershell.keyboardFocus: open && primed && !Menus.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"
    surfaceFormat.opaque: false
    readonly property bool open: Desk.popup === "overview"
    readonly property bool on: open || Desk.overview > .001
    readonly property real p: Math.max(0, Math.min(1.04, Desk.overview))
    visible: on
    Component.onCompleted: Menus.anchorTo(win, 0, 0, modelData.name)
    Component.onDestruction: Menus.forget(win)

    // —— 数据 ——
    readonly property var monitor: Hyprland.monitorFor(modelData)
    readonly property int space: Math.max(1, monitor?.activeWorkspace?.id ?? 1)
    readonly property var all: on ? Apps.ordered(Apps.windows).filter(w => (Apps.peer(w)?.workspace?.id ?? 0) > 0).reverse() : []
    readonly property var mine: all.filter(w => Apps.peer(w)?.workspace?.id === space && Apps.peer(w)?.monitor === monitor)
    readonly property var spaces: {
        const ids = new Set([space])
        for (const w of Hyprland.workspaces.values) if (w.id > 0 && (!w.monitor || w.monitor === monitor)) ids.add(w.id)
        return [...ids].sort((a, b) => a - b)
    }
    function box(w) {
        const i = Apps.peer(w)?.lastIpcObject; if (!i?.at) return null
        const head = (i.tags ?? []).includes("regulus-bar") ? 32 : 0
        return {key: Apps.address(w), x: i.at[0] - (monitor?.x ?? 0), y: i.at[1] - (monitor?.y ?? 0) - head, w: i.size[0], h: i.size[1] + head, head: head, night: (i.tags ?? []).includes("regulus-bar-dark"), full: i.fullscreen > 1}
    }
    readonly property real band: 146
    readonly property real floor: Desk.dock > .5 ? Theme.dockPlate + Theme.dockGap + 34 : 46
    readonly property var slots: Plan.arrange(mine.map(box).filter(Boolean), {x: 56, y: band + 30, w: width - 112, h: height - band - 30 - floor}, 34, .8)
    readonly property var labels: Theme.dark ? "#ffffff" : "#1c1c1e"

    // 画面未就绪前保持透明，避免先露出空壁纸
    property bool primed: false
    onOnChanged: {
        if (on) { chosen = null; aimed = null; Hyprland.refreshToplevels(); Hyprland.refreshWorkspaces(); limit.restart() }
        else { primed = false; Desk.staged = false; limit.stop() }
    }
    function check() { if (!on || primed) return; for (const w of mine) if (!films[Apps.address(w)]?.ready) return; if (wall.status !== Image.Ready) return; primed = true }
    Timer { id: limit; interval: 160; onTriggered: win.primed = true }
    onPrimedChanged: if (primed) { Desk.staged = true; stage.forceActiveFocus() }
    onSpaceChanged: { aimed = null; if (on) refresh.restart() }
    Timer { id: refresh; interval: 90; onTriggered: { Hyprland.refreshToplevels(); Hyprland.refreshWorkspaces() } }
    Connections { target: Apps; function onWindowsChanged() { if (win.on) refresh.restart() } }

    property var films: ({})
    property var chosen: null
    property var aimed: null            // 悬停或键盘选中的窗口
    property var held: null             // 正在拖动
    property int target: 0              // 拖放目标，-1 为新桌面
    function pick(w) { chosen = w; Desk.close(); Desk.later(() => Apps.focus(w)) }
    function go(id) { Desk.close(); if (id !== space) Desk.later(() => Hyprland.dispatch("workspace " + id)) }
    function send(w, id) { Hyprland.dispatch(`movetoworkspacesilent ${id},${Apps.address(w)}`); refresh.restart() }
    function fresh() { let n = 1; while (spaces.includes(n)) n++; return n }
    // 新桌面不切换过去，与手动合并的结果一样只在本次会话内有效
    function keep(id, on) { if (Desk.frames) Hyprland.dispatch(`regulus:desk ${on ? "keep" : "drop"} ${id}`); else if (on) Hyprland.dispatch("workspace " + id); refresh.restart() }
    function title(id) { return "桌面 " + id }
    function merge(id) {
        const i = spaces.indexOf(id), to = spaces[i > 0 ? i - 1 : 1]; if (!to) return
        all.filter(w => Apps.peer(w)?.workspace?.id === id).forEach(w => send(w, to))
        if (id === space) Hyprland.dispatch("workspace " + to)
        keep(id, false)
    }
    function menu(w, item, x, y) {
        const at = Menus.locate(item, x, y)
        Menus.show([{text: "显示窗口", action: () => win.pick(w)}, {text: "最小化", action: () => Apps.minimize(w)}, {text: "移到桌面", items: [...spaces.filter(i => i !== space).map(i => ({text: title(i), action: () => win.send(w, i)})), {text: "新桌面", action: () => win.send(w, win.fresh())}]}, {line: true}, {text: "关闭窗口", action: () => w.close()}], {x: at.x, y: at.y, mode: "point"}, "overview", at.screen, item)
    }

    // —— 截取 ——
    Repeater {
        model: ScriptModel { values: win.all }
        Snap {
            id: snap
            required property var modelData
            readonly property bool here: win.mine.includes(modelData)
            readonly property string key: Apps.address(modelData)
            window: modelData
            grain: here ? (win.mine.length > 4 ? .75 : 1) : .3
            live: here && win.open && Desk.overview === 1 && Bridge.hardware.profile !== "power-saver"
            onReadyChanged: win.check()
            Component.onCompleted: { win.films = Object.assign({}, win.films, {[key]: snap}); win.check() }
            Component.onDestruction: if (win.films[key] === snap) { const n = Object.assign({}, win.films); delete n[key]; win.films = n }
        }
    }

    FocusScope {
        id: stage
        anchors.fill: parent
        focus: true
        visible: win.primed
        Image { id: wall; anchors.fill: parent; source: Desk.wallpaper; sourceSize: Desk.wallpaperNeed; fillMode: Image.PreserveAspectCrop; mipmap: false; smooth: true; onStatusChanged: win.check() }
        Rectangle { anchors.fill: parent; color: "black"; opacity: (Theme.dark ? .16 : .05) * win.p }
        // 用最底层的 MouseArea 收取空白处点按，上层控件的点按不会连带关闭概览
        MouseArea { anchors.fill: parent; onClicked: Desk.close() }

        function step(dx, dy) {
            const l = win.mine.map(w => { const s = win.slots[Apps.address(w)], b = win.box(w); return s && b ? {w: w, cx: s.x + b.w * s.k / 2, cy: s.y + b.h * s.k / 2} : null }).filter(Boolean)
            if (!l.length) return
            const now = l.find(i => i.w === win.aimed) ?? l.find(i => i.w === Desk.front) ?? l[0]
            win.aimed = (Plan.next(l, now, dx, dy) ?? now).w
        }
        Keys.onPressed: e => {
            e.accepted = true
            const n = win.mine.indexOf(win.aimed), i = win.spaces.indexOf(win.space)
            if (e.key === Qt.Key_Escape) Desk.close()
            else if (e.modifiers & (Qt.ControlModifier | Qt.MetaModifier) && e.key === Qt.Key_Left) { if (i > 0) Hyprland.dispatch("workspace " + win.spaces[i - 1]) }
            else if (e.modifiers & (Qt.ControlModifier | Qt.MetaModifier) && e.key === Qt.Key_Right) { if (i < win.spaces.length - 1) Hyprland.dispatch("workspace " + win.spaces[i + 1]) }
            else if (e.key === Qt.Key_Left) step(-1, 0)
            else if (e.key === Qt.Key_Right) step(1, 0)
            else if (e.key === Qt.Key_Up) step(0, -1)
            else if (e.key === Qt.Key_Down) step(0, 1)
            else if (e.key === Qt.Key_Tab && win.mine.length) win.aimed = win.mine[(n + 1) % win.mine.length]
            else if (e.key === Qt.Key_Backtab && win.mine.length) win.aimed = win.mine[(n - 1 + win.mine.length) % win.mine.length]
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { if (win.aimed) win.pick(win.aimed); else Desk.close() }
            else if (e.key >= Qt.Key_1 && e.key <= Qt.Key_9) { const id = win.spaces[e.key - Qt.Key_1]; if (id) win.go(id) }
            else e.accepted = false
        }

        // —— 工作区栏 ——
        Item {
            id: strip
            width: parent.width; height: win.band
            y: -(height + 16) * Math.max(0, 1 - win.p)
            Item {
                anchors.fill: parent; clip: true
                ShaderEffectSource { id: upper; visible: false; width: 360; height: Math.round(360 * strip.height / strip.width); sourceItem: wall; sourceRect: Qt.rect(0, 0, wall.width, strip.height); textureSize: Qt.size(width, height); smooth: true; live: win.on }
                MultiEffect { anchors { fill: parent; margins: -40 } source: upper; visible: !Lens.reduced; autoPaddingEnabled: false; blurEnabled: true; blur: 1; blurMax: 40; saturation: .18 }
                Rectangle { anchors.fill: parent; color: Lens.reduced ? (Theme.dark ? "#1b2537" : "#eef1f5") : Theme.dark ? "#38101216" : "#24ffffff" }
            }
            Rectangle { y: parent.height; width: parent.width; height: 1; color: Theme.dark ? "#59000000" : "#30000000" }
            Rectangle { y: parent.height + 1; width: parent.width; height: 14; gradient: Gradient { GradientStop { position: 0; color: "#1a000000" } GradientStop { position: 1; color: "#00000000" } } }
            MouseArea { anchors.fill: parent }

            Row {
                id: desks
                anchors.horizontalCenter: parent.horizontalCenter
                y: 28 - 24 * Math.max(0, 1 - win.p); spacing: 32; opacity: Math.min(1, win.p)
                move: Transition { NumberAnimation { properties: "x"; duration: Theme.still ? 0 : 300; easing.type: Easing.OutQuint } }
                add: Transition { enabled: win.p > .98; NumberAnimation { property: "scale"; from: .7; to: 1; duration: Theme.still ? 0 : 300; easing.type: Easing.OutQuint } NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.still ? 0 : 200 } }
                Repeater {
                    id: tiles
                    model: ScriptModel { values: win.spaces }
                    Item {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property int id_: modelData
                        readonly property bool now: id_ === win.space
                        readonly property bool lit: win.target === id_ && !!win.held
                        readonly property real k: width / win.width
                        width: 144; height: Math.round(144 * win.height / win.width) + 28
                        Plate { x: -5; y: -5; width: parent.width + 10; height: parent.height - 28 + 10; radius: 8; color: "transparent"; border: Theme.accent; borderWidth: 3; visible: tile.now || tile.lit; opacity: tile.lit && !tile.now ? .75 : 1 }
                        Item {
                            width: parent.width; height: parent.height - 28; clip: true
                            scale: press.pressed ? .97 : 1
                            Behavior on scale { NumberAnimation { duration: Theme.quick } }
                            Image { anchors.fill: parent; source: Desk.wallpaper; sourceSize: Qt.size(432, 270); fillMode: Image.PreserveAspectCrop; asynchronous: true }
                            Repeater {
                                model: ScriptModel { values: win.all.filter(w => Apps.peer(w)?.workspace?.id === tile.id_) }
                                Item {
                                    id: mini
                                    required property var modelData
                                    readonly property var at: win.box(modelData) ?? {x: 0, y: 0, w: 1, h: 1, head: 0}
                                    readonly property var snap: win.films[Apps.address(modelData)] ?? null
                                    x: at.x * tile.k; y: at.y * tile.k
                                    width: at.w * tile.k; height: at.h * tile.k
                                    opacity: win.held === modelData ? .35 : 1
                                    Thumb { snap: mini.snap; wide: mini.width; tall: mini.height; frame: mini.at.head * tile.k; radius: 18 * tile.k; shade: 0; line: .16; rest: Theme.window; visible: !!mini.snap }
                                }
                            }
                            Rectangle { anchors.fill: parent; color: "transparent"; border { width: 1; color: Theme.dark ? "#26ffffff" : "#1a000000" } }
                        }
                        Label { y: parent.height - 22; width: parent.width + 28; x: -14; height: 20; horizontalAlignment: Text.AlignHCenter; text: win.title(tile.id_); color: win.labels; weight: tile.now ? Font.Medium : Font.Normal }
                        HoverHandler { id: near; margin: 6 }
                        TapHandler { id: press; enabled: !cross.hovered; onTapped: win.go(tile.id_) }
                        // 合并桌面：窗口移到相邻桌面，不会关闭任何应用
                        Item {
                            x: -9; y: -9; width: 20; height: 20
                            visible: (near.hovered || cross.hovered) && win.spaces.length > 1 && !win.held
                            Plate { anchors.fill: parent; radius: 10; smoothing: 0; color: Theme.dark ? "#f0505258" : "#f5ffffff"; border: "#22000000"; borderWidth: .7; shadow: .24; shadowSize: 5; shadowY: 1 }
                            Symbol { name: "close"; size: 10; weight: 1.5; anchors.centerIn: parent }
                            HoverHandler { id: cross }
                            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: win.merge(tile.id_) }
                            Accessible.role: Accessible.Button; Accessible.name: "合并" + win.title(tile.id_)
                        }
                        Accessible.role: Accessible.Button; Accessible.name: win.title(tile.id_)
                    }
                }
            }
            Item {
                id: add
                x: parent.width - 34 - 16; y: 57; width: 32; height: 32
                readonly property bool lit: win.target === -1 && !!win.held
                scale: lit ? 1.18 : tap.pressed ? .94 : 1
                Behavior on scale { NumberAnimation { duration: Theme.quick } }
                Plate { anchors.fill: parent; radius: 16; smoothing: 0; color: Theme.dark ? "#33ffffff" : "#59ffffff"; border: Theme.dark ? "#40ffffff" : "#80ffffff"; borderWidth: .8; gloss: .35 }
                Symbol { name: "plus"; size: 19; weight: 1.15; color: win.labels; anchors.centerIn: parent }
                TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: win.keep(win.fresh(), true) }
                Accessible.role: Accessible.Button; Accessible.name: "新建桌面"
            }
        }

        // —— 窗口 ——
        Item {
            id: field
            anchors.fill: parent
            Repeater {
                id: cells
                model: ScriptModel { values: win.mine }
                Item {
                    id: cell
                    required property var modelData
                    required property int index
                    readonly property string key: Apps.address(modelData)
                    readonly property var from: win.box(modelData) ?? {x: 0, y: 0, w: 10, h: 10, head: 0}
                    readonly property var to: win.slots[key] ?? {x: from.x, y: from.y, k: 1}
                    readonly property bool dragged: win.held === modelData
                    property real pullX: 0
                    property real pullY: 0
                    property real pinch: 1
                    readonly property real size: (1 + (to.k - 1) * win.p) * pinch
                    readonly property int corner: Theme.windowRadius
                    x: from.x + (to.x - from.x) * win.p + pullX
                    y: from.y + (to.y - from.y) * win.p + pullY
                    width: from.w * size; height: from.h * size
                    z: dragged ? 1000 : win.chosen === modelData ? 900 : 0
                    property real born: 0
                    opacity: Math.max(born, win.p < .98 ? 1 : 0)
                    Component.onCompleted: born = 1
                    Behavior on born { NumberAnimation { duration: Theme.calm } }
                    Behavior on pullX { enabled: !cell.dragged; NumberAnimation { duration: Theme.calm; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
                    Behavior on pullY { enabled: !cell.dragged; NumberAnimation { duration: Theme.calm; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
                    Behavior on pinch { enabled: !cell.dragged; NumberAnimation { duration: Theme.calm; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
                    Item {
                        width: cell.from.w; height: cell.from.h
                        transform: Scale { xScale: cell.size; yScale: cell.size }
                        Thumb { snap: win.films[cell.key] ?? null; wide: cell.from.w; tall: cell.from.h; frame: cell.from.head; radius: cell.from.full ? .1 : cell.corner; shrink: cell.size; shade: cell.from.full ? 0 : .3; rest: Theme.window; opacity: cell.dragged ? .9 : 1 }
                        Item {
                            visible: cell.from.head > 0
                            width: parent.width; height: cell.from.head
                            Repeater { model: [Theme.minimize, Theme.zoom, Theme.close]; Rectangle { required property var modelData; required property int index; x: cell.from.w - 70 + index * 23; y: 9; width: 14; height: 14; radius: 7; color: cell.modelData === Desk.front ? modelData : cell.from.night ? "#55575b" : "#d5d5d8" } }
                            Label { x: 14; width: parent.width - 100; height: parent.height; text: cell.modelData.title; weight: Font.DemiBold; color: cell.from.night ? "#d9ffffff" : "#c4000000" }
                        }
                        AppIcon { visible: !win.films[cell.key]?.ready; icon: Apps.of(cell.modelData).icon; size: 96; anchors.centerIn: parent }
                    }
                    Plate { visible: win.aimed === cell.modelData && win.p > .98 && !cell.dragged; anchors { fill: parent; margins: -6 } color: "transparent"; border: Theme.accent; borderWidth: 3.5; radius: cell.corner * cell.size + 6 }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        property point start
                        onEntered: if (!win.held) win.aimed = cell.modelData
                        onPressed: e => start = mapToItem(field, e.x, e.y)
                        onPositionChanged: e => {
                            if (!(pressedButtons & Qt.LeftButton)) return
                            const g = mapToItem(field, e.x, e.y)
                            if (!cell.dragged && Math.hypot(g.x - start.x, g.y - start.y) > 7) win.held = cell.modelData
                            if (!cell.dragged) return
                            // 靠近工作区栏时缩小，抓取点保持在指针下
                            const near = Math.max(0, Math.min(1, (win.band + 130 - g.y) / 130)), k = 1 - near * .62
                            const fx = (start.x - cell.to.x), fy = (start.y - cell.to.y)
                            cell.pinch = k; cell.pullX = g.x - start.x + fx * (1 - k); cell.pullY = g.y - start.y + fy * (1 - k)
                            win.target = win.aim(g.x, g.y)
                        }
                        onReleased: e => {
                            if (cell.dragged) {
                                const to = win.target; win.held = null; win.target = 0; cell.pinch = 1; cell.pullX = 0; cell.pullY = 0
                                if (to === -1) win.send(cell.modelData, win.fresh()); else if (to > 0 && to !== win.space) win.send(cell.modelData, to)
                            } else if (e.button === Qt.RightButton) win.menu(cell.modelData, this, e.x, e.y)
                            else if (e.button === Qt.MiddleButton) cell.modelData.close()
                            else win.pick(cell.modelData)
                        }
                        onCanceled: { win.held = null; win.target = 0; cell.pinch = 1; cell.pullX = 0; cell.pullY = 0 }
                    }
                    Accessible.role: Accessible.Button; Accessible.name: modelData.title
                }
            }
        }
        // 选中窗口的名称
        Item {
            id: tag
            property var w: null
            readonly property bool on: !!win.aimed && win.p > .98 && !win.held && win.mine.includes(win.aimed)
            readonly property var from: w ? win.box(w) : null
            readonly property var to: w ? win.slots[Apps.address(w)] : null
            Connections { target: win; function onAimedChanged() { if (win.aimed) tag.w = win.aimed } }
            visible: opacity > 0 && !!from && !!to
            opacity: on ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fade } }
            width: Math.min(420, words.implicitWidth) + 46; height: 28
            x: from && to ? Math.max(8, Math.min(win.width - width - 8, to.x + from.w * to.k / 2 - width / 2)) : 0
            y: from && to ? to.y + from.h * to.k + 3 : 0
            Plate { anchors.fill: parent; radius: 14; smoothing: 0; color: Theme.dark ? "#eb2b2c30" : "#ebf7f7f9"; shadow: .2; shadowSize: 12; shadowY: 3; border: Theme.dark ? "#24ffffff" : "#14000000"; borderWidth: .7 }
            AppIcon { icon: tag.w ? Apps.of(tag.w).icon : ""; size: 18; x: 9; anchors.verticalCenter: parent.verticalCenter }
            Label { id: words; x: 33; width: parent.width - 46; height: parent.height; text: tag.w?.title || (tag.w ? Apps.of(tag.w).name : "") }
        }
        Label { anchors.horizontalCenter: parent.horizontalCenter; y: (parent.height + win.band - win.floor) / 2 - 10; visible: !win.mine.length; opacity: win.p; text: "这个桌面没有打开的窗口"; size: 15; color: "#e6ffffff"; style: Text.Raised; styleColor: "#40000000" }
    }
    function aim(x, y) {
        if (y > band + 20) return 0
        if (x > width - 90) return -1
        for (let i = 0; i < tiles.count; i++) { const t = tiles.itemAt(i), q = t.mapToItem(field, 0, 0); if (x >= q.x - 14 && x <= q.x + t.width + 14) return t.id_ }
        return 0
    }
}
