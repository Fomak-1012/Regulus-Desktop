//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.ui
import "ui/Symbols.js" as Lib

// 仅用于隔离环境检查组件，不随部署安装。SHEET 选择页面，DARK 切换深色。
ShellRoot {
    id: root
    Component.onCompleted: Theme.dark = Quickshell.env("DARK") === "1"
    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "regulus-gallery"
        color: Theme.window
        Loader { anchors.fill: parent; sourceComponent: Quickshell.env("SHEET") === "controls" ? controls : symbols }
    }
    Component {
        id: symbols
        Flow {
            anchors { fill: parent; margins: 18 }
            spacing: 6
            Repeater {
                model: Lib.names()
                Item {
                    required property string modelData
                    width: 88; height: 74
                    Row {
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 6 }
                        spacing: 6
                        Symbol { name: modelData; size: 40; anchors.verticalCenter: parent.verticalCenter }
                        Column { spacing: 4
                            Symbol { name: modelData; size: 16 }
                            Symbol { name: modelData; size: 13; color: Theme.accent }
                        }
                    }
                    Label { text: modelData; size: 10; color: Theme.ink2; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom } }
                }
            }
        }
    }
    Component {
        id: controls
        Item {
            property real v: .6
            property bool a: true
            property string seg: "b"
            Rectangle { anchors.fill: parent; color: Theme.dark ? "#1c1d1f" : "#ffffff" }
            Column {
                x: 40; y: 40; spacing: 18
                Row { spacing: 12
                    Button { text: "取消" }
                    Button { text: "存储"; prominent: true }
                    Button { text: "删除"; danger: true }
                    Button { text: "停用"; enabled: false }
                    Button { symbol: "refresh" }
                    Button { symbol: "more"; bare: true }
                }
                Row { spacing: 12
                    Button { text: "不存储"; capsule: true; width: 104 }
                    Button { text: "存储副本"; capsule: true; prominent: true; width: 104 }
                    Button { text: "清倒废纸篓"; capsule: true; prominent: true; danger: true }
                    Button { text: "正在连接"; capsule: true; busy: true }
                }
                Row { spacing: 16
                    Toggle { checked: true } Toggle {} Toggle { checked: true; enabled: false }
                    Slider { width: 200; value: v; onMoved: x => v = x }
                    Slider { width: 200; value: .5; ticks: 5 }
                }
                Row { spacing: 16
                    Segmented { model: [{text: "自动", value: "a"}, {text: "浅色", value: "b"}, {text: "深色", value: "c"}]; value: seg; onPicked: x => seg = x }
                    Segmented { model: [{symbol: "grid", value: "a"}, {symbol: "list", value: "b"}, {symbol: "sidebar", value: "c"}]; value: "a"; cell: 34 }
                    Select { model: [{text: "内建扬声器", value: 1}, {text: "耳机", value: 2}]; value: 1 }
                }
                Row { spacing: 16
                    Field { hint: "搜索"; symbol: "search"; capsule: true; width: 200 }
                    Field { text: "观测记录 2026-12"; width: 200 }
                }
                Row { spacing: 14
                    Repeater { model: ["org.gnome.Nautilus", "com.mitchellh.ghostty", "google-chrome", "org.regulus.settings", "zotero", "vscode", "不存在"]
                        AppIcon { required property string modelData; icon: modelData; size: 48 } }
                    AppIcon { icon: "org.gnome.Nautilus"; size: 24 } AppIcon { icon: "google-chrome"; size: 24 } AppIcon { icon: "google-chrome"; size: 16 }
                }
                Label { text: "标题文字 Regulus 桌面"; size: 22; weight: Font.Bold }
                Label { text: "正文 13：论文标题、终端输出与 Interface 1234567890 的混排，检查基线。" }
                Label { text: "小号 11：12月25日 周五 11:49 · 80%"; size: 11; color: Theme.ink2 }
            }
            Item {
                id: area
                x: 760; y: 0; width: 640; height: 860
                Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: Theme.dark ? "#0a1f45" : "#2f86d0" } GradientStop { position: 1; color: Theme.dark ? "#1b5a86" : "#a5d8f2" } } }
                MenuPanel {
                    area: parent
                    place: ({mode: "point", x: 40, y: 40})
                    current: 3
                    items: [{text: "关于本机", symbol: "info"}, {line: true}, {text: "系统设置…", symbol: "gear", keys: "Super+,"}, {text: "软件更新…", symbol: "sync", hint: "3 项更新"}, {line: true}, {text: "最近使用", symbol: "clock", items: [{text: "光谱分析.pdf"}, {text: "实验笔记.md"}]}, {text: "强制退出…", symbol: "close-circle", enabled: false}, {line: true}, {text: "锁定屏幕", symbol: "lock", keys: "Super+L"}, {text: "退出登录…", symbol: "logout", danger: true}]
                }
                MenuPanel {
                    area: parent
                    place: ({mode: "point", x: 330, y: 40})
                    items: [{header: "排序方式"}, {text: "名称", checked: true}, {text: "修改日期", checked: false}, {text: "大小", checked: false}, {line: true}, {text: "作为图标", checked: "mixed", keys: "Ctrl+2"}, {text: "新建文件夹", keys: "Ctrl+Shift+N"}]
                }
            }
        }
    }
}
