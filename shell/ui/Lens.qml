pragma Singleton
import QtQuick
import Quickshell

// 记录每个窗口的几何信标条，以及合成器玻璃是否可用。
Singleton {
    id: lens
    property bool active: Quickshell.env("REGULUS_GLASS") === "1"
    property bool reduced: false
    property var strips: []
    function add(strip) { strips = [...strips, strip] }
    function remove(strip) { strips = strips.filter(s => s !== strip) }
    function find(window) { return strips.find(s => s.host === window) ?? null }
}
