import QtQuick

// 一级菜单面板。子菜单由同类型递归展开。
Item {
    id: root
    property var items: []
    property var place: ({})
    property Item area                  // 可用区域
    property bool shown: false
    property bool over: false           // 打开时下方是同一窗口的其他内容
    property MenuPanel upper: null
    property int current: -1
    property int opened: -1             // 展开的子菜单序号
    property real topLimit: 34
    signal chosen(var item)
    signal leave

    readonly property bool checks: items.some(i => i.checked !== undefined)
    readonly property bool icons: items.some(i => i.symbol || i.icon)
    readonly property real wide: { let w = place.minWidth ?? 0; for (let i = 0; i < rows.count; i++) w = Math.max(w, rows.itemAt(i)?.implicitWidth ?? 0); return Math.min(460, Math.max(120, Math.ceil(w))) }
    width: wide
    height: Math.min(column.implicitHeight + 10, area.height - topLimit - 8)
    readonly property bool flip: place.mode === "side" && place.right + width - 6 > area.width - 6
    x: {
        const W = area.width - 6
        if (place.mode === "side") return flip ? Math.max(6, place.x - width + 6) : place.right - 6
        if (place.mode === "over") return Math.max(6, Math.min(W - width, place.alignRight ? place.right - width + 4 : place.x - 12))
        if (place.mode === "above") return Math.max(6, Math.min(W - width, (place.x + place.right) / 2 - width / 2))
        if (place.mode === "point") return place.x + width > W ? Math.max(6, place.x - width) : place.x
        return Math.max(6, Math.min(W - width, place.alignRight ? place.right - width : place.x))
    }
    y: {
        const H = area.height - 8
        if (place.mode === "side") return Math.max(topLimit, Math.min(H - height, place.y - 5))
        if (place.mode === "over") { const r = rows.itemAt(place.index); return Math.max(topLimit, Math.min(H - height, (place.y + place.bottom) / 2 - (r ? r.y + r.height / 2 : 12) - 5)) }
        if (place.mode === "above") return Math.max(topLimit, place.y - height - 10)
        if (place.mode === "point") return place.y + height > H ? Math.max(topLimit, place.y - height > topLimit ? place.y - height : H - height) : place.y
        return Math.max(topLimit - 4, Math.min(H - height, place.bottom + (place.gap ?? 3)))
    }
    transformOrigin: place.mode === "above" ? Item.Bottom : place.mode === "side" ? (flip ? Item.TopRight : Item.TopLeft) : place.alignRight ? Item.TopRight : place.mode === "over" ? Item.Center : y < place.y - 4 ? Item.BottomLeft : Item.TopLeft
    opacity: shown ? 1 : 0
    scale: shown || Theme.still ? 1 : .965
    readonly property int pace: place.mode === "side" ? 90 : 130
    Behavior on opacity { NumberAnimation { duration: root.shown ? root.pace : 60; easing.type: Easing.OutCubic } }
    Behavior on scale { enabled: root.shown; NumberAnimation { duration: root.pace; easing.type: Easing.OutCubic } }
    Component.onCompleted: { shown = true; if (place.mode === "over") current = place.index ?? -1 }
    Accessible.role: Accessible.PopupMenu

    function usable(i) { const m = items[i]; return !!m && !m.line && !m.header && m.enabled !== false }
    function move(step) {
        let i = current
        for (let n = 0; n < items.length; n++) {
            i = (i + step + items.length) % items.length
            if (i < 0) i = items.length - 1
            if (usable(i)) { current = i; reveal(); return }
        }
    }
    function reveal() { const r = rows.itemAt(current); if (r) scroll.reveal(r.y, r.height) }
    function expand(i) { opened = i >= 0 && items[i]?.items?.length && usable(i) ? i : -1 }
    function deepest() { return sub.item && opened >= 0 ? sub.item.deepest() : root }
    function trigger(i) {
        if (!usable(i)) return
        if (items[i].items?.length) { expand(i); if (sub.item) sub.item.move(1); return }
        flash.item = i; flash.restart()
    }
    function hit(gx, gy) {
        if (sub.item && opened >= 0 && sub.item.hit(gx, gy)) return true
        const p = root.mapFromItem(area, gx, gy)
        if (p.x < 0 || p.y < 0 || p.x > width || p.y > height) return false
        for (let i = 0; i < rows.count; i++) { const r = rows.itemAt(i), q = p.y - 5 + scroll.contentY; if (q >= r.y && q < r.y + r.height) { point(i); return true } }
        return true
    }
    function point(i) {
        current = usable(i) ? i : -1
        if (opened >= 0 && opened !== i) later.restart()
        else if (usable(i) && items[i].items?.length) { soon.index = i; soon.restart() }
    }
    Timer { id: soon; property int index; interval: 130; onTriggered: if (root.current === index) root.expand(index) }
    Timer { id: later; interval: 190; onTriggered: if (root.current !== root.opened && !(sub.item && sub.item.current >= 0)) root.expand(root.current) }
    SequentialAnimation {
        id: flash
        property int item: -1
        property bool off: false
        PropertyAction { target: flash; property: "off"; value: true }
        PauseAnimation { duration: Theme.still ? 0 : 55 }
        PropertyAction { target: flash; property: "off"; value: false }
        PauseAnimation { duration: Theme.still ? 0 : 45 }
        ScriptAction { script: root.chosen(root.items[flash.item]) }
    }

    Glass { anchors.fill: parent; radius: Theme.menuRadius; preset: Theme.menu; cover: root.over ? .95 : 0 }
    Scroll {
        id: scroll
        anchors { fill: parent; topMargin: 5; bottomMargin: 5 }
        contentHeight: column.implicitHeight
        interactive: contentHeight > height + 1
        Column {
            id: column
            width: parent.width
            Repeater {
                id: rows
                model: root.items
                Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool lit: (root.current === index || root.opened === index) && root.usable(index) && !(flash.off && flash.item === index)
                    readonly property color ink: lit ? "white" : !root.usable(index) ? Theme.ink3 : modelData.danger ? Theme.red : Theme.ink
                    readonly property real lead: 16.5 + (root.checks ? 13 : 0) + (root.icons ? 22 : 0)
                    width: root.wide
                    height: modelData.line ? 11 : modelData.header ? 22 : Theme.menuRow
                    implicitWidth: modelData.line ? 0 : lead + name.implicitWidth + (keys.visible ? keys.implicitWidth + 30 : hint.visible ? hint.implicitWidth + 24 : 0) + (modelData.items ? 24 : 0) + 18
                    Hair { visible: !!row.modelData.line; x: 16; width: parent.width - 32; anchors.verticalCenter: parent.verticalCenter }
                    Plate { visible: row.lit; anchors { fill: parent; leftMargin: 5; rightMargin: 5 } radius: 8; color: Theme.pick; colorEnd: Theme.pickEnd }
                    Symbol { visible: row.modelData.checked === true; name: "check"; size: 12; weight: 1.15; color: row.lit ? "white" : Theme.glyph; x: 12; anchors.verticalCenter: parent.verticalCenter }
                    Rectangle { visible: row.modelData.checked === "mixed"; width: 8; height: 1.6; color: row.ink; x: 14; anchors.verticalCenter: parent.verticalCenter }
                    Symbol {
                        visible: !!row.modelData.symbol; name: row.modelData.symbol ?? ""; size: 15
                        color: row.lit ? "white" : !root.usable(row.index) ? Theme.ink3 : row.modelData.danger ? Theme.red : Theme.glyph
                        x: row.lead - 22 - 1; anchors.verticalCenter: parent.verticalCenter
                    }
                    AppIcon { visible: !!row.modelData.icon; icon: row.modelData.icon ?? ""; size: 16; x: row.lead - 23; anchors.verticalCenter: parent.verticalCenter }
                    Label {
                        id: name
                        x: row.modelData.header ? 16.5 : row.lead
                        height: parent.height
                        width: Math.min(implicitWidth, Math.max(0, (keys.visible ? keys.x - 14 : row.width - 14) - x))
                        text: row.modelData.header ?? row.modelData.text ?? ""
                        color: row.modelData.header ? Theme.ink2 : row.ink
                        size: row.modelData.header ? Theme.small : Theme.body
                        weight: row.modelData.header ? Font.DemiBold : Font.Normal
                    }
                    Label { id: keys; visible: !!row.modelData.keys; text: row.modelData.keys ?? ""; color: row.lit ? "#d9ffffff" : root.usable(row.index) ? Theme.ink2 : Theme.ink3; height: parent.height; font.letterSpacing: 0; anchors { right: parent.right; rightMargin: 16 } }
                    Label { id: hint; visible: !!row.modelData.hint; text: row.modelData.hint ?? ""; size: Theme.note; color: row.lit ? "#d9ffffff" : Theme.ink2; height: parent.height; anchors { right: parent.right; rightMargin: 16 } }
                    Symbol { visible: !!row.modelData.items; name: "right"; size: 11; weight: 1.2; color: row.lit ? "white" : Theme.ink2; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } }
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: name.text
                }
            }
        }
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPositionChanged: e => { Menus.byKeys = false; root.hitLocal(e.y) }
        onExited: if (root.opened < 0) root.current = -1
        onClicked: root.trigger(root.current)
        onWheel: e => { if (scroll.interactive) scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, scroll.contentY - (e.pixelDelta.y || e.angleDelta.y / 4))) }
    }
    function hitLocal(y) {
        const q = y - 5 + scroll.contentY
        for (let i = 0; i < rows.count; i++) { const r = rows.itemAt(i); if (q >= r.y && q < r.y + r.height) { if (current !== i || !usable(i)) point(i); return } }
        current = -1
    }
    Loader {
        id: sub
        active: root.opened >= 0
        source: active ? "MenuPanel.qml" : ""
        onLoaded: {
            const r = rows.itemAt(root.opened), a = root.mapToItem(root.area, 0, r.y + 5 - scroll.contentY)
            item.parent = root.area
            item.area = root.area
            item.upper = root
            item.topLimit = root.topLimit
            item.place = {mode: "side", x: root.x, right: root.x + root.width, y: a.y}
            item.items = root.items[root.opened].items
            item.chosen.connect(root.chosen)
        }
    }
    onOpenedChanged: if (sub.item && opened >= 0) { sub.active = false; sub.active = Qt.binding(() => root.opened >= 0) }
}
