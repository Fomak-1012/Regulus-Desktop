import QtQuick

// 滑块。拖动时即时更新，松手后再以外部真实值为准。
Item {
    id: root
    property real value: 0              // 0–1
    property bool onGlass: false
    property real knob: onGlass ? 0 : 1
    property real thickness: onGlass ? 6 : 5
    property real step: .05
    property int ticks: 0
    readonly property bool held: area.pressed
    property real live: value
    signal moved(real value)
    signal finished(real value)
    implicitHeight: 22; implicitWidth: 160
    activeFocusOnTab: true
    opacity: enabled ? 1 : .42
    Accessible.role: Accessible.Slider
    onValueChanged: if (!held && !settle.running) live = value
    Timer { id: settle; interval: 900; onTriggered: root.live = root.value }
    readonly property real shown: held || settle.running ? live : value
    function put(v, end) {
        v = Math.max(0, Math.min(1, v))
        if (ticks > 1) v = Math.round(v * (ticks - 1)) / (ticks - 1)
        live = v
        if (end) { settle.restart(); finished(v) } else moved(v)
    }
    readonly property real pad: knob ? 10 : 0
    Plate {
        id: track
        x: 0; width: parent.width; height: root.thickness
        anchors.verticalCenter: parent.verticalCenter
        radius: height / 2; smoothing: 0
        color: root.onGlass ? "#47ffffff" : Theme.dark ? "#33ffffff" : "#1f000000"
    }
    Plate {
        width: Math.max(root.thickness, root.pad + (root.width - root.pad * 2) * root.shown); height: root.thickness
        anchors.verticalCenter: parent.verticalCenter
        radius: height / 2; smoothing: 0
        color: root.onGlass ? "white" : Theme.accent
        visible: root.shown > 0 || root.knob > 0
    }
    Repeater {
        model: root.ticks
        Rectangle { required property int index; x: root.pad + (root.width - root.pad * 2) * index / (root.ticks - 1) - .5; y: root.height / 2 + 7; width: 1; height: 4; color: Theme.ink3 }
    }
    Plate {
        visible: root.knob > 0
        width: 21; height: 15
        x: root.pad + (root.width - root.pad * 2) * root.shown - width / 2
        anchors.verticalCenter: parent.verticalCenter
        radius: height / 2; smoothing: 0
        color: "white"
        border: "#14000000"; borderWidth: .6
        shadow: .24; shadowSize: 4; shadowY: 1
        scale: area.pressed ? 1.12 : 1
        Behavior on scale { NumberAnimation { duration: Theme.quick } }
    }
    Ring { anchors.margins: 1; radius: height / 2; smoothing: 0; shown: root.activeFocus }
    MouseArea {
        id: area
        anchors { fill: parent; topMargin: -4; bottomMargin: -4 }
        preventStealing: true
        function pick(x) { return (x - root.pad) / Math.max(1, root.width - root.pad * 2) }
        onPressed: e => { settle.stop(); root.put(pick(e.x), false) }
        onPositionChanged: e => { if (pressed) root.put(pick(e.x), false) }
        onReleased: e => root.put(pick(e.x), true)
        onWheel: e => { root.put(root.shown + (e.angleDelta.y || e.pixelDelta.y) / 120 * root.step * .5, true) }
    }
    Keys.onLeftPressed: put(shown - step, true)
    Keys.onRightPressed: put(shown + step, true)
}
