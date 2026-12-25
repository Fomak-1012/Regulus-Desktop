pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// 与 bridge.py 的唯一通道。协议见 docs/interface.md。
Singleton {
    id: root
    readonly property string home: Quickshell.env("REGULUS_HOME") || Quickshell.shellDir + "/.."
    readonly property bool test: Quickshell.env("REGULUS_TEST") === "1"
    readonly property bool lab: Quickshell.env("REGULUS_LAB") === "inside"
    property bool online: false
    property var settings: null
    property var hardware: ({profiles: []})
    property var audio: null
    property var network: null
    property var devices: null
    property var media: null
    property var sensors: null
    property var displays: null
    property var clip: null
    property var recent: []
    property var versions: null
    property var doctor: null
    property var shade: null            // 自选壁纸上缘明暗
    // 启动时先同步读取偏好，避免主题与布局闪变；随后以桥接校验过的内容为准。
    FileView {
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/regulus/settings.json"
        blockLoading: true; printErrors: false
        onLoaded: { if (root.settings === null) try { root.settings = JSON.parse(text()) } catch (e) {} }
    }
    signal command(string name)
    signal gesture(var g)
    signal message(string text)
    signal hud(var h)
    signal reply(string kind, var data, var all)

    function send(key, value) { if (link.running) link.write(JSON.stringify({key: key, value: value === undefined ? null : value}) + "\n") }

    // 只有正在显示的面板才请求后端轮询，按引用计数合并。
    property var wanted: ({})
    function watch(topic, on) {
        const n = Math.max(0, (wanted[topic] ?? 0) + (on ? 1 : -1))
        const before = !!wanted[topic]
        wanted[topic] = n
        if (before !== !!n) publish.restart()
    }
    Timer { id: publish; interval: 0; onTriggered: root.send("watch", Object.keys(root.wanted).filter(k => root.wanted[k])) }

    readonly property var topics: ["hardware", "audio", "network", "devices", "media", "displays", "sensors", "clip", "recent", "versions", "doctor", "shade"]
    function receive(m) {
        if (m.settings) settings = m.settings
        for (const t of topics) if (t in m) root[t] = m[t]
        for (const k of ["files", "preview", "page", "found", "capture", "windows", "exported", "picked", "copied", "ask", "listing", "verdict"]) if (k in m) reply(k, m[k], m)
        if (m.message) message(m.message)
        if (m.hud) hud(m.hud)
        if (m.command) command(m.command)
        if (m.gesture) gesture(m.gesture)
    }
    Process {
        id: link
        command: [root.home + "/bridge.py"]
        running: true
        stdinEnabled: true
        stdout: SplitParser { onRead: line => { if (line.startsWith("{")) { root.online = true; root.receive(JSON.parse(line)) } } }
        onStarted: { publish.restart(); root.send("recent"); root.send("versions") }
        onExited: { root.online = false; root.message("设备连接已断开，正在恢复"); again.restart() }
    }
    Timer { id: again; interval: 3000; onTriggered: link.running = true }
}
