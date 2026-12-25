import QtQuick
import QtQuick.Shapes
import "Symbols.js" as Lib

// 单色矢量符号。曲线在着色器中抗锯齿，任意缩放都不发虚。
Item {
    id: root
    property string name
    property real size: 16
    property color color: Theme.glyph
    property color cut: Theme.dark ? "#131b2b" : "#ffffff"
    property real weight: 1
    readonly property var art: Lib.get(name)
    implicitWidth: size
    implicitHeight: size
    Shape {
        width: 24; height: 24
        anchors.centerIn: parent
        scale: root.size / 24
        preferredRendererType: Shape.CurveRenderer
        visible: root.size > 0 && !!(root.art.s || root.art.f || root.art.g)
        ShapePath { strokeColor: "transparent"; strokeWidth: -1; fillColor: root.art.g ? Theme.veil(root.color, .32) : "transparent"; PathSvg { path: root.art.g ?? "" } }
        ShapePath { strokeColor: "transparent"; strokeWidth: -1; fillColor: root.art.f ? root.color : "transparent"; fillRule: ShapePath.OddEvenFill; PathSvg { path: root.art.f ?? "" } }
        ShapePath {
            strokeColor: root.art.s ? root.color : "transparent"
            strokeWidth: root.art.s ? (root.art.w ?? 1.8) * root.weight : -1
            fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
            PathSvg { path: root.art.s ?? "" }
        }
        ShapePath {
            strokeColor: root.art.k ? root.cut : "transparent"
            strokeWidth: root.art.k ? 1.9 * root.weight : -1
            fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
            PathSvg { path: root.art.k ?? "" }
        }
    }
}
