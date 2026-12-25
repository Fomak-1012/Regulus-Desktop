import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ui
import qs.core
import "marks.js" as Marks

// 截图标注。所有修改保存在内存，存储时由桥接写成单层图片并核对遮盖。
FloatingWindow {
    id: win
    title: "截图标注"
    readonly property var shot: Shots.editing ?? last
    property var last: ({path: "", width: 100, height: 100})
    readonly property bool active: stage.Window.active
    readonly property var self: ToplevelManager.toplevels.values.find(w => w.appId === "org.regulus.desk" && w.title === win.title) ?? null
    color: Theme.dark ? "#1a1b1d" : "#e9edf1"
    minimumSize: Qt.size(900, 420)
    readonly property real ratio: stage.QsWindow.window?.devicePixelRatio ?? 1.5
    Component.onCompleted: {
        last = Shots.editing
        const m = Hyprland.focusedMonitor, W = m ? m.width / m.scale : 1440, H = m ? m.height / m.scale : 900
        implicitWidth = Math.max(900, Math.min(W * .84, last.width / (m?.scale || 1.5) + 48)); implicitHeight = Math.max(460, Math.min(H - 150, last.height / (m?.scale || 1.5) + 100))
    }
    onVisibleChanged: if (!visible) Shots.editing = null
    Component.onDestruction: Menus.forget(win)
    Connections { target: Shots; function onEditingChanged() { if (Shots.editing && Shots.editing !== win.last) { win.last = Shots.editing; win.marks = []; win.crop = null; win.past = []; win.future = []; win.picked = -1 } } }

    // —— 内容与撤销 ——
    property var marks: []
    property var crop: null
    property var past: []
    property var future: []
    property var live: null
    property int picked: -1
    readonly property bool dirty: marks.length > 0 || !!crop
    property bool busy: false
    function push(m, c) { past = [...past, {marks: marks, crop: crop}]; future = []; marks = m; if (c !== undefined) crop = c }
    function undo() { if (!past.length) return; const o = past[past.length - 1]; future = [{marks: marks, crop: crop}, ...future]; past = past.slice(0, -1); marks = o.marks; crop = o.crop; picked = -1 }
    function redo() { if (!future.length) return; const o = future[0]; past = [...past, {marks: marks, crop: crop}]; future = future.slice(1); marks = o.marks; crop = o.crop; picked = -1 }
    function remove() { if (picked >= 0) { push(marks.filter((m, i) => i !== picked)); picked = -1 } }
    function restyle(o) { if (picked >= 0) push(marks.map((m, i) => i === picked ? Object.assign({}, m, m.kind === "text" && o.width ? {size: sizes[levels.indexOf(o.width)] * ratio} : o.width ? {width: o.width * ratio} : o) : m)) }

    property string tool: "arrow"
    property color ink: "#ff3b30"
    property color veil: Theme.dark ? "#8e8e93" : "#1c1c1e"     // 遮盖颜色，与所在画面有别才看得出遮盖位置
    readonly property color shade: tool === "redact" || marks[picked]?.kind === "redact" ? veil : ink
    readonly property var levels: [3, 5, 8]
    readonly property var sizes: [18, 26, 40]
    property int level: 1
    readonly property real thick: levels[level] * ratio
    onToolChanged: { writer.finish(); if (tool !== "pick") picked = -1; cutter.setup() }

    function store(to) { writer.finish(); if (tool === "crop") cutter.apply(); busy = true; Shots.save(shot, to, marks, crop, "edit") }
    property bool leaving: false
    Connections {
        target: Shots
        enabled: Shots.from === "edit"
        function onExported(info) { win.busy = false; if (info.file) win.visible = false }
        function onFailed() { win.busy = false }
    }
    function leave() {
        writer.finish()
        if (!dirty) { visible = false; return }
        Desk.alert({icon: "org.regulus.capture", title: "要存储这张截图吗？", text: "关闭后，未存储的标注会丢失。", buttons: [{text: "不存储", danger: true, action: () => win.visible = false}, {text: "取消"}, {text: "存储", prominent: true, action: () => win.store("file")}]})
    }

    FocusScope {
        id: stage
        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            const mod = e.modifiers & (Qt.ControlModifier | Qt.MetaModifier), shift = e.modifiers & Qt.ShiftModifier
            const keys = {[Qt.Key_V]: "pick", [Qt.Key_A]: "arrow", [Qt.Key_T]: "text", [Qt.Key_R]: "box", [Qt.Key_O]: "ellipse", [Qt.Key_P]: "pen", [Qt.Key_M]: "redact", [Qt.Key_K]: "crop"}
            e.accepted = true
            if (mod && e.key === Qt.Key_Z) shift ? win.redo() : win.undo()
            else if (mod && e.key === Qt.Key_S) win.store("file")
            else if (mod && e.key === Qt.Key_C) win.store("clipboard")
            else if (mod && e.key === Qt.Key_W) win.leave()
            else if (e.key === Qt.Key_Escape) { if (win.tool === "crop") win.tool = "pick"; else if (win.picked >= 0) win.picked = -1; else win.leave() }
            else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && win.tool === "crop") { cutter.apply(); win.tool = "pick" }
            else if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) win.remove()
            else if (!mod && keys[e.key]) win.tool = keys[e.key]
            else e.accepted = false
            if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) Menus.byKeys = true
        }

        // —— 画布 ——
        Item {
            id: view
            y: 52; width: parent.width; height: parent.height - 52; clip: true
            // 裁剪后只显示保留部分，选用裁剪工具时重新显示全图
            readonly property bool noted: win.tool === "redact" || win.tool === "crop"
            readonly property var part: win.crop && win.tool !== "crop" ? win.crop : [0, 0, win.shot.width, win.shot.height]
            readonly property real fit: Math.min((width - 40) / part[2], (height - (noted ? 66 : 40)) / part[3], 1 / win.ratio)
            property real zoom: 1
            readonly property real k: fit * zoom
            property real panX: 0
            property real panY: 0
            function scaleBy(f, x, y) { const z = f === 0 ? 1 : Math.max(1, Math.min(8, zoom * f)), r = z / zoom; panX = z === 1 ? 0 : (panX - (x - width / 2)) * r + (x - width / 2); panY = z === 1 ? 0 : (panY - (y - height / 2)) * r + (y - height / 2); zoom = z }
            Item {
                id: sheet
                width: view.part[2] * view.k; height: view.part[3] * view.k
                x: Math.round((view.width - width) / 2 + view.panX); y: Math.round((view.height - (view.noted ? 28 : 0) - height) / 2 - 4 + view.panY)
                Plate { anchors.fill: parent; radius: 2; smoothing: 0; color: Theme.card; shadow: Theme.dark ? .5 : .2; shadowSize: 16; shadowY: 5 }
                Item {
                    anchors.fill: parent; clip: win.tool !== "crop"
                    Item {
                        id: board
                        x: -view.part[0] * view.k; y: -view.part[1] * view.k; width: win.shot.width * view.k; height: win.shot.height * view.k
                        Image { anchors.fill: parent; source: win.shot.path ? "file://" + win.shot.path : ""; asynchronous: true; smooth: true; mipmap: view.k * win.ratio < .8; cache: false }
                        Item {
                            transform: Scale { xScale: view.k; yScale: view.k }
                            Repeater { id: drawn; model: win.marks; Mark { required property var modelData; required property int index; mark: modelData; bound: Qt.size(win.shot.width, win.shot.height); visible: writer.index !== index } }
                            Mark { mark: win.live; bound: Qt.size(win.shot.width, win.shot.height) }
                        }
                        // 选中框
                        Rectangle {
                            readonly property var r: win.picked >= 0 && win.marks[win.picked] ? Marks.bounds(win.marks[win.picked], pen.sizeOf(win.picked)) : null
                            visible: !!r; color: "transparent"; border { width: 1.5; color: Theme.accent } radius: 4
                            x: (r?.[0] ?? 0) * view.k - 6; y: (r?.[1] ?? 0) * view.k - 6; width: (r?.[2] ?? 0) * view.k + 12; height: (r?.[3] ?? 0) * view.k + 12
                        }
                        MouseArea {
                            id: pen
                            anchors.fill: parent
                            enabled: win.tool !== "crop"
                            preventStealing: true
                            cursorShape: win.tool === "pick" ? Qt.ArrowCursor : win.tool === "text" ? Qt.IBeamCursor : Qt.CrossCursor
                            property point start
                            property var base: null
                            function sizeOf(i) { const t = drawn.itemAt(i)?.textSize; return t ? {w: t.width, h: t.height} : null }
                            function at(e) { return [Math.max(0, Math.min(win.shot.width, e.x / view.k)), Math.max(0, Math.min(win.shot.height, e.y / view.k))] }
                            function find(x, y) { for (let i = win.marks.length - 1; i >= 0; i--) if (Marks.hit(win.marks[i], x, y, 6 / view.k, sizeOf(i))) return i; return -1 }
                            onPressed: e => {
                                stage.forceActiveFocus()
                                const open = writer.visible; writer.finish()
                                const [x, y] = at(e), c = win.ink.toString(), w = win.thick
                                start = Qt.point(x, y)
                                if (win.tool === "pick") { win.picked = find(x, y); base = win.picked >= 0 ? win.marks[win.picked] : null; return }
                                if (win.tool === "text") { if (open) return; const i = find(x, y); if (i >= 0 && win.marks[i].kind === "text") writer.edit(i); else writer.begin(x, y); return }
                                win.live = win.tool === "arrow" ? {kind: "arrow", from: [x, y], to: [x, y], width: w, color: c} : win.tool === "pen" ? {kind: "pen", points: [[x, y]], width: w, color: c} : win.tool === "redact" ? {kind: "redact", rect: [x, y, 0, 0], color: win.veil.toString()} : {kind: win.tool, rect: [x, y, 0, 0], width: w, color: c}
                            }
                            onPositionChanged: e => {
                                const [x, y] = at(e), dx = x - start.x, dy = y - start.y
                                if (win.tool === "pick") { if (base) win.marks = win.marks.map((m, i) => i === win.picked ? Marks.moved(base, dx, dy) : m); return }
                                if (!win.live) return
                                if (win.live.kind === "arrow") {
                                    let tx = x, ty = y
                                    if (e.modifiers & Qt.ShiftModifier) { const a = Math.round(Math.atan2(dy, dx) / (Math.PI / 4)) * Math.PI / 4, l = Math.hypot(dx, dy); tx = start.x + Math.cos(a) * l; ty = start.y + Math.sin(a) * l }
                                    win.live = Object.assign({}, win.live, {to: [tx, ty]})
                                } else if (win.live.kind === "pen") { const p = win.live.points, o = p[p.length - 1]; if (Math.hypot(x - o[0], y - o[1]) > 2.5) win.live = Object.assign({}, win.live, {points: [...p, [x, y]]}) }
                                else { let w = dx, h = dy; if (e.modifiers & Qt.ShiftModifier) { const s = Math.max(Math.abs(w), Math.abs(h)); w = Math.sign(w || 1) * s; h = Math.sign(h || 1) * s } win.live = Object.assign({}, win.live, {rect: [start.x, start.y, w, h]}) }
                            }
                            onReleased: {
                                if (win.tool === "pick") { if (base && win.marks[win.picked] !== base) { const now = win.marks, i = win.picked; win.marks = now.map((m, j) => j === i ? base : m); win.push(now) } base = null; return }
                                const m = win.live; win.live = null
                                if (m && Marks.useful(m)) win.push([...win.marks, m])
                            }
                            onDoubleClicked: e => { const [x, y] = at(e), i = find(x, y); if (win.tool === "pick" && i >= 0 && win.marks[i].kind === "text") { base = null; writer.edit(i) } }
                        }
                        // 文字输入，字体与导出一致，支持输入法
                        TextEdit {
                            id: writer
                            property int index: -1
                            property real px: 0
                            property real py: 0
                            property real size: 40
                            property color tint: win.ink
                            visible: false
                            x: px * view.k; y: py * view.k
                            width: Math.max(contentWidth + 6, 12)
                            color: index >= 0 ? tint : win.ink; selectByMouse: true; selectionColor: Theme.veil(Theme.accent, .35); selectedTextColor: color
                            font { family: "Noto Sans CJK SC"; weight: Font.Bold; pixelSize: Math.max(4, size * view.k) }
                            renderType: Text.NativeRendering
                            function begin(x, y) { index = -1; px = x; size = win.sizes[win.level] * win.ratio; py = y - size * .7; text = ""; visible = true; forceActiveFocus() }
                            function edit(i) { const m = win.marks[i]; win.picked = -1; index = i; px = m.at[0]; py = m.at[1]; size = m.size; tint = m.color; text = m.text; visible = true; forceActiveFocus(); selectAll() }
                            function finish() {
                                if (!visible) return
                                visible = false; focus = false
                                const m = {kind: "text", at: [px, py], text: text, size: size, color: (index >= 0 ? tint : win.ink).toString()}, i = index
                                index = -1
                                if (i >= 0) { if (!text.trim()) win.push(win.marks.filter((_, j) => j !== i)); else if (text !== win.marks[i].text) win.push(win.marks.map((o, j) => j === i ? m : o)) }
                                else if (text.trim()) win.push([...win.marks, m])
                                stage.forceActiveFocus()
                            }
                            Keys.onEscapePressed: finish()
                            Keys.onPressed: e => { if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && e.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) { finish(); e.accepted = true } }
                            Rectangle { z: -1; anchors { fill: parent; margins: -5 } color: "transparent"; radius: 5; border { width: 1; color: Theme.veil(Theme.accent, .7) } }
                        }
                        // 裁剪
                        Item {
                            id: cutter
                            anchors.fill: parent
                            visible: win.tool === "crop"
                            property rect r: Qt.rect(0, 0, 1, 1)
                            function setup() { if (win.tool !== "crop") return; const c = win.crop ?? [0, 0, win.shot.width, win.shot.height]; r = Qt.rect(c[0], c[1], c[2], c[3]) }
                            function apply() { const c = [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)], whole = c[0] <= 0 && c[1] <= 0 && c[2] >= win.shot.width && c[3] >= win.shot.height; if (JSON.stringify(whole ? null : c) !== JSON.stringify(win.crop)) win.push(win.marks, whole ? null : c) }
                            Repeater {
                                model: 4
                                Rectangle {
                                    required property int index
                                    readonly property rect s: Qt.rect(cutter.r.x * view.k, cutter.r.y * view.k, cutter.r.width * view.k, cutter.r.height * view.k)
                                    color: "#8c000000"
                                    x: index === 1 ? s.x + s.width : 0; y: index === 0 ? 0 : index === 3 ? s.y + s.height : s.y
                                    width: index === 0 || index === 3 ? parent.width : index === 1 ? parent.width - x : s.x; height: index === 0 ? s.y : index === 3 ? parent.height - y : s.height
                                }
                            }
                            Rectangle {
                                x: cutter.r.x * view.k; y: cutter.r.y * view.k; width: cutter.r.width * view.k; height: cutter.r.height * view.k; color: "transparent"; border { width: 1; color: "white" }
                                Repeater { model: 2; Rectangle { required property int index; x: parent.width * (index + 1) / 3; width: 1; height: parent.height; color: "#59ffffff" } }
                                Repeater { model: 2; Rectangle { required property int index; y: parent.height * (index + 1) / 3; height: 1; width: parent.width; color: "#59ffffff" } }
                                Repeater { model: 4; Rectangle { required property int index; width: 12; height: 12; radius: 6; color: "white"; border { width: 1; color: "#4d000000" } x: (index & 1 ? parent.width : 0) - 6; y: (index >> 1 ? parent.height : 0) - 6 } }
                            }
                            MouseArea {
                                // 图片边缘外侧也能抓住手柄
                                readonly property int slack: 16
                                anchors { fill: parent; margins: -slack } preventStealing: true; hoverEnabled: true
                                property string grip: ""
                                property point start
                                property rect old
                                function find(mx, my) { const x = mx - slack, y = my - slack, s = cutter.r, k = view.k, m = 14, l = Math.abs(x - s.x * k) < m, q = Math.abs(x - (s.x + s.width) * k) < m, t = Math.abs(y - s.y * k) < m, b = Math.abs(y - (s.y + s.height) * k) < m; return (t ? "n" : b ? "s" : "") + (l ? "w" : q ? "e" : "") || "move" }
                                cursorShape: ({n: Qt.SizeVerCursor, s: Qt.SizeVerCursor, w: Qt.SizeHorCursor, e: Qt.SizeHorCursor, nw: Qt.SizeFDiagCursor, se: Qt.SizeFDiagCursor, ne: Qt.SizeBDiagCursor, sw: Qt.SizeBDiagCursor})[grip] ?? Qt.OpenHandCursor
                                onPressed: e => { start = Qt.point(e.x, e.y); old = cutter.r; grip = find(e.x, e.y) }
                                onPositionChanged: e => {
                                    if (!pressed) { grip = find(e.x, e.y); return }
                                    const W = win.shot.width, H = win.shot.height, dx = (e.x - start.x) / view.k, dy = (e.y - start.y) / view.k, lim = (v, a, b) => Math.max(a, Math.min(b, v)), min = 16
                                    if (grip === "move") { cutter.r = Qt.rect(lim(old.x + dx, 0, W - old.width), lim(old.y + dy, 0, H - old.height), old.width, old.height); return }
                                    let l = old.x, t = old.y, r = l + old.width, b = t + old.height
                                    if (grip.includes("w")) l = lim(l + dx, 0, r - min); if (grip.includes("e")) r = lim(r + dx, l + min, W); if (grip.includes("n")) t = lim(t + dy, 0, b - min); if (grip.includes("s")) b = lim(b + dy, t + min, H)
                                    cutter.r = Qt.rect(l, t, r - l, b - t)
                                }
                                onDoubleClicked: { cutter.apply(); win.tool = "pick" }
                            }
                        }
                    }
                }
            }
            PinchHandler { target: null; onScaleChanged: d => view.scaleBy(d, centroid.position.x, centroid.position.y) }
            WheelHandler { acceptedModifiers: Qt.ControlModifier; onWheel: e => view.scaleBy(e.angleDelta.y > 0 ? 1.12 : 1 / 1.12, point.position.x, point.position.y) }
            WheelHandler { acceptedModifiers: Qt.NoModifier; enabled: view.zoom > 1; onWheel: e => { view.panX += e.pixelDelta.x || e.angleDelta.x / 4; view.panY += e.pixelDelta.y || e.angleDelta.y / 4 } }
            Label {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 }
                visible: text !== ""; height: 24; leftPadding: 12; rightPadding: 12; size: 12; color: "white"
                text: win.tool === "redact" ? "遮盖会写成实色，存储后无法还原原来的内容" : win.tool === "crop" ? "拖动边角调整范围，按回车完成" : ""
                Plate { z: -1; anchors.fill: parent; radius: 12; smoothing: 0; color: "#a6202226" }
            }
        }

        // —— 工具栏 ——
        Item {
            width: parent.width; height: 52
            DragHandler { target: null; onActiveChanged: if (active) win.startSystemMove() }
            TapHandler { onDoubleTapped: if (win.self) Desk.zoomWindow(win.self) }
            component Pill: Item {
                default property alias content: line.data
                width: line.width + 10; height: 36
                Plate { anchors.fill: parent; radius: 18; smoothing: 0; color: Theme.capsule; border: Theme.dark ? "#2bffffff" : "#0d000000"; borderWidth: .7; shadow: Theme.dark ? .16 : .11; shadowSize: 11; shadowY: 3 }
                TapHandler { }
                Row { id: line; x: 5; height: parent.height }
            }
            component Tool: Item {
                id: key
                property string glyph
                property string name
                property bool on: false
                property bool live: true
                signal clicked
                width: 33; height: 36; opacity: live ? 1 : .35
                Plate { anchors.centerIn: parent; width: 31; height: 28; radius: 14; smoothing: 0; color: press.pressed ? Theme.fill3 : key.on ? Theme.fill2 : Theme.fill; visible: key.on || near.hovered && key.live }
                Symbol { name: key.glyph; size: 18; color: key.on ? Theme.accent : Theme.glyph; anchors.centerIn: parent }
                HoverHandler { id: near; onHoveredChanged: if (hovered) { tip.target = key; tip.text = key.name } else if (tip.target === key) tip.target = null }
                TapHandler { id: press; enabled: key.live; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: key.clicked() }
                Accessible.role: Accessible.Button; Accessible.name: name
            }
            Lights { id: lights; x: parent.width - width - 19; y: 19; active: win.active; onClosed: win.leave(); onMinimized: if (win.self) Apps.minimize(win.self); onZoomed: if (win.self) Desk.zoomWindow(win.self) }
            Row {
                x: 10; y: 8; spacing: 8
                Pill {
                    Repeater {
                        model: [["pick", "cursor", "选择与移动  V"], ["arrow", "arrow", "箭头  A"], ["text", "text", "文字  T"], ["box", "square", "方框  R"], ["ellipse", "circle", "椭圆  O"], ["pen", "scribble", "画笔  P"], ["redact", "redact", "实色遮盖  M"], ["crop", "crop", "裁剪  K"]]
                        Tool { required property var modelData; glyph: modelData[1]; name: modelData[2]; on: win.tool === modelData[0]; onClicked: win.tool = modelData[0] }
                    }
                }
                Pill {
                    Repeater {
                        model: ["#ff3b30", "#ff9500", "#ffcc00", "#34c759", "#0a7aff", "#8e8e93", "#1c1c1e", "#ffffff"]
                        Item {
                            required property string modelData
                            readonly property bool now: win.shade.toString() === modelData
                            width: 23; height: 36
                            Plate { anchors.centerIn: parent; width: now ? 20 : 15; height: width; radius: width / 2; smoothing: 0; color: "transparent"; border: Theme.accent; borderWidth: 2; visible: now }
                            Plate { anchors.centerIn: parent; width: now ? 12 : 15; height: width; radius: width / 2; smoothing: 0; color: modelData; border: Theme.dark ? "#40ffffff" : "#26000000"; borderWidth: .7 }
                            TapHandler { onTapped: { if (win.tool === "redact" || win.marks[win.picked]?.kind === "redact") win.veil = modelData; else win.ink = modelData; win.restyle({color: modelData}) } }
                            Accessible.role: Accessible.RadioButton; Accessible.name: "颜色 " + modelData; Accessible.checked: now
                        }
                    }
                }
                Pill {
                    Repeater {
                        model: 3
                        Item {
                            required property int index
                            width: 27; height: 36
                            Plate { anchors.centerIn: parent; width: 25; height: 25; radius: 12.5; smoothing: 0; color: Theme.fill2; visible: win.level === index }
                            Rectangle { anchors.centerIn: parent; width: [5, 8, 12][index]; height: width; radius: width / 2; color: win.level === index ? Theme.accent : Theme.glyph }
                            TapHandler { onTapped: { win.level = index; win.restyle({width: win.levels[index]}) } }
                            Accessible.role: Accessible.RadioButton; Accessible.name: ["细", "中", "粗"][index]; Accessible.checked: win.level === index
                        }
                    }
                }
                Pill {
                    Tool { glyph: "undo"; name: "撤销  Ctrl+Z"; live: win.past.length > 0; onClicked: win.undo() }
                    Tool { glyph: "redo"; name: "重做  Ctrl+Shift+Z"; live: win.future.length > 0; onClicked: win.redo() }
                }
            }
            Row {
                anchors { right: lights.left; rightMargin: 16 } y: 10; spacing: 8
                Button { capsule: true; text: "拷贝"; enabled: !win.busy; onClicked: win.store("clipboard") }
                Button { capsule: true; prominent: true; text: "存储"; busy: win.busy; enabled: !win.busy; onClicked: win.store("file") }
            }
        }
        Tip { id: tip; x: target ? Math.max(8, Math.min(parent.width - width - 8, target.mapToItem(stage, target.width / 2, 0).x - width / 2)) : 0; y: 50 }
    }
}
