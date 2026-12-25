import QtQuick
import qs.ui
import qs.core

Page {
    id: root
    readonly property var ways: [{text: "始终显示", value: "pin"}, {text: "按需显示", value: "peek"}, {text: "隐藏", value: "hide"}]
    Group {
        title: "程序坞"
        note: "按需显示时，将指针移到屏幕边缘、四指上推或按 Super+D 即可呼出，离开后自动收回。选择隐藏时只响应手势和快捷键。全屏时边缘不会误触。"
        Entry { key: "dockSize"; text: "大小"; Segmented { cell: 52; value: Prefs.dockSize; model: [{text: "小", value: "small"}, {text: "中", value: "medium"}, {text: "大", value: "large"}]; onPicked: v => Prefs.set("dockSize", v) } }
        Entry { key: "zoom"; text: "指向时放大图标"; Toggle { checked: Prefs.zoom; onToggled: v => Prefs.set("zoom", v) } }
        Entry { key: "minIcon"; text: "将窗口最小化为应用图标"; Toggle { checked: Prefs.minIcon; onToggled: v => Prefs.set("minIcon", v) } }
        Entry { key: "dock"; text: "显示方式"; Select { value: Prefs.dock; model: root.ways; onPicked: v => Prefs.set("dock", v) } }
    }
    Group {
        title: "菜单栏"
        note: "与程序坞相互独立。四指下滑或按 Super+B 可随时显示或隐藏。"
        Entry { key: "top"; text: "显示方式"; Select { value: Prefs.top; model: root.ways; onPicked: v => Prefs.set("top", v) } }
        Entry { key: "percent"; text: "显示电池百分比"; Toggle { checked: Prefs.percent; onToggled: v => Prefs.set("percent", v) } }
        Entry { key: "seconds"; text: "时间显示秒"; note: "每秒刷新一次，会略微增加耗电"; Toggle { checked: Prefs.seconds; onToggled: v => Prefs.set("seconds", v) } }
    }
    Group {
        title: "窗口"
        note: "自由摆放时新窗口居中偏上打开，同一应用的窗口依次错开，再次打开回到上次的位置。随时可以用 Super+V 单独切换一个窗口。"
        Entry { key: "arrange"; text: "新窗口"; Select { value: Prefs.arrange; model: [{text: "自由摆放", value: "free"}, {text: "自动平铺", value: "tile"}]; onPicked: v => Prefs.set("arrange", v) } }
    }
    Group {
        title: "程序坞中的应用"
        note: "在程序坞中直接拖动可以调整顺序，拖出程序坞即移除。"
        Repeater {
            model: Prefs.pins.map(id => Apps.info(id)).filter(Boolean)
            Entry { required property var modelData; icon: modelData.icon; text: modelData.name; Button { text: "移除"; enabled: Prefs.pins.length > 1; onClicked: Prefs.set("pins", Prefs.pins.filter(p => p !== modelData.id)) } }
        }
        Entry { text: "恢复默认应用与顺序"; Button { text: "恢复"; onClicked: Prefs.set("pins", null) } }
    }
}
