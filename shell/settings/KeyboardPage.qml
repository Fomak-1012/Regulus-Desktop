import QtQuick
import qs.ui
import qs.core
import "keys.js" as Keymap

Page {
    id: root
    Group {
        title: "输入法"
        note: "单按 Shift 切换中英文；与其他键组合时不会误触。候选翻页使用减号、等号或 Page Up、Page Down。"
        Entry { key: "ime"; symbol: "text"; tint: "#2f7cf6"; text: "当前输入法"; note: Ime.present ? "小企鹅输入法 5" : "输入法没有运行"; Segmented { visible: Ime.present; cell: 62; value: Ime.chinese ? "pinyin" : "keyboard-us"; model: [{text: "拼音", value: "pinyin"}, {text: "英文", value: "keyboard-us"}]; onPicked: v => Ime.select(v) } }
        Entry { text: "词库、模糊音与候选数量"; Button { text: "输入法设置…"; onClicked: Ime.configure() } }
    }
    // 手势示意：触点与方向，静止绘制
    component Hand: Item {
        id: hand
        property int fingers: 3
        property string way: "up"
        width: 64; height: 44
        Plate { anchors.fill: parent; radius: 9; color: Theme.dark ? "#3a3b3f" : "#ffffff"; border: Theme.dark ? "#24ffffff" : "#1f000000"; borderWidth: .7 }
        Row { anchors.centerIn: parent; anchors.verticalCenterOffset: hand.way === "side" ? -5 : 0; anchors.horizontalCenterOffset: hand.way === "side" ? 0 : -8; spacing: 3; Repeater { model: hand.fingers; Rectangle { required property int index; width: 7; height: 7; radius: 3.5; color: Theme.accent; y: [2, 0, 1, 4][index] ?? 0 } } }
        Symbol { name: hand.way === "up" ? "arrow-up" : hand.way === "down" ? "arrow-down" : "arrow-right"; size: 12; color: Theme.ink2; weight: 1.2; x: hand.way === "side" ? 33 : 46; y: hand.way === "side" ? 26 : 16 }
        Symbol { visible: hand.way === "side"; name: "arrow-left"; size: 12; color: Theme.ink2; weight: 1.2; x: 19; y: 26 }
    }
    Group {
        title: "触控板手势"
        note: "画面跟随手指移动，任意位置都可以反向或停下；未过半程松手会回到原处。"
        Entry { text: "切换桌面"; note: "三指左右滑动"; Hand { fingers: 3; way: "side" } }
        Entry { text: "窗口概览"; note: "三指上推打开，三指下滑退出"; Hand { fingers: 3; way: "up" } }
        Entry { text: "程序坞"; note: "四指上推显示或隐藏"; Hand { fingers: 4; way: "up" } }
        Entry { text: "菜单栏"; note: "四指下滑显示或隐藏"; Hand { fingers: 4; way: "down" } }
    }
    Repeater {
        model: Keymap.groups
        Group {
            required property var modelData
            title: modelData.title
            Repeater { model: modelData.keys; Entry { required property var modelData; text: modelData[0]; value: modelData[1]; implicitHeight: 32 } }
        }
    }
}
