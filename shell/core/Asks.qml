pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Wayland

// 应用经桌面门户提出的打开与存储请求。每个请求对应一个面板窗口，由桥接答复应用。
Singleton {
    id: root
    property var list: []
    signal listed(var data)
    signal judged(var data)
    readonly property var names: ({open: "打开", save: "存储", folder: "选取文件夹", files: "选取文件夹"})
    // 面板归属于提出请求的应用。应用没有标识时，以提出请求时的前台窗口为准
    function owner(title) { return list.find(a => a.window === title)?.owner ?? "" }
    Connections {
        target: Bridge
        function onReply(kind, data) {
            if (kind === "listing") root.listed(data)
            else if (kind === "verdict") root.judged(data)
            else if (kind === "ask" && data.closed) root.list = root.list.filter(a => a.id !== data.id)
            else if (kind === "ask") {
                let n = 1, name = root.names[data.kind]
                while (root.list.some(a => a.window === name)) name = `${root.names[data.kind]} (${++n})`
                data.window = name
                data.owner = Apps.info(data.app)?.id ?? Apps.idOf(ToplevelManager.activeToplevel)
                root.list = [...root.list, data]
            }
        }
        function onOnlineChanged() { if (!Bridge.online) root.list = [] }
    }
}
