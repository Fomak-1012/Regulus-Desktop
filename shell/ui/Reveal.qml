import QtQuick

// 浮层内容的进出场。phase 在 0–1 之间连续变化，中途反向从当前位置继续。
Loader {
    id: root
    property bool on: false
    property int duration: Theme.calm / Theme.pace
    property int away: Math.min(duration, 150)
    property real phase: 0
    active: on || phase > 0
    onOnChanged: { run.stop(); run.to = on ? 1 : 0; run.duration = (on ? duration : away) * Theme.pace; run.start() }
    NumberAnimation { id: run; target: root; property: "phase"; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle }
    Component.onCompleted: if (on) onChanged()
}
