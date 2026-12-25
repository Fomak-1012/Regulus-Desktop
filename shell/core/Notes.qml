pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Notifications

// 通知服务。横幅由提示层显示，历史保留在内存中，最多 60 条。
Singleton {
    id: root
    property var list: []           // [{key, app, icon, title, body, time, image, actions, note, urgent}]
    property var banners: []
    readonly property bool hidden: Desk.locked
    readonly property bool muted: Prefs.quiet || hidden
    readonly property var visibleHistory: hidden ? [] : list
    onHiddenChanged: if (hidden) banners = []
    property int next: 1
    NotificationServer {
        id: server
        keepOnReload: false
        bodySupported: true
        actionsSupported: true
        imageSupported: true
        onNotification: n => {
            n.tracked = !n.transient
            const id = Apps.info(n.desktopEntry)?.id ?? Apps.info(n.appName)?.id ?? ""
            const info = Apps.info(id)
            const note = {key: root.next++, id: id, app: info?.name ?? (n.appName || "通知"), icon: info?.icon ?? (n.appIcon || ""), title: n.summary.substring(0, 160), body: n.body.replace(/<[^>]+>/g, "").substring(0, 400),
                time: Date.now(), image: n.image ?? "", urgent: n.urgency === NotificationUrgency.Critical, note: n.transient ? null : n, source: n.id,
                actions: n.actions.filter(a => a.identifier !== "default").slice(0, 3).map(a => ({text: a.text, id: a.identifier}))}
            const rest = root.list.filter(x => !(x.source === n.id && x.id === id))
            if (!n.transient) root.list = [note, ...rest].slice(0, 60)
            if (!root.muted && !(Desk.full && !note.urgent) && Desk.popup !== "history") root.banners = [note, ...root.banners.filter(x => x.source !== n.id)].slice(0, 3)
            n.closed.connect(() => { root.banners = root.banners.filter(x => x.key !== note.key) })
        }
    }
    // 外壳自身的提示使用同一样式，不进入历史。
    function tell(text, symbol) { if (hidden) return; root.banners = [{key: next++, id: "", app: "系统", icon: "", symbol: symbol || "info", title: text, body: "", time: Date.now(), actions: [], note: null, brief: true}, ...banners.filter(x => !x.brief)].slice(0, 3) }
    Connections { target: Desk; function onSaid(text) { root.tell(text) } }
    function hide(key) { banners = banners.filter(x => x.key !== key) }
    function drop(key) {
        const n = list.find(x => x.key === key)
        list = list.filter(x => x.key !== key); hide(key)
        if (n?.note) n.note.dismiss()
    }
    function clear() { const old = list; list = []; banners = []; for (const n of old) if (n.note) n.note.dismiss() }
    function open(n) {
        const main = n.note?.actions?.find(a => a.identifier === "default")
        if (main) main.invoke(); else if (n.id) Apps.activate(n.id)
        drop(n.key)
        Desk.close()
    }
    function act(n, id) { n.note?.actions?.find(a => a.identifier === id)?.invoke(); drop(n.key) }
    function when(t) {
        const m = Math.floor((Date.now() - t) / 60000)
        return m < 1 ? "现在" : m < 60 ? m + "分钟前" : m < 1440 ? Math.floor(m / 60) + "小时前" : Qt.formatDate(new Date(t), "M月d日")
    }
}
