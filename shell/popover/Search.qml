import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.ui
import qs.core
import "search.js" as Search

// 聚焦搜索。检索应用、窗口、文件与系统设置，并可计算，全部在本机完成。
// 应用列表与剪贴板历史共用这一界面，由程序坞和快捷键直接进入。
FocusScope {
    id: root
    property real phase: 0
    anchors.fill: parent
    property string mode: Desk.detail.mode ?? ""        // "" apps clip
    property string query: input.text
    property int cursor: 0
    property var found: []
    property var foundFor: null
    readonly property bool plain: mode === "" && !query
    readonly property var chip: ({apps: {text: "应用", symbol: "grid", hint: "搜索应用"}, clip: {text: "剪贴板", symbol: "clipboard", hint: "搜索剪贴板历史"}})[mode] ?? null
    onQueryChanged: { cursor = 0; ask.restart() }
    onModeChanged: { cursor = 0; ask.restart() }
    // 只在查看期间向后端索取剪贴板内容，关闭后外壳不再持有
    readonly property bool clipping: mode === "clip"
    onClippingChanged: Bridge.watch("clip", clipping)
    Component.onDestruction: if (clipping) Bridge.watch("clip", false)
    Component.onCompleted: { input.forceActiveFocus() }
    Connections { target: Desk; function onSerialChanged() { if (Desk.popup === "launcher") { root.mode = Desk.detail.mode ?? ""; input.text = "" } } }
    Timer { id: ask; interval: 90; onTriggered: if (root.clipping) Bridge.send("clip.find", root.query.trim()); else if (root.query.trim() && root.mode === "") Bridge.send("files", root.query.trim()) }
    Connections { target: Bridge; function onReply(kind, data, all) { if (kind === "files") { root.found = data ?? []; root.foundFor = all.query } } }

    // —— 数据来源 ——
    readonly property var pages: [["关于本机", "about", "laptop"], ["Wi‑Fi 与网络", "network", "wifi", "wifi 无线 vpn"], ["蓝牙", "bluetooth", "bluetooth"], ["电池", "battery", "battery", "power 电源模式 充电"], ["外观", "appearance", "contrast", "dark light theme 主题 深色 浅色"], ["壁纸", "wallpaper", "wallpaper"], ["菜单栏与程序坞", "dock", "dock"], ["显示器", "displays", "display", "投屏 亮度"], ["声音", "sound", "speaker-3", "volume 音量"],
        ["通知", "notifications", "bell", "勿扰 dnd"], ["键盘与触控板", "keyboard", "keyboard", "shortcut 快捷键 手势 trackpad 输入法"], ["隐私与安全", "privacy", "shield", "剪贴板 锁屏"], ["更新与恢复", "update", "refresh", "doctor 诊断 回退 升级"]]
    readonly property var providers: [
        {id: "calc", list: q => { const v = Search.calculate(q); return v === null ? [] : [{key: "calc", kind: "calc", text: v, note: q.trim() + " =", symbol: "plus", rank: 120, act: () => { Quickshell.clipboardText = v; Desk.say("结果已拷贝") }}] }},
        {id: "apps", list: q => Apps.all.map(a => ({key: "app:" + a.id, kind: "app", text: a.name, note: Apps.windowsOf(a.id).length ? "已打开" : "应用程序", icon: a.icon, rank: Search.score(a.name, q, [a.id, a.full, a.entry?.name, a.entry?.genericName, ...(a.entry?.keywords ?? [])].filter(Boolean).join(" ")) + (Apps.running.includes(a.id) ? 3 : 0), act: () => Apps.activate(a.id)}))},
        {id: "windows", list: q => Apps.windows.map((w, i) => ({key: "win:" + Apps.address(w), kind: "window", text: w.title || Apps.of(w).name, note: "窗口 · " + Apps.of(w).name, icon: Apps.of(w).icon, rank: Search.score(w.title || "", q) - 6, act: () => Apps.focus(w)}))},
        {id: "settings", list: q => root.pages.map(p => ({key: "set:" + p[1], kind: "settings", text: p[0], note: "系统设置", symbol: p[2], rank: Search.score(p[0], q, "settings " + p[1] + " " + (p[3] ?? "")) - 4, act: () => Desk.settings(p[1])}))},
        {id: "files", list: q => (root.foundFor === q.trim() || root.found.length ? root.found : []).map((f, i) => root.file(f, 52 - i))}
    ]
    function file(f, rank) { return {key: "file:" + f.path, kind: "file", text: f.name, note: f.folder, icon: Desk.fileIcon(f.kind), rank: rank, file: f, act: () => Bridge.send("open", f.path)} }
    function ago(t) { return Notes.when(t * 1000) }

    readonly property var results: {
        const q = query.trim()
        if (mode === "clip") {
            const c = Bridge.clip
            return (!c || c.hidden ? [] : c.items ?? []).map(i => ({key: "clip:" + i.id, kind: "clip", text: (i.text || "图片").replace(/\s+/g, " ").trim(), note: [i.pinned ? "已置顶" : "", ago(i.time), i.kind === "image" ? "图片" : i.lines > 1 ? i.lines + " 行" : ""].filter(Boolean).join(" · "), symbol: i.kind === "image" ? "photo" : i.kind === "files" ? "doc" : "text", image: i.image, item: i, act: plain => Desk.pasteItem(i.id, plain)}))
        }
        if (mode === "apps") return providers[1].list(q).filter(r => r.rank > 3 || !q).sort((a, b) => q ? b.rank - a.rank : 0)
        if (!q) return []
        const all = []
        for (const p of providers) for (const r of p.list(q)) if (r.rank > 0 && (r.kind !== "app" || r.rank > 3)) all.push(r)
        const seen = {}, limit = {app: 6, window: 3, settings: 3, file: 6}
        return all.sort((a, b) => b.rank - a.rank).filter(r => (seen[r.kind] = (seen[r.kind] ?? 0) + 1) <= (limit[r.kind] ?? 9)).slice(0, 14)
    }
    readonly property bool gridded: mode === "apps"
    readonly property int columns: gridded ? 6 : 1
    onResultsChanged: if (cursor >= results.length) cursor = Math.max(0, results.length - 1)
    function fire(i, plain) { const r = results[i]; if (!r) return; Desk.close(); Desk.later(() => r.act(plain)) }
    function move(d) { if (!results.length) return; cursor = Math.max(0, Math.min(results.length - 1, cursor + d)); area.follow() }
    function more(i, item, x, y) {
        const r = results[i]; if (!r) return
        cursor = i
        const l = []
        if (r.kind === "clip") l.push({text: "粘贴", symbol: "clipboard", action: () => root.fire(i)}, {text: "粘贴为纯文本", symbol: "text", enabled: r.item.kind !== "image", action: () => root.fire(i, true)}, {text: "只拷贝", symbol: "copy", action: () => { Bridge.send("clip.copy", {id: r.item.id}); Desk.say("已拷贝"); Desk.close() }}, {line: true}, {text: r.item.pinned ? "取消置顶" : "置顶", symbol: r.item.pinned ? "pin-off" : "pin", action: () => Bridge.send("clip.pin", r.item.id)}, {text: "删除", symbol: "trash", danger: true, action: () => Bridge.send("clip.remove", r.item.id)})
        else if (r.kind === "file") l.push({text: "打开", action: () => root.fire(i)}, {text: "在“文件管理”中显示", action: () => { Desk.close(); Bridge.send("reveal", r.file.path) }}, {text: "快速预览", action: () => { Desk.close(); Bridge.send("preview", r.file.path) }})
        else if (r.kind === "app") { const id = r.key.slice(4), on = Prefs.pins.includes(id); l.push({text: "打开", action: () => root.fire(i)}, {text: on ? "从程序坞移除" : "保留在程序坞", action: () => Prefs.set("pins", on ? Prefs.pins.filter(p => p !== id) : [...Prefs.pins, id])}) }
        if (l.length) { const p = Menus.locate(item, x, y); Menus.show(l, {x: p.x, y: p.y, mode: "point"}, "spot", p.screen, item) }
    }

    Item {
        id: stage
        width: 640; x: (parent.width - width) / 2
        y: parent.height * .2
        opacity: root.phase
        scale: .975 + .025 * root.phase
        transformOrigin: Item.Top
        readonly property bool open: !root.plain
        property real k: open ? 1 : 0
        Behavior on k { NumberAnimation { duration: Theme.still ? 0 : 160 * Theme.pace; easing.type: Easing.OutCubic } }
        MouseArea { width: parent.width; height: box.height; acceptedButtons: Qt.AllButtons }

        Glass {
            id: box
            preset: Theme.panel
            width: parent.width
            height: 56 + (stage.open ? area.tall : 0)
            Behavior on height { NumberAnimation { duration: Theme.calm; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
            radius: 28
            smoothing: height > 60 ? 1 : 0
            Item {
                id: top_
                width: parent.width; height: 56
                Symbol { x: 19; name: root.chip?.symbol ?? "search"; size: 22; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
                Plate {
                    id: tag
                    visible: !!root.chip; x: 52; width: visible ? words.implicitWidth + 20 : 0; height: 28; radius: 14; smoothing: 0; color: Theme.fill2; anchors.verticalCenter: parent.verticalCenter
                    Label { id: words; anchors.centerIn: parent; text: root.chip?.text ?? ""; weight: Font.Medium }
                }
                TextInput {
                    id: input
                    anchors { left: parent.left; leftMargin: root.chip ? tag.x + tag.width + 10 : 53; right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                    focus: true
                    color: Theme.ink; selectionColor: Theme.veil(Theme.accent, .35); selectedTextColor: Theme.ink
                    font.family: Theme.sans; font.pixelSize: 22; font.letterSpacing: -.3; font.hintingPreference: Font.PreferNoHinting
                    renderType: Text.NativeRendering
                    clip: true; selectByMouse: true
                    Label { visible: !input.text && !input.preeditText; anchors.verticalCenter: parent.verticalCenter; size: 22; color: Theme.ink3; text: root.chip ? root.chip.hint : "聚焦搜索" }
                    Keys.onPressed: e => {
                        e.accepted = true
                        if (e.key === Qt.Key_Escape) { if (input.text) input.clear(); else if (root.mode && !Desk.detail.mode) root.mode = ""; else Desk.close() }
                        else if (e.key === Qt.Key_Down) root.move(root.columns)
                        else if (e.key === Qt.Key_Up) root.move(-root.columns)
                        else if (e.key === Qt.Key_Left && root.gridded && input.cursorPosition === 0) root.move(-1)
                        else if (e.key === Qt.Key_Right && root.gridded && input.cursorPosition === input.length) root.move(1)
                        else if (e.key === Qt.Key_Backspace && !input.text && !input.preeditText && root.mode) root.mode = ""
                        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) root.fire(root.cursor, !!(e.modifiers & Qt.ShiftModifier))
                        else if (e.key === Qt.Key_P && e.modifiers & Qt.ControlModifier && root.mode === "clip") { const r = root.results[root.cursor]; if (r) Bridge.send("clip.pin", r.item.id) }
                        else if (e.key === Qt.Key_Delete && root.mode === "clip" && !input.text) { const r = root.results[root.cursor]; if (r) Bridge.send("clip.remove", r.item.id) }
                        else e.accepted = false
                    }
                }
            }
            Rectangle { x: 20; width: parent.width - 40; y: 56; height: 1; color: Theme.hair; visible: stage.open; opacity: stage.k }
            Item {
                id: area
                y: 57; width: 640; height: Math.max(0, box.height - 57); clip: true
                opacity: Math.max(0, stage.k * 2 - 1)
                readonly property real head: root.mode === "clip" ? 40 : 0
                readonly property int count: root.results.length
                readonly property real natural: root.gridded ? Math.ceil(count / 6) * 108 + 16 : count * 44 + 16
                readonly property real tall: (count ? Math.min(natural, root.gridded ? 440 : 412) : 76) + head + 1
                function follow() { if (root.gridded) view.reveal(Math.floor(root.cursor / 6) * 108, 116); else view.reveal(root.cursor * 44, 60) }
                // 剪贴板的开关与清理
                Item {
                    visible: root.mode === "clip"; width: parent.width; height: 40
                    Label { x: 22; height: parent.height; size: 12; color: Theme.ink2; text: !Bridge.clip ? "剪贴板历史不可用" : Bridge.clip.hidden ? "锁屏期间不显示内容" : !Prefs.clipboard ? "历史记录默认关闭，开启后只保存在内存中" : Bridge.clip.paused ? "已暂停记录" : "正在记录 · 敏感内容不会保存" }
                    Row {
                        anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter } spacing: 8
                        Button { visible: Prefs.clipboard; text: Bridge.clip?.paused ? "继续" : "暂停"; onClicked: { Bridge.send("clip.pause", !Bridge.clip?.paused); input.forceActiveFocus() } }
                        Button { visible: Prefs.clipboard && area.count > 0; text: "清除"; danger: true; onClicked: { Bridge.send("clip.clear"); input.forceActiveFocus() } }
                        Button { visible: !Prefs.clipboard && !!Bridge.clip; text: "开启"; prominent: true; onClicked: { Prefs.set("clipboard", true); input.forceActiveFocus() } }
                    }
                }
                Label { visible: area.count === 0; y: area.head; width: parent.width; height: 76; horizontalAlignment: Text.AlignHCenter; color: Theme.ink2; text: root.mode === "clip" ? (Prefs.clipboard ? "还没有记录" : "") : root.foundFor !== root.query.trim() && root.mode === "" ? "正在搜索…" : `没有找到“${root.query}”` }
                Scroll {
                    id: view
                    y: area.head; width: parent.width; height: parent.height - y
                    contentHeight: area.natural
                    Behavior on contentY { enabled: !view.moving && !Theme.still; NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                    // 选中底只有一块，随光标移动
                    Plate {
                        visible: area.count > 0 && !root.gridded
                        x: 10; width: 620; height: 44; radius: 13
                        y: 8 + root.cursor * 44
                        color: Theme.pick; colorEnd: Theme.pickEnd
                    }
                    Plate { visible: area.count > 0 && root.gridded; x: 20 + root.cursor % 6 * 100 + 3; y: 8 + Math.floor(root.cursor / 6) * 108 + 1; width: 94; height: 106; radius: 18; color: Theme.fill2 }
                    Repeater {
                        model: ScriptModel { values: root.results; objectProp: "key" }
                        Item {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool on: index === root.cursor
                            readonly property color ink: on && !root.gridded ? "white" : Theme.ink
                            x: root.gridded ? 20 + index % 6 * 100 : 10; y: 8 + (root.gridded ? Math.floor(index / 6) * 108 : index * 44)
                            width: root.gridded ? 100 : 620; height: root.gridded ? 108 : 44
                            AppIcon { visible: !!row.modelData.icon; icon: row.modelData.icon ?? ""; size: root.gridded ? 58 : row.modelData.kind === "file" ? 30 : 32; x: root.gridded ? 21 : 27 - width / 2; y: root.gridded ? 12 : 22 - height / 2 }
                            Plate { visible: !!row.modelData.symbol && !row.modelData.image; width: 30; height: 30; radius: 9; x: 12; y: 7; color: row.on ? "#33ffffff" : Theme.fill2; Symbol { name: row.modelData.symbol ?? ""; size: 18; color: row.on ? "white" : Theme.glyph; anchors.centerIn: parent } }
                            Image { visible: !!row.modelData.image; source: row.modelData.image ? "file://" + encodeURI(row.modelData.image) : ""; x: 12; y: 7; width: 30; height: 30; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(90, 90); asynchronous: true }
                            Label { visible: root.gridded; y: 78; width: 92; x: 4; text: row.modelData.text; size: 12; horizontalAlignment: Text.AlignHCenter }
                            Label { id: name; visible: !root.gridded; x: 54; y: 5; width: parent.width - x - Math.max(110, keyHint.implicitWidth + 28); height: 18; text: row.modelData.text; color: row.ink; weight: Font.Medium; size: row.modelData.kind === "calc" ? 15 : 13.5 }
                            Label { visible: !root.gridded; x: 54; y: 22; width: parent.width - x - Math.max(110, keyHint.implicitWidth + 28); height: 16; text: row.modelData.note ?? ""; size: 11.5; color: row.on ? "#c7ffffff" : Theme.ink2; elide: Text.ElideMiddle }
                            Label { id: keyHint; visible: !root.gridded; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } text: row.on ? (row.modelData.kind === "clip" ? "Shift+Enter 纯文本" : "Enter") : ""; size: 12; color: row.on ? "#c7ffffff" : Theme.ink3 }
                            Symbol { visible: row.modelData.kind === "clip" && !!row.modelData.item.pinned && !row.on; name: "pin-fill"; size: 12; color: Theme.ink3; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } }
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                property point last
                                onPositionChanged: e => { const p = mapToItem(null, e.x, e.y); if (last.x && (p.x !== last.x || p.y !== last.y)) root.cursor = row.index; last = p }
                                onClicked: e => { if (e.button === Qt.RightButton) root.more(row.index, row, e.x, e.y); else root.fire(row.index, false) }
                            }
                            Accessible.role: Accessible.ListItem; Accessible.name: row.modelData.text + "，" + (row.modelData.note ?? "")
                        }
                    }
                }
            }
        }
    }
}
