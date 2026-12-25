import QtQuick
import QtQuick.Shapes
import qs.ui

// 菜单栏电池。电量为真实百分比，充电时闪电从填充中镂空。
Item {
    id: root
    property real level: -1             // 0–100，负数表示未知
    property bool charging: false
    property bool saver: false
    property color ink: "white"
    property real unit: 1
    implicitWidth: 25.5 * unit; implicitHeight: 12.4 * unit
    readonly property bool low: level >= 0 && level <= 20 && !charging
    readonly property color fillInk: low ? Theme.red : saver ? Theme.yellow : ink
    function box(x, y, w, h, r) { r = Math.min(r, w / 2, h / 2); return `M${x + r} ${y}h${w - 2 * r}a${r} ${r} 0 0 1 ${r} ${r}v${h - 2 * r}a${r} ${r} 0 0 1 ${-r} ${r}h${2 * r - w}a${r} ${r} 0 0 1 ${-r} ${-r}v${2 * r - h}a${r} ${r} 0 0 1 ${r} ${-r}Z` }
    // 以电池中心为原点的闪电，k 为外扩后的镂空轮廓
    function bolt(k) { const p = [[1.6, -5.2], [-3.6, .9], [-.35, .9], [-1.6, 5.2], [3.6, -.9], [.35, -.9]]; return "M" + p.map(q => `${11.3 + q[0] * k} ${6.2 + q[1] * k}`).join("L") + "Z" }
    Shape {
        width: 25.5; height: 12.4
        scale: root.unit; transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath { strokeWidth: 1.05; strokeColor: Theme.veil(root.ink, .52); fillColor: "transparent"; PathSvg { path: root.box(.55, .55, 21.6, 11.3, 3.7) } }
        ShapePath { strokeWidth: -1; strokeColor: "transparent"; fillColor: Theme.veil(root.ink, .56); PathSvg { path: "M23.6 4.1a2.3 2.3 0 0 1 0 4.2Z" } }
        ShapePath {
            strokeWidth: -1; strokeColor: "transparent"; fillRule: ShapePath.OddEvenFill
            fillColor: root.level >= 0 ? root.fillInk : "transparent"
            PathSvg { path: root.box(2.2, 2.2, Math.max(1.6, 18.3 * Math.max(0, root.level) / 100), 8, 2.3) + (root.charging && root.level > 70 ? root.bolt(1.42) : "") }
        }
        ShapePath { strokeWidth: root.charging && root.level <= 70 ? .9 : -1; strokeColor: root.charging ? "#66000000" : "transparent"; fillColor: root.charging ? root.ink : "transparent"; joinStyle: ShapePath.RoundJoin; PathSvg { path: root.bolt(1) } }
    }
}
