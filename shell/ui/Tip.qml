import QtQuick

// 悬停说明。停留片刻后出现，移开立即消失。
Glass {
    id: root
    property Item target: null
    property string text
    property real delay: 550
    readonly property bool on: !!target && !!text && wait.done
    onTargetChanged: { wait.done = false; if (target) wait.restart(); else wait.stop() }
    Timer { id: wait; property bool done: false; interval: root.delay; onTriggered: done = true }
    width: label.implicitWidth + 20; height: 24
    radius: 12; smoothing: 0
    preset: Theme.menu
    visible: opacity > 0
    opacity: on ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 100 } }
    z: 50
    Label { id: label; anchors.centerIn: parent; text: root.text; size: 12 }
}
