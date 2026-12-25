import QtQuick
import Quickshell
import qs.ui

// 把应用通过 D-Bus 导出的托盘菜单转换为统一菜单。
QtObject {
    id: root
    property var anchor: null
    property var nested: []
    property QsMenuOpener opener: QsMenuOpener { onChildrenChanged: root.wait.restart() }
    property Timer wait: Timer { interval: 60; onTriggered: root.present() }
    property Component maker: Component { QsMenuOpener { } }
    function open(item, tray) { anchor = item; for (const n of nested) n.destroy(); nested = []; opener.menu = null; opener.menu = tray.menu; wait.restart() }
    function convert(list) {
        return list.map(e => {
            if (e.isSeparator) return {line: true}
            const o = {text: e.text.replace(/_(?!_)/g, ""), enabled: e.enabled, action: () => e.triggered()}
            if (e.buttonType !== QsMenuButtonType.None) o.checked = e.checkState === Qt.Checked
            if (e.hasChildren) { const sub = maker.createObject(root, {menu: e}); nested.push(sub); o.items = convert(sub.children.values) }
            return o
        })
    }
    function present() { if (!anchor || !opener.children.values.length) return; Menus.open(anchor, convert(opener.children.values), {owner: "tray", right: true}); anchor = null }
}
