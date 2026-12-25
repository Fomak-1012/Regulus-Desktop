import QtQuick

// 浮层中的菜单宿主，处理键盘导航、点按外部关闭与拖放选择。
FocusScope {
    id: root
    property string screenName: ""
    property bool over: false
    property bool on: Menus.active && (Menus.screen === "" || Menus.screen === screenName)
    property bool settled: !on && !fading.running
    anchors.fill: parent
    Timer { id: fading; interval: 160 }
    onOnChanged: {
        if (on) { host.active = true; focus = true; host.item.forceActiveFocus() }
        else { if (host.item) host.item.shown = false; fading.restart() }
    }
    Connections { target: fading; function onRunningChanged() { if (!fading.running && !root.on) host.active = false } }
    Connections {
        target: Menus
        function onSerialChanged() { if (root.on && host.active) { host.active = false; host.active = true; root.focus = true } }
        function onPointer(x, y) { if (root.on && host.item) host.item.hit(x, y) }
        function onDrop(x, y) { if (root.on && host.item && host.item.hit(x, y)) { const d = host.item.deepest(); d.trigger(d.current) } }
    }
    MouseArea {
        anchors.fill: parent
        enabled: root.on
        acceptedButtons: Qt.AllButtons
        onPressed: Menus.close(false)
    }
    Loader {
        id: host
        active: false
        anchors.fill: parent
        sourceComponent: Item {
            property alias shown: panel.shown
            function hit(x, y) { return panel.hit(x, y) }
            function deepest() { return panel.deepest() }
            MenuPanel {
                id: panel
                area: root
                over: root.over
                items: Menus.items
                place: Menus.place
                onChosen: item => { Menus.close(true); if (item.action) item.action() }
            }
            Component.onCompleted: { items = Menus.items; if (Menus.byKeys) panel.move(1) }
            property var items
        }
    }
    signal sibling(int step)
    Keys.onPressed: e => {
        const top = host.item?.deepest()
        if (!top) return
        Menus.byKeys = true
        e.accepted = true
        switch (e.key) {
        case Qt.Key_Down: top.move(1); break
        case Qt.Key_Up: top.move(-1); break
        case Qt.Key_Home: top.current = -1; top.move(1); break
        case Qt.Key_End: top.current = 0; top.move(-1); break
        case Qt.Key_Right:
            if (top.current >= 0 && top.items[top.current].items?.length) top.trigger(top.current)
            else root.sibling(1)
            break
        case Qt.Key_Left:
            if (top.upper) top.upper.opened = -1
            else root.sibling(-1)
            break
        case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: top.trigger(top.current); break
        case Qt.Key_Escape: if (top.upper) top.upper.opened = -1; else Menus.close(false); break
        case Qt.Key_Tab: root.sibling(e.modifiers & Qt.ShiftModifier ? -1 : 1); break
        default: e.accepted = false
        }
    }
}
