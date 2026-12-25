import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ui
import qs.core
import "../core/pinyin.js" as Pinyin
import "../core/text.js" as Text_
import "words.js" as Words

// 打开与存储面板。只把选定的位置交还应用，文件由应用自己读写；重名时默认不覆盖。
FloatingWindow {
    id: win
    required property var modelData
    readonly property var ask: modelData
    readonly property bool saving: ask.kind === "save"
    readonly property bool dirs: ask.kind === "folder" || ask.kind === "files"
    title: ask.window
    implicitWidth: 800; implicitHeight: saving ? 560 : 520
    minimumSize: Qt.size(620, 400)
    color: Theme.window
    readonly property bool active: stage.Window.active
    readonly property var self: ToplevelManager.toplevels.values.find(w => w.appId === "org.regulus.desk" && w.title === win.title) ?? null
    // 桥接收到确认才会等待选择结果，否则改用系统自带的对话框
    onSelfChanged: if (self) { Bridge.send("ask.shown", {id: ask.id}); Hyprland.refreshToplevels() }
    onVisibleChanged: if (!visible) cancel()
    Component.onDestruction: Menus.forget(win)
    readonly property var spot: Apps.peer(self)?.lastIpcObject?.at ?? null
    onSpotChanged: { const m = Hyprland.focusedMonitor; if (spot && m) Menus.anchorTo(win, spot[0] - m.x, spot[1] - m.y, m.name) }

    // —— 位置与内容 ——
    property var view: ({path: "", name: "", rows: [], chain: [], error: "", writable: true})
    property var past: []
    property var ahead: []
    property string move: ""
    property string slip: ""            // 手动输入的位置有误
    property bool hidden: false
    property int filter: ask.filter
    property var choices: ask.choices.reduce((o, c) => { o[c.id] = c.value; return o }, {})
    function list_(path, more) { slip = ""; Bridge.send("ask.list", Object.assign({id: ask.id, path: path, filter: filter, hidden: hidden}, more ?? {})) }
    function go(path) { move = ""; list_(path) }
    function back() { if (past.length) { move = "back"; list_(past[past.length - 1]) } }
    function forward() { if (ahead.length) { move = "forward"; list_(ahead[0]) } }
    function up() { if (view.chain.length > 1) go(view.chain[1].path) }
    function reload() { list_(view.path) }
    Component.onCompleted: { go(ask.folder); if (saving) { namer.text = ask.name; namer.mark() } else list.forceActiveFocus() }
    Connections {
        target: Asks
        function onListed(d) {
            if (d.id !== win.ask.id) return
            if (d.error && d.typed) { win.slip = d.error; return }
            const from = win.view.path, same = d.path === from
            if (!same && from) {
                if (win.move === "back") { win.ahead = [from, ...win.ahead]; win.past = win.past.slice(0, -1) }
                else if (win.move === "forward") { win.past = [...win.past, from]; win.ahead = win.ahead.slice(1) }
                else { win.past = [...win.past, from]; win.ahead = [] }
            }
            win.move = ""
            if (d.typed) { finder.text = ""; list.forceActiveFocus() }
            if (!same) { finder.text = ""; win.picked = []; win.cursor = win.pivot = -1; win.consent = {} }
            win.view = d
            if (!same) list.positionViewAtBeginning()
            // 返回上层时停在刚才所在的文件夹
            const at = win.rows.findIndex(r => d.pick ? r.name === d.pick : !same && r.path === from)
            if (at >= 0) win.take(at)
        }
        function onJudged(d) {
            if (d.id !== win.ask.id) return
            if (d.state === "name") { win.warn({text: d.text, detail: ""}); return }
            if (d.state === "exists") win.warn({text: d.text, detail: d.detail, buttons: [{text: "替换", danger: true, act: () => win.accept({replace: true})}, {text: "保留两者", tip: `存为“${d.spare}”`, act: () => win.accept({keep: true})}, {text: "取消", prominent: true}]})
            else if (d.state === "low") win.warn({text: d.text, detail: d.detail, buttons: [{text: "仍然存储", act: () => win.accept({low: true})}, {text: "取消", prominent: true}]})
            else win.warn({text: d.text, detail: d.detail})
        }
    }

    // —— 排序与筛选 ——
    property string order: "name"
    property bool down: false
    readonly property var rows: {
        const q = finder.text.trim().toLowerCase(), l = q && !/^[/~]/.test(q) ? view.rows.filter(r => hit(r.name, q)) : view.rows.slice()
        if (order !== "name") {
            const place = new Map(view.rows.map((r, i) => [r, i])), k = order
            l.sort((a, b) => { const x = a[k] ?? -1, y = b[k] ?? -1; return x < y ? -1 : x > y ? 1 : place.get(a) - place.get(b) })
        }
        return down ? l.reverse() : l
    }
    function hit(name, q) { const n = name.toLowerCase(); if (n.includes(q)) return true; if (!/^[a-z0-9 ]+$/.test(q)) return false; const p = Pinyin.of(name), s = q.replace(/ /g, ""); return p.full.includes(s) || p.head.includes(s) }
    function sortBy(k) { if (order === k) down = !down; else { order = k; down = k === "time" || k === "size" } }

    // —— 选择 ——
    property var picked: []
    property int cursor: -1
    property int pivot: -1
    onRowsChanged: cursor = rows.findIndex(r => r.path === picked[picked.length - 1])
    readonly property var chosen: rows.filter(r => picked.includes(r.path))
    function usable(r) { return r.folder || r.fit && !dirs }
    function take(i, mode) {
        const r = rows[i]
        if (!r || !saving && !usable(r)) return
        const many = ask.multiple && !saving
        if (many && mode === "toggle") { picked = picked.includes(r.path) ? picked.filter(p => p !== r.path) : [...picked, r.path]; pivot = i }
        else if (many && mode === "extend" && pivot >= 0) picked = rows.slice(Math.min(pivot, i), Math.max(pivot, i) + 1).filter(usable).map(x => x.path)
        else { picked = [r.path]; pivot = i }
        cursor = i
        if (saving && !r.folder) { namer.text = r.name; consent = {} }
        list.positionViewAtIndex(i, ListView.Contain)
    }
    function step(d, mode) {
        let i = cursor < 0 ? (d > 0 ? 0 : rows.length - 1) : cursor + d
        while (rows[i] && !saving && !usable(rows[i])) i += Math.sign(d)
        if (rows[i]) take(i, mode)
    }
    function open(i) { const r = rows[i]; if (!r) return; if (r.folder) go(r.path); else if (saving || usable(r)) { take(i); accept() } }
    // 输入文字时跳到名称相符的项目，支持拼音首字母
    property string typed: ""
    Timer { id: pause; interval: 900; onTriggered: win.typed = "" }
    function seek(text) {
        typed += text.toLowerCase(); pause.restart()
        const starts = r => { const p = Pinyin.of(r.name); return r.name.toLowerCase().startsWith(typed) || p.full.startsWith(typed) || p.head.startsWith(typed) }
        const i = rows.findIndex(r => (saving || usable(r)) && starts(r))
        if (i >= 0) take(i)
    }

    // —— 确认与取消 ——
    property var consent: ({})
    readonly property bool ready: saving ? namer.text.trim() !== "" : dirs || chosen.length > 0
    readonly property var one: chosen.length === 1 ? chosen[0] : null
    // 回车进入列表中选定的文件夹。存储按钮始终存到当前显示的位置
    function enter() { if (saving && one?.folder && list.activeFocus) go(one.path); else accept() }
    function accept(more) {
        if (one?.folder && ask.kind === "open") { go(one.path); return }
        if (!ready) return
        if (more) consent = Object.assign({}, consent, more)
        const paths = dirs ? [one?.path ?? view.path] : saving ? [] : chosen.filter(r => !r.folder).map(r => r.path)
        Bridge.send("ask.done", Object.assign({id: ask.id, folder: view.path, name: namer.text, paths: paths, filter: filter, choices: choices}, consent))
    }
    function cancel() { Bridge.send("ask.cancel", {id: ask.id}) }
    function peek() { const r = rows[cursor]; if (r && !r.folder) Bridge.send("ask.peek", {id: ask.id, path: r.path}) }
    function warn(d) { sheet.back = stage.Window.activeFocusItem; sheet.data_ = Object.assign({buttons: [{text: "好", prominent: true}]}, d); Qt.callLater(sheet.settle) }
    function compose() { warn({icon: "folder", text: "新建文件夹", detail: `位置：${view.name}`, input: "未命名文件夹", buttons: [{text: "取消"}, {text: "创建", prominent: true, act: name => Bridge.send("ask.folder", {id: ask.id, path: view.path, name: name})}]}) }

    FocusScope {
        id: stage
        anchors.fill: parent
        focus: true
        HoverHandler {
            property real stamp: 0
            onPointChanged: { const now = Date.now(); if (hovered && now - stamp > 400) { stamp = now; Hyprland.refreshToplevels() } }
        }
        Keys.onPressed: e => {
            const mod = e.modifiers & (Qt.ControlModifier | Qt.MetaModifier), alt = e.modifiers & Qt.AltModifier, shift = e.modifiers & Qt.ShiftModifier
            const wide = shift ? "extend" : "", enter = e.key === Qt.Key_Return || e.key === Qt.Key_Enter
            e.accepted = true
            if (e.key === Qt.Key_Escape) { if (finder.text) { finder.text = ""; list.forceActiveFocus() } else win.cancel() }
            // 搜索后先选中第一项，再按一次才打开
            else if (enter && finder.input.activeFocus && finder.text && !win.chosen.length) { list.forceActiveFocus(); win.step(1) }
            else if (enter) win.enter()
            else if ((mod || alt) && e.key === Qt.Key_Up) win.up()
            else if ((mod || alt) && e.key === Qt.Key_Down) win.open(win.cursor)
            else if (alt && e.key === Qt.Key_Left || mod && e.key === Qt.Key_BracketLeft) win.back()
            else if (alt && e.key === Qt.Key_Right || mod && e.key === Qt.Key_BracketRight) win.forward()
            else if (mod && shift && e.key === Qt.Key_N) win.compose()
            else if (mod && (e.key === Qt.Key_H || shift && (e.key === Qt.Key_Period || e.key === Qt.Key_Greater))) { win.hidden = !win.hidden; win.reload() }
            else if (mod && e.key === Qt.Key_F) finder.input.forceActiveFocus()
            else if (mod && e.key === Qt.Key_L) { finder.text = win.view.path === "/" ? "/" : win.view.path + "/"; finder.input.forceActiveFocus() }
            else if (mod && e.key === Qt.Key_W) win.cancel()
            else if (mod && e.key === Qt.Key_A && win.ask.multiple) win.picked = win.rows.filter(win.usable).filter(r => !r.folder || win.dirs).map(r => r.path)
            else if (e.key === Qt.Key_Down) { list.forceActiveFocus(); win.step(1, wide) }
            else if (e.key === Qt.Key_Up) { list.forceActiveFocus(); win.step(-1, wide) }
            else if (!list.activeFocus) e.accepted = false
            else if (e.key === Qt.Key_PageDown) win.step(Math.min(12, win.rows.length - 1 - win.cursor), wide)
            else if (e.key === Qt.Key_PageUp) win.step(-Math.min(12, win.cursor), wide)
            else if (e.key === Qt.Key_Home) win.take(0)
            else if (e.key === Qt.Key_End) win.take(win.rows.length - 1)
            else if (e.key === Qt.Key_Backspace) win.up()
            else if (e.key === Qt.Key_Space && !win.typed) win.peek()
            else if (!mod && !alt && (e.text === "/" || e.text === "~")) { finder.text = e.text; finder.input.forceActiveFocus() }
            else if (!mod && !alt && e.text && e.text >= " ") win.seek(e.text)
            else e.accepted = false
            if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) Menus.byKeys = true
        }

        // —— 边栏 ——
        Item {
            id: side
            width: 180; height: parent.height
            Rectangle { anchors.fill: parent; color: Theme.sidebar }
            Rectangle { x: parent.width; width: 1; height: parent.height; color: Theme.hair; opacity: .6 }
            DragHandler { target: null; onActiveChanged: if (active) win.startSystemMove() }
            Scroll {
                y: 18; width: parent.width; height: parent.height - y
                contentHeight: places.implicitHeight
                Column {
                    id: places
                    width: parent.width
                    Repeater {
                        model: win.ask.places
                        Item {
                            id: place
                            required property var modelData
                            required property int index
                            readonly property bool lead: index === 0 || win.ask.places[index - 1].group !== modelData.group
                            readonly property bool on: win.view.path === modelData.path
                            width: 180; height: 30 + (lead ? (index ? 34 : 24) : 0)
                            Label { visible: place.lead; x: 18; y: place.index ? 12 : 2; height: 20; text: place.modelData.group === "disk" ? "位置" : "个人收藏"; size: 11; weight: Font.DemiBold; color: Theme.ink2 }
                            Item {
                                x: 10; y: parent.height - 30; width: 160; height: 30
                                Plate { anchors.fill: parent; radius: 9; color: place.on || press.pressed ? Theme.fill2 : near.hovered ? Theme.fill : "transparent" }
                                Symbol { x: 8; name: place.modelData.symbol; size: 17; color: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
                                Label { x: 33; width: 120; height: 30; text: place.modelData.name; color: place.on ? Theme.accent : Theme.ink }
                                HoverHandler { id: near }
                                TapHandler { id: press; onTapped: { win.go(place.modelData.path); if (!win.saving) list.forceActiveFocus() } }
                            }
                            Accessible.role: Accessible.Button; Accessible.name: modelData.name
                        }
                    }
                }
            }
        }

        Item {
            id: body
            x: side.width + 12; width: parent.width - x - 12; height: parent.height

            // —— 名称 ——
            Item {
                id: naming
                visible: win.saving
                width: parent.width; height: visible ? 52 : 0
                DragHandler { target: null; onActiveChanged: if (active) win.startSystemMove() }
                Row {
                    anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: 3 }
                    spacing: 8
                    Label { text: "存储为："; height: 28 }
                    Field {
                        id: namer
                        width: 300; clearable: false
                        // 扩展名不在首次选中范围内，直接输入即可改名
                        function mark() { const dot = text.lastIndexOf("."); input.forceActiveFocus(); input.select(0, dot > 0 ? dot : text.length) }
                        onTextChanged: if (input.activeFocus) win.consent = {}
                    }
                }
            }

            // —— 工具栏 ——
            Item {
                id: bar
                y: naming.height; width: parent.width; height: 52; z: 2
                DragHandler { target: null; onActiveChanged: if (active) win.startSystemMove() }
                component Capsule: Plate { radius: height / 2; smoothing: 0; color: Theme.capsule; border: Theme.dark ? "#2bffffff" : "#0d000000"; borderWidth: .7; shadow: Theme.dark ? .16 : .11; shadowSize: 11; shadowY: 3 }
                Item {
                    x: 0; y: 8; width: 73; height: 36
                    Capsule { anchors.fill: parent }
                    Rectangle { x: 36; y: 9; width: 1; height: 18; color: Theme.hair }
                    Repeater {
                        model: [{glyph: "left", on: win.past.length > 0, name: "后退", act: () => win.back()}, {glyph: "right", on: win.ahead.length > 0, name: "前进", act: () => win.forward()}]
                        Item {
                            required property var modelData
                            required property int index
                            x: index * 36.5; width: 36.5; height: 36
                            Symbol { name: modelData.glyph; size: 17; weight: 1.15; color: modelData.on ? Theme.glyph : Theme.ink3; anchors.centerIn: parent; anchors.horizontalCenterOffset: index ? -2 : 2 }
                            TapHandler { enabled: modelData.on; onTapped: modelData.act() }
                            Accessible.role: Accessible.Button; Accessible.name: modelData.name
                        }
                    }
                }
                Item {
                    id: where
                    height: 36; y: 8; width: Math.min(240, title_.implicitWidth + 66)
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.horizontalCenterOffset: -38
                    activeFocusOnTab: true
                    Capsule { anchors.fill: parent }
                    Plate { anchors.fill: parent; radius: 18; smoothing: 0; color: Theme.fill; visible: over.hovered || pull.pressed }
                    Ring { radius: 18; smoothing: 0; shown: where.activeFocus }
                    AppIcon { x: 13; icon: "folder"; size: 18; anchors.verticalCenter: parent.verticalCenter }
                    Label { id: title_; x: 38; width: parent.width - 62; height: 36; text: win.view.name; weight: Font.DemiBold }
                    Symbol { name: "updown"; size: 12; color: Theme.ink2; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } }
                    HoverHandler { id: over }
                    TapHandler { id: pull; onTapped: where.open() }
                    function open() { Menus.open(where, win.view.chain.map((c, i) => ({text: c.name, icon: "folder", checked: i === 0, action: () => win.go(c.path)})), {over: 0}) }
                    Keys.onSpacePressed: open()
                    Accessible.role: Accessible.ComboBox; Accessible.name: "位置 " + win.view.name
                }
                Field {
                    id: finder
                    y: 11; width: 150; height: 30; capsule: true; symbol: "search"; hint: "搜索"
                    anchors.right: parent.right
                    readonly property bool path: /^[/~]/.test(text)
                    onTextChanged: win.slip = ""
                    Keys.onPressed: e => { if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && finder.path) { win.move = ""; win.list_(finder.text.trim(), {typed: true}); e.accepted = true } }
                    Plate {
                        visible: !!win.slip; z: 5
                        anchors { top: parent.bottom; topMargin: 4; right: parent.right }
                        width: slip_.implicitWidth + 22; height: 26; radius: 9
                        color: Theme.dark ? "#3a3b40" : "#ffffff"; border: Theme.dark ? "#33ffffff" : "#1a000000"; borderWidth: .7; shadow: .18; shadowSize: 12; shadowY: 3
                        Label { id: slip_; anchors.centerIn: parent; text: win.slip; size: 12; color: Theme.red }
                    }
                }
            }

            // —— 列表 ——
            readonly property var spans: [width - 310, 128, 74, 108]
            Item {
                id: head
                y: bar.y + 52; width: parent.width; height: 24
                Repeater {
                    model: [{text: "名称", key: "name"}, {text: "修改日期", key: "time"}, {text: "大小", key: "size"}, {text: "种类", key: "type"}]
                    Item {
                        required property var modelData
                        required property int index
                        x: { let x = 0; for (let i = 0; i < index; i++) x += body.spans[i]; return x }
                        width: body.spans[index]; height: 24
                        Rectangle { visible: index > 0; y: 5; width: 1; height: 14; color: Theme.hair }
                        Label { x: index ? 9 : 12; width: parent.width - 26; height: 24; text: modelData.text; size: 11; weight: win.order === modelData.key ? Font.DemiBold : Font.Medium; color: win.order === modelData.key ? Theme.ink : Theme.ink2; horizontalAlignment: modelData.key === "size" ? Text.AlignRight : Text.AlignLeft }
                        Symbol { visible: win.order === modelData.key; name: win.down ? "down" : "up"; size: 9; weight: 1.5; color: Theme.ink2; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter } }
                        TapHandler { onTapped: win.sortBy(modelData.key) }
                        Accessible.role: Accessible.Button; Accessible.name: "按" + modelData.text + "排序"
                    }
                }
                Hair { y: 24; width: parent.width }
            }
            ListView {
                id: list
                y: head.y + 26; width: parent.width; height: foot.y - y
                clip: true; boundsBehavior: Flickable.StopAtBounds
                model: win.rows.length; keyNavigationEnabled: false
                topMargin: 2; bottomMargin: 6
                activeFocusOnTab: true
                delegate: Item {
                    id: row
                    required property int index
                    readonly property var item: win.rows[index] ?? null
                    readonly property bool on: !!item && win.picked.includes(item.path)
                    readonly property bool lit: on && win.active && (list.activeFocus || !win.saving)
                    readonly property bool dim: !item || !item.fit || !item.folder && (win.saving || win.dirs)
                    readonly property color ink: lit ? "white" : dim && !on ? Theme.ink3 : Theme.ink
                    readonly property color ink2: lit ? "#d9ffffff" : dim && !on ? Theme.ink3 : Theme.ink2
                    width: list.width; height: 26
                    Plate { anchors.fill: parent; radius: 7; color: row.lit ? Theme.pick : row.on ? Theme.fill2 : row.index % 2 ? (Theme.dark ? "#0dffffff" : "#09000000") : "transparent"; colorEnd: row.lit ? Theme.pickEnd : color }
                    AppIcon { x: 11; icon: Desk.fileIcon(row.item?.kind); size: 17; opacity: row.dim && !row.on ? .5 : 1; anchors.verticalCenter: parent.verticalCenter }
                    Label { x: 36; width: body.spans[0] - 46; height: 26; text: row.item?.name ?? ""; color: row.ink; elide: Text.ElideMiddle }
                    Label { x: body.spans[0] + 9; width: body.spans[1] - 12; height: 26; text: row.item ? Text_.time(row.item.time) : ""; size: 12; color: row.ink2; digits: true }
                    Label { x: body.spans[0] + body.spans[1]; width: body.spans[2] - 17; height: 26; text: row.item ? Text_.size(row.item.size) : ""; size: 12; color: row.ink2; digits: true; horizontalAlignment: Text.AlignRight }
                    Label { x: body.spans[0] + body.spans[1] + body.spans[2] + 9; width: body.spans[3] - 14; height: 26; text: row.item?.type ?? ""; size: 12; color: row.ink2 }
                    TapHandler {
                        acceptedModifiers: Qt.KeyboardModifierMask
                        onTapped: (event, button) => { list.forceActiveFocus(); const m = point.modifiers; win.take(row.index, m & Qt.ShiftModifier ? "extend" : m & (Qt.ControlModifier | Qt.MetaModifier) ? "toggle" : "") }
                        onDoubleTapped: win.open(row.index)
                    }
                    Accessible.role: Accessible.ListItem; Accessible.name: item?.name ?? ""
                }
            }
            Bar { view: list; anchors.topMargin: 0; transform: Translate { y: list.y } }
            Column {
                visible: !win.rows.length && !!win.view.path
                anchors.horizontalCenter: parent.horizontalCenter
                y: list.y + list.height * .4 - height / 2
                spacing: 8
                Symbol { name: win.view.error ? "lock" : finder.text ? "search" : "folder"; size: 30; color: Theme.ink3; anchors.horizontalCenter: parent.horizontalCenter }
                Label { text: win.view.error || (finder.text && !finder.path ? "没有匹配的项目" : "文件夹是空的"); color: Theme.ink2; anchors.horizontalCenter: parent.horizontalCenter }
            }

            // —— 格式与应用附加的选项 ——
            Item {
                id: foot
                readonly property bool extra: win.ask.filters.length > 1 || win.ask.choices.length > 0
                y: parent.height - height; width: parent.width; height: 54 + (extra ? 38 : 0)
                Hair { width: parent.width }
                DragHandler { target: null; onActiveChanged: if (active) win.startSystemMove() }
                Row {
                    visible: foot.extra
                    y: 9; height: 28; spacing: 20
                    anchors.horizontalCenter: parent.horizontalCenter
                    Row {
                        visible: win.ask.filters.length > 1
                        spacing: 2; height: 28
                        Label { height: 28; text: win.saving ? "文件格式：" : "显示："; color: Theme.ink2 }
                        Select {
                            anchors.verticalCenter: parent.verticalCenter
                            model: win.ask.filters.map((f, i) => ({text: Words.of(f), value: i})); value: win.filter
                            onPicked: v => { win.filter = v; win.picked = []; win.reload() }
                        }
                    }
                    Repeater {
                        model: win.ask.choices
                        Row {
                            id: choice
                            required property var modelData
                            readonly property bool flag: !modelData.options.length
                            spacing: flag ? 8 : 2; height: 28
                            Label { height: 28; text: Words.of(choice.modelData.label) + (choice.flag ? "" : "："); color: Theme.ink2 }
                            Select { visible: !choice.flag; anchors.verticalCenter: parent.verticalCenter; model: choice.modelData.options.map(o => ({text: Words.of(o.text), value: o.value})); value: win.choices[choice.modelData.id]; onPicked: v => win.choices = Object.assign({}, win.choices, {[choice.modelData.id]: v}) }
                            Toggle { visible: choice.flag; anchors.verticalCenter: parent.verticalCenter; checked: win.choices[choice.modelData.id] === "true"; onToggled: v => win.choices = Object.assign({}, win.choices, {[choice.modelData.id]: v ? "true" : "false"}) }
                        }
                    }
                }
                Item {
                    y: parent.height - 54; width: parent.width; height: 54
                    Button { visible: win.saving || win.dirs; text: "新建文件夹"; capsule: true; implicitHeight: 28; enabled: win.view.writable; anchors.verticalCenter: parent.verticalCenter; onClicked: win.compose() }
                    Row {
                        visible: (win.saving || win.dirs) && !win.view.writable && !win.view.error && !!win.view.path
                        x: 116; spacing: 5; anchors.verticalCenter: parent.verticalCenter
                        Symbol { name: "lock"; size: 13; color: Theme.ink2; anchors.verticalCenter: parent.verticalCenter }
                        Label { text: "只读文件夹"; size: 12; color: Theme.ink2 }
                    }
                    Row {
                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                        spacing: 10
                        Label { visible: win.picked.length > 1; height: 28; text: `已选 ${win.picked.length} 项`; color: Theme.ink2 }
                        Button { text: "取消"; capsule: true; implicitHeight: 28; width: Math.max(76, implicitWidth); onClicked: win.cancel() }
                        Button { text: Words.of(win.ask.label || Asks.names[win.ask.kind].substring(0, 2)); capsule: true; prominent: true; implicitHeight: 28; width: Math.max(76, implicitWidth); enabled: win.ready; onClicked: win.accept() }
                    }
                }
            }
        }

        // —— 面板内的提示 ——
        FocusScope {
            id: sheet
            property var data_: null
            property var last: ({text: "", detail: "", buttons: []})
            property Item back: null
            onData_Changed: if (data_) last = data_
            function settle() { if (!data_) return; if (last.input) { blank.text = last.input; blank.input.forceActiveFocus(); blank.input.selectAll() } else forceActiveFocus() }
            function close(b) { data_ = null; const f = back; back = null; if (f) f.forceActiveFocus(); if (b?.act) b.act(blank.text) }
            anchors.fill: parent; z: 20
            visible: opacity > 0
            enabled: !!data_
            opacity: data_ ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fade } }
            Rectangle { anchors.fill: parent; color: "#000000"; opacity: Theme.dark ? .32 : .16 }
            MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: e => e.accepted = true }
            Plate {
                width: 316; height: words_.implicitHeight + 38
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height * .42 - height / 2
                radius: 24
                color: Theme.dark ? "#2f3034" : "#fbfbfc"; border: Theme.dark ? "#33ffffff" : "#14000000"; borderWidth: .7
                shadow: .3; shadowSize: 40; shadowY: 12
                scale: Theme.still ? 1 : 1.05 - .05 * sheet.opacity
                Column {
                    id: words_
                    x: 18; y: 20; width: parent.width - 36
                    AppIcon { icon: sheet.last.icon ?? Apps.info(win.ask.owner)?.icon ?? "org.gnome.Nautilus"; size: 48 }
                    Item { width: 1; height: 12 }
                    Label { width: parent.width; text: sheet.last.text; size: 13.5; weight: Font.Bold; wrapMode: Text.Wrap; maximumLineCount: 3 }
                    Item { width: 1; height: 5; visible: !!sheet.last.detail }
                    Label { visible: !!sheet.last.detail; width: parent.width; text: sheet.last.detail ?? ""; size: 11.5; wrapMode: Text.Wrap; maximumLineCount: 5; lineHeight: 1.18 }
                    Item { width: 1; height: 12; visible: blank.visible }
                    Field { id: blank; visible: !!sheet.last.input; width: parent.width; clearable: false }
                    Item { width: 1; height: 18 }
                    Row {
                        spacing: 8
                        Repeater {
                            id: options
                            model: sheet.last.buttons
                            Button {
                                required property var modelData
                                required property int index
                                width: (words_.width - 8 * (options.count - 1)) / options.count
                                capsule: true; text: modelData.text; prominent: !!modelData.prominent; danger: !!modelData.danger
                                focus: index === options.count - 1
                                onClicked: sheet.close(modelData)
                            }
                        }
                    }
                }
            }
            Keys.onPressed: e => {
                e.accepted = true
                if (e.key === Qt.Key_Escape) close(null)
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) close(last.buttons.find(b => b.prominent))
                else if (e.key === Qt.Key_Left || e.key === Qt.Key_Right) { const i = [...Array(options.count).keys()].findIndex(n => options.itemAt(n).activeFocus), to = options.itemAt(Math.max(0, Math.min(options.count - 1, i + (e.key === Qt.Key_Left ? -1 : 1)))); Menus.byKeys = true; if (to && !blank.input.activeFocus) to.forceActiveFocus() }
                else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) { Menus.byKeys = true; e.accepted = false }
            }
        }
    }
}
