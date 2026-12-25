import QtQuick

// 进度指示：八根渐隐短划。隐藏时动画停止。
Item {
    id: root
    property real size: 16
    property color color: Theme.ink2
    property int phase: 0
    implicitWidth: size; implicitHeight: size
    Repeater {
        model: 8
        Rectangle {
            required property int index
            width: root.size * .1; height: root.size * .27; radius: width / 2
            x: root.size / 2 - width / 2; y: 0
            color: root.color
            opacity: .22 + .78 * ((index - root.phase + 8) % 8) / 7
            transform: Rotation { origin.x: root.size * .05; origin.y: root.size / 2; angle: index * 45 }
        }
    }
    Timer { interval: 110; repeat: true; running: root.visible; onTriggered: root.phase = (root.phase + 7) % 8 }
}
