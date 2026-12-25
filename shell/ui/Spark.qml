import QtQuick
import QtQuick.Shapes

// 最近一段时间的走势细线。points 为 [距今秒数, 数值]，时间间隔不必相等。
Item {
    id: root
    property var points: []
    property real span: 300
    property real floor: 0      // 纵轴至少覆盖 floor 到 ceil
    property real ceil: 1
    property color tint: Theme.accent
    implicitWidth: 92; implicitHeight: 20
    readonly property var line: {
        const low = Math.min(floor, ...points.map(p => p[1])), high = Math.max(ceil, ...points.map(p => p[1]), low + .001)
        return points.map(p => Qt.point(width * (1 - Math.min(1, p[0] / span)), 2 + (height - 4) * (1 - (p[1] - low) / (high - low))))
    }
    visible: line.length > 1
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.tint; strokeWidth: 1.5; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
            PathPolyline { path: root.line }
        }
    }
}
