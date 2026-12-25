import QtQuick
import qs.ui
import qs.core

Page {
    id: root
    component Scene: Item {
        // 外观缩略图：真实壁纸上的一段菜单与窗口
        id: scene
        property bool night: false
        clip: true
        Image { width: 67; height: 44; source: Qt.resolvedUrl(scene.night ? "../art/night.jpg" : "../art/day.jpg"); sourceSize: Qt.size(202, 132); fillMode: Image.PreserveAspectCrop; asynchronous: true }
        Rectangle { width: 67; height: 5; color: scene.night ? "#40000000" : "#59ffffff" }
        Plate { x: 3; y: 8; width: 34; height: 11; radius: 3; color: scene.night ? "#c21b2538" : "#d6ffffff" }
        Plate { x: 4.5; y: 9.5; width: 31; height: 5; radius: 1.6; color: Theme.accent }
        Plate { x: 17; y: 23; width: 60; height: 34; radius: 5; color: scene.night ? "#131b2b" : "#fcfdff"; shadow: .3; shadowSize: 5 }
        Repeater { model: [Theme.minimize, Theme.zoom, Theme.close]; Rectangle { required property var modelData; required property int index; x: 46 + index * 6; y: 26; width: 4.6; height: 4.6; radius: 2.3; color: modelData } }
    }
    Group {
        Entry {
            key: "theme"; text: "外观"; implicitHeight: 86
            note: Prefs.theme === "auto" ? "7:00 至 19:00 使用浅色，\n其余时间使用深色" : ""
            Repeater {
                model: [{id: "auto", text: "自动"}, {id: "light", text: "浅色"}, {id: "dark", text: "深色"}]
                Item {
                    id: choice
                    required property var modelData
                    readonly property bool on: Prefs.theme === modelData.id
                    width: 75; height: 68
                    activeFocusOnTab: true
                    Plate { x: 1; y: 0; width: 73; height: 50; radius: 8; color: "transparent"; border: Theme.accent; borderWidth: 2.5; visible: choice.on }
                    Rounded {
                        x: 4; y: 3; width: 67; height: 44; radius: 5
                        Scene { width: choice.modelData.id === "auto" ? 33.5 : 67; height: 44; night: choice.modelData.id === "dark" }
                        Scene { visible: choice.modelData.id === "auto"; x: 33.5; width: 33.5; height: 44; night: true }
                    }
                    Label { y: 52; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: choice.modelData.text; size: 11; weight: choice.on ? Font.DemiBold : Font.Normal; color: choice.on ? Theme.ink : Theme.ink2 }
                    Ring { radius: 9; shown: choice.activeFocus }
                    TapHandler { onTapped: Prefs.set("theme", choice.modelData.id) }
                    Keys.onSpacePressed: Prefs.set("theme", choice.modelData.id)
                    Accessible.role: Accessible.RadioButton; Accessible.name: modelData.text; Accessible.checked: on
                }
            }
        }
    }
    Group {
        title: "玻璃与动效"
        Entry { key: "opaque"; text: "降低透明度"; note: "菜单、程序坞与面板改用不透明底色，文字对比更高，也更省电"; Toggle { checked: Prefs.opaque; onToggled: v => Prefs.set("opaque", v) } }
        Entry { key: "still"; text: "减少动态效果"; note: "窗口、概览与浮层直接切换，不再缩放和滑动"; Toggle { checked: Prefs.still; onToggled: v => Prefs.set("still", v) } }
    }
    Group {
        title: "应用"
        note: "应用外观只作用于本次桌面会话，GNOME 会话与应用自身的数据不受影响。"
        Entry { key: "clients"; text: "统一应用外观"; note: "为 GTK 应用提供一致的窗口按钮、边栏与图标，重新打开应用后完全生效"; Toggle { checked: Prefs.clients; onToggled: v => Prefs.set("clients", v) } }
        Entry { key: "terminal"; text: "终端配色"; note: "只影响由桌面新打开的终端，不改动 Ghostty 配置文件"; Select { value: Prefs.terminal; model: [{text: "保留我的配色", value: "original"}, {text: "跟随外观", value: "match"}]; onPicked: v => Prefs.set("terminal", v) } }
    }
    Group {
        Entry {
            text: "恢复默认外观"; note: "主题、透明度、动态效果、壁纸与栏的显示方式回到初始值，不影响程序坞中的应用"
            Button { text: "恢复…"; onClicked: Desk.alert({title: "要恢复默认外观吗？", text: "主题、透明度、动态效果、壁纸与栏的显示方式将回到初始值。", buttons: [{text: "取消"}, {text: "恢复", prominent: true, action: () => { for (const [k, v] of Object.entries({theme: "auto", opaque: false, still: false, wallpaper: "", top: "pin", dock: "pin", zoom: true, minIcon: true, dockSize: "medium"})) Prefs.set(k, v) }}]}) }
        }
    }
}
