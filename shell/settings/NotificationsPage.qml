import QtQuick
import qs.ui
import qs.core

Page {
    id: root
    Group {
        Entry { key: "quiet"; symbol: "moon-fill"; tint: Theme.indigo; text: "勿扰模式"; note: "通知不再弹出横幅，仍会保存在通知中心"; Toggle { checked: Prefs.quiet; onToggled: v => Prefs.set("quiet", v) } }
    }
    Group {
        title: "通知中心"
        note: "通知只保存在本次会话的内存中，注销后清除。"
        Entry { text: "未处理的通知"; value: Notes.list.length ? Notes.list.length + " 条" : "没有"; Button { text: "打开"; onClicked: Desk.show("history") } Button { visible: Notes.list.length > 0; text: "全部清除"; onClicked: Notes.clear() } }
    }
}
