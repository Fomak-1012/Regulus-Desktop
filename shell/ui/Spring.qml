import QtQuick

// 弹簧数值。可随时改换目标，位置与速度都从当前状态延续，静止后不再请求新帧。
QtObject {
    id: root
    property real value: 0
    property real goal: 0
    property real speed: 0              // 每秒
    property real stiffness: 300
    property real damping: 33
    readonly property bool moving: clock.running
    function to(next, push) {
        goal = next
        if (push !== undefined) speed = push
        if (Theme.still) set(next)
        else if (value !== goal || speed !== 0) clock.running = true
    }
    // 跟手时直接设定
    function set(next) { clock.running = false; speed = 0; goal = next; value = next }
    property FrameAnimation clock: FrameAnimation {
        onTriggered: {
            // 掉帧时按真实时间补足，分成小步保持稳定
            let left = Math.min(.1, frameTime > 0 ? frameTime : 1 / 60) / Theme.pace, x = root.value, v = root.speed
            while (left > 0) {
                const dt = Math.min(.004, left)
                v += (root.stiffness * (root.goal - x) - root.damping * v) * dt
                x += v * dt
                left -= dt
            }
            if (Math.abs(root.goal - x) < .0006 && Math.abs(v) < .02) root.set(root.goal)
            else { root.speed = v; root.value = x }
        }
    }
}
