import QtQuick
import QtQuick.Shapes

// 圆环仪表。value 为 0–1，小于 0 表示没有读数。
Item {
    id: root
    property real value: -1
    property color tint: Theme.accent
    property real thick: 5
    property string text
    property string unit
    implicitWidth: 72; implicitHeight: 72
    property real shown: Math.max(0, Math.min(1, value))
    Behavior on shown { NumberAnimation { duration: Theme.calm; easing.type: Easing.OutCubic } }
    component Arc: ShapePath {
        property real part: 1
        property color ink
        strokeColor: ink; strokeWidth: root.thick; fillColor: "transparent"; capStyle: ShapePath.RoundCap
        PathAngleArc { centerX: root.width / 2; centerY: root.height / 2; radiusX: (root.width - root.thick) / 2; radiusY: radiusX; startAngle: 135; sweepAngle: 270 * part }
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        Arc { ink: Theme.fill2 }
        Arc { ink: root.value > 0 ? root.tint : "transparent"; part: Math.max(.004, root.shown) }
    }
    Row {
        anchors.centerIn: parent; spacing: 1
        Label { id: big; text: root.text; digits: true; size: 19; weight: Font.DemiBold; height: 24 }
        Label { visible: !!root.unit; text: root.unit; size: 10; color: Theme.ink2; height: 24; topPadding: 5 }
    }
}
