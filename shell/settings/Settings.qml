import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ui
import qs.core
import "index.js" as Index

// 系统设置。左侧内缩边栏，右侧为当前页面；标题栏下方的内容滚过时渐隐。
FloatingWindow {
    id: win
    title: "系统设置"
    implicitWidth: 723; implicitHeight: 625
    minimumSize: Qt.size(680, 420)
    color: Theme.window
    readonly property bool active: stage.Window.active
    readonly property var self: ToplevelManager.toplevels.values.find(w => w.appId === "org.regulus.desk" && w.title === win.title) ?? null
    onVisibleChanged: if (!visible) Desk.settingsOpen = false
    Component.onDestruction: Menus.forget(win)

    // 弹出菜单需要窗口在屏幕上的位置
    readonly property var spot: Apps.peer(self)?.lastIpcObject?.at ?? null
    onSpotChanged: { const m = Hyprland.focusedMonitor; if (spot && m) Menus.anchorTo(win, spot[0] - m.x, spot[1] - m.y, m.name) }
    onSelfChanged: Hyprland.refreshToplevels()

    // —— 页面与历史 ——
    property var past: []
    property var ahead: []
    property string page: ""
    readonly property var info: Index.pages.find(p => p.id === page) ?? Index.pages[0]
    function open(id, quiet) {
        if (!Index.pages.some(p => p.id === id)) id = "appearance"
        if (id === page) return
        if (page && !quiet) { past = [...past, page]; ahead = [] }
        page = id; Desk.settingsPage = id
        Qt.callLater(list.show)
    }
    function back() { if (!past.length) return; ahead = [page, ...ahead]; const to = past[past.length - 1]; past = past.slice(0, -1); open(to, true) }
    function forward() { if (!ahead.length) return; past = [...past, page]; const to = ahead[0]; ahead = ahead.slice(1); open(to, true) }
    Component.onCompleted: open(Desk.settingsPage || "appearance", true)
    Connections { target: Desk; function onSettingsAsked() { win.open(Desk.settingsPage); if (win.self) Apps.focus(win.self) } }

    FocusScope {
        id: stage
        anchors.fill: parent
        focus: true
        // 合成器不通知浮动窗口的移动，指针活动时顺带刷新位置，弹出菜单才能对准控件
        HoverHandler {
            property real stamp: 0
            function renew() { const now = Date.now(); if (now - stamp > 400) { stamp = now; Hyprland.refreshToplevels() } }
            onHoveredChanged: { stamp = 0; if (hovered) renew() }
            onPointChanged: if (hovered) renew()
        }
        Keys.onPressed: e => {
            const mod = e.modifiers & (Qt.ControlModifier | Qt.MetaModifier)
            e.accepted = true
            if (mod && e.key === Qt.Key_F) search.input.forceActiveFocus()
            else if (mod && e.key === Qt.Key_W) win.visible = false
            else if (mod && e.key === Qt.Key_BracketLeft || e.modifiers & Qt.AltModifier && e.key === Qt.Key_Left) win.back()
            else if (mod && e.key === Qt.Key_BracketRight || e.modifiers & Qt.AltModifier && e.key === Qt.Key_Right) win.forward()
            else if (e.key === Qt.Key_Escape && search.text) search.text = ""
            else e.accepted = false
            Menus.byKeys = e.key === Qt.Key_Tab || Menus.byKeys
        }

        // —— 内容 ——
        Item {
            id: body
            x: side.x + side.width; width: parent.width - x; height: parent.height
            Loader { id: loader; anchors.fill: parent; source: win.page ? win.info.file + ".qml" : ""; onLoaded: { rise.restart(); if (win.mark) { Desk.settingsMark(win.mark); win.mark = "" } } }
            NumberAnimation { id: rise; target: loader; property: "opacity"; from: .2; to: 1; duration: Theme.quick }
            // 下缘渐隐，内容不会在圆角处被生硬切断
            Rectangle {
                width: parent.width; height: 26; y: parent.height - height
                gradient: Gradient { GradientStop { position: 0; color: Theme.veil(Theme.window, 0) } GradientStop { position: 1; color: Theme.window } }
                visible: !!loader.item && loader.item.contentY < loader.item.contentHeight - loader.item.height - 1
            }
            // 标题栏下的渐隐
            Rectangle {
                width: parent.width; height: 58
                gradient: Gradient { GradientStop { position: 0; color: Theme.window } GradientStop { position: .72; color: Theme.veil(Theme.window, .93) } GradientStop { position: 1; color: Theme.veil(Theme.window, 0) } }
                visible: (loader.item?.contentY ?? 0) > 1
            }
            Item {
                width: parent.width; height: 52
                DragHandler { target: null; onActiveChanged: if (active) win.startSystemMove() }
                TapHandler { acceptedButtons: Qt.LeftButton; onDoubleTapped: if (win.self) Desk.zoomWindow(win.self) }
                Item {
                    x: 8; y: 8; width: 73; height: 36
                    Plate { anchors.fill: parent; radius: 18; smoothing: 0; color: Theme.capsule; border: Theme.dark ? "#2bffffff" : "#0d000000"; borderWidth: .7; shadow: Theme.dark ? .16 : .11; shadowSize: 11; shadowY: 3 }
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
                Label { x: 94; height: 52; width: lights.x - 104; text: win.info.text; size: 15; weight: Font.Bold; opacity: win.active ? 1 : .55 }
                Lights { id: lights; x: parent.width - width - 19; y: 19; active: win.active; onClosed: win.visible = false; onMinimized: if (win.self) Apps.minimize(win.self); onZoomed: if (win.self) Desk.zoomWindow(win.self) }
            }
        }

        // —— 边栏 ——
        Item {
            id: side
            width: 215; height: parent.height
            Rectangle { anchors.fill: parent; color: Theme.sidebar }
            Rectangle { x: parent.width; width: 1; height: parent.height; color: Theme.hair; opacity: .6 }
            Item { width: parent.width; height: 52; DragHandler { target: null; onActiveChanged: if (active) win.startSystemMove() } }
            Field {
                id: search
                x: 10; y: 12; width: 195; height: 28; capsule: true; symbol: "search"; hint: "搜索"
                input.Keys.onDownPressed: list.pick(1)
                input.Keys.onUpPressed: list.pick(-1)
                input.Keys.onReturnPressed: list.enter()
                onTextChanged: list.cursor = 0
            }
            Scroll {
                id: list
                property int cursor: 0
                readonly property var hits: search.text.trim() ? Index.find(search.text.trim()) : []
                y: 52; width: parent.width; height: parent.height - y
                contentHeight: pages.implicitHeight + 14
                // 保证当前页面在边栏中可见
                function show() { for (const c of pages.children) if (c.modelData?.id === win.page) list.reveal(c.y, c.height + 8) }
                function pick(d) { cursor = Math.max(0, Math.min(hits.length - 1, cursor + d)) }
                function enter() { const h = hits[cursor]; if (h) win.jump(h) }
                Column {
                    id: pages
                    width: parent.width
                    // 本机账户
                    Item {
                        visible: !search.text; width: parent.width; height: 52
                        Plate { x: 10; width: 195; height: 48; radius: 9; color: win.page === "about" ? Theme.select : "transparent" }
                        Item {
                            x: 16; y: 5; width: 38; height: 38
                            Plate { anchors.fill: parent; radius: 19; smoothing: 0; color: "#a9b1bd"; colorEnd: "#7d8694" }
                            Symbol { visible: !face.shown; name: "person"; size: 24; color: "white"; anchors.centerIn: parent }
                            Face { id: face; anchors.fill: parent }
                        }
                        Label { x: 62; y: 8; width: 140; height: 17; text: Quickshell.env("USER") || "本机用户"; weight: Font.DemiBold; color: win.page === "about" ? "white" : Theme.ink }
                        Label { x: 62; y: 25; width: 140; height: 15; text: "关于本机"; size: 11; color: win.page === "about" ? "#ccffffff" : Theme.ink2 }
                        TapHandler { onTapped: win.open("about") }
                        Accessible.role: Accessible.Button; Accessible.name: "关于本机"
                    }
                    Repeater {
                        model: search.text.trim() ? [] : Index.pages.filter(p => p.id !== "about")
                        Item {
                            id: line
                            required property var modelData
                            readonly property bool on: win.page === modelData.id
                            width: 215; height: 32 + (modelData.gap ? 13 : 0)
                            Item {
                                x: 10; y: line.modelData.gap ? 13 : 0; width: 195; height: 32
                                Plate { anchors.fill: parent; radius: 9; color: line.on ? Theme.select : press.pressed ? Theme.fill2 : "transparent" }
                                Badge { x: 6; symbol: line.modelData.symbol; tint: line.modelData.tint; anchors.verticalCenter: parent.verticalCenter }
                                Label { x: 34; width: 156; height: parent.height; text: line.modelData.text; color: line.on ? "white" : Theme.ink }
                                TapHandler { id: press; onTapped: win.open(line.modelData.id) }
                            }
                            Accessible.role: Accessible.Button; Accessible.name: modelData.text
                        }
                    }
                    Repeater {
                        model: list.hits
                        Item {
                            id: hit
                            required property var modelData
                            required property int index
                            readonly property bool on: index === list.cursor
                            width: 215; height: 42
                            Plate { x: 10; width: 195; height: 40; radius: 9; color: hit.on ? Theme.select : near.hovered ? Theme.fill : "transparent" }
                            Badge { x: 16; symbol: hit.modelData.page.symbol; tint: hit.modelData.page.tint; y: 10 }
                            Label { x: 44; y: 4; width: 154; height: 17; text: hit.modelData.text; color: hit.on ? "white" : Theme.ink }
                            Label { x: 44; y: 20; width: 154; height: 15; text: hit.modelData.page.text; size: 11; color: hit.on ? "#ccffffff" : Theme.ink2 }
                            HoverHandler { id: near }
                            TapHandler { onTapped: win.jump(hit.modelData) }
                        }
                    }
                    Label { visible: !!search.text.trim() && !list.hits.length; x: 16; width: 180; height: 40; text: "没有找到相关设置"; color: Theme.ink2 }
                }
            }
        }
    }
    property string mark: ""
    function jump(h) {
        if (!h.key) { open(h.page.id); return }
        if (page === h.page.id) Desk.settingsMark(h.key); else { mark = h.key; open(h.page.id) }
    }
}
