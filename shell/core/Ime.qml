pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray

// 输入法状态来自 fcitx5 的状态通知项，变化由事件推送，不轮询。
Singleton {
    id: root
    readonly property var item: SystemTray.items.values.find(i => /fcitx/i.test(i.id)) ?? null
    readonly property bool present: !!item
    readonly property string trace: (item?.icon ?? "") + " " + (item?.tooltipTitle ?? "") + " " + (item?.title ?? "")
    readonly property bool chinese: /pinyin|拼音|rime|chinese|shuangpin/i.test(trace)
    readonly property string badge: chinese ? "拼" : "英"
    readonly property string text: chinese ? "拼音" : "英文"
    function select(name) { Quickshell.execDetached(["fcitx5-remote", "-s", name]) }
    // 本会话的输入法配置在运行目录，设置程序关闭后由 look/keep 存回用户目录
    function configure() { Quickshell.execDetached([Bridge.home + "/look/keep", "fcitx5-configtool"]) }
}
