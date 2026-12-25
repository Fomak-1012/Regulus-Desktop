import QtQuick
import qs.ui
import qs.core

Panel {
    title: "输入法"
    footer: "输入法设置…"
    onFoot: { Desk.close(); Ime.configure() }
    ListRow { text: "拼音"; note: "简体中文"; symbol: "text"; active: Ime.chinese; onClicked: { Ime.select("pinyin"); Desk.close() } }
    ListRow { text: "英文"; note: "美式键盘"; symbol: "keyboard"; active: !Ime.chinese; onClicked: { Ime.select("keyboard-us"); Desk.close() } }
    Label { x: 10; height: 30; text: "单按 Shift 可随时切换"; size: 11.5; color: Theme.ink2 }
}
