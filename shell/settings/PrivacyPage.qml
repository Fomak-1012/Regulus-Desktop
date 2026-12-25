import QtQuick
import qs.ui
import qs.core
import "../panels"

Page {
    id: root
    Watch { topic: "clip" }
    Group {
        title: "剪贴板历史"
        note: "默认关闭。开启后只保存在内存中，注销即清除；置顶的条目写入仅本人可读的文件。密码管理器标记为敏感的内容始终不记录。"
        Entry { key: "clipboard"; symbol: "clipboard"; tint: "#2f7cf6"; text: "保存剪贴板历史"; Toggle { checked: Prefs.clipboard; enabled: !!Bridge.clip; onToggled: v => Prefs.set("clipboard", v) } }
        Entry { visible: Prefs.clipboard; text: Bridge.clip?.paused ? "已暂停记录" : "正在记录"; Button { text: Bridge.clip?.paused ? "继续" : "暂停"; onClicked: Bridge.send("clip.pause", !Bridge.clip?.paused) } Button { text: "清除"; onClicked: Bridge.send("clip.clear") } }
    }
    Group {
        title: "锁定与睡眠"
        note: "解锁由系统的锁屏程序完成，本桌面不读取也不保存密码。"
        Entry { key: "lock"; symbol: "lock"; tint: Theme.gray; text: "立即锁定"; Button { text: "锁定屏幕"; onClicked: Desk.run("lock") } }
        Entry { text: "闲置后自动锁定"; value: "5 分钟" }
        Entry { text: "闲置后关闭屏幕"; value: "6 分钟" }
        Entry { text: "合盖或睡眠前"; value: "自动锁定" }
    }

}
