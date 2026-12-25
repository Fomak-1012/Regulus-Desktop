pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

// 截图流程：选取范围、倒计时、浮动缩略图、标注与导出。画面由桥接截取，原件只留在运行目录。
Singleton {
    id: root
    property string mode: "region"              // region window screen
    property rect area: Qt.rect(0, 0, 0, 0)     // 上次的选区，相对所在屏幕
    property var windows: []
    property var job: null
    property int left: 0                        // 倒计时剩余秒数
    property var fresh: null                    // 正在以缩略图显示的截图
    property var editing: null
    property string from: ""                    // 正在导出的来源：thumb edit
    property var sent: null                     // 正在导出的截图
    property bool stuck: false                  // 导出失败，缩略图停留等待处理

    function begin() { cancel(); Bridge.send("capture.windows"); Desk.show("capture") }
    function cancel() { tick.stop(); left = 0; job = null }
    // 先收起全部浮层，等画面更新后再截取，选取界面不会进入图片
    function take(o) {
        job = o
        Desk.close()
        if (o.address) Desk.later(() => { Hyprland.dispatch("focuswindow address:" + o.address); Hyprland.dispatch("alterzorder top,address:" + o.address) })
        left = Prefs.shotDelay
        if (left > 0) tick.restart(); else settle.restart()
    }
    Timer { id: tick; interval: 1000; repeat: true; onTriggered: if (--root.left <= 0) { stop(); settle.restart() } }
    Timer { id: settle; interval: root.job?.address ? 460 : 160; onTriggered: { const j = root.job; root.job = null; if (j) Bridge.send("capture", {mode: j.mode, rect: j.rect, output: j.output, cursor: Prefs.shotCursor}) } }

    function save(shot, to, marks, crop, source) { from = source ?? "thumb"; sent = shot; stuck = false; Bridge.send("capture.export", {path: shot.path, marks: marks ?? [], crop: crop ?? null, to: to || Prefs.shotTo}) }
    function edit(shot) { fresh = null; editing = shot }
    function discard(shot) { Bridge.send("capture.discard", shot.path); if (fresh === shot) fresh = null; if (editing === shot) editing = null }
    signal exported(var info)
    signal failed
    Connections {
        target: Bridge
        function onReply(kind, data) {
            if (kind === "windows") root.windows = data ?? []
            else if (kind === "capture" && data) { root.stuck = false; if (Prefs.shotThumb) root.fresh = data; else root.save(data) }
            else if (kind === "exported" && data) {
                const parts = data.file ? data.file.split("/") : []
                Desk.say(data.file ? `截图已存储到“${parts[parts.length - 2]}”` : "截图已拷贝")
                root.exported(data); root.from = ""
            }
        }
        function onMessage() { if (!root.from) return; const thumb = root.from === "thumb"; root.from = ""; if (thumb) { root.stuck = true; root.fresh = root.sent } root.failed() }
    }
}
