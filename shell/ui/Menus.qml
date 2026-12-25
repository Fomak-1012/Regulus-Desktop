pragma Singleton
import QtQuick
import Quickshell

// 全局菜单状态。任何部件都用 open() 请求菜单，由所在屏幕的浮层统一绘制。
// 菜单项：{text, symbol, icon, keys, checked, enabled, danger, hint, items, action} 或 {line:true} 或 {header:"…"}
Singleton {
    id: root
    property bool active: false
    property var items: []
    property var place: ({x: 0, y: 0, mode: "point"})
    property string owner: ""
    property string screen: ""
    property var source: null
    property bool byKeys: false
    property int serial: 0
    signal pointer(real x, real y)
    signal drop(real x, real y)
    signal closed(bool chosen)

    // 图层窗口登记各自的屏幕坐标，普通窗口由合成器查询得到。
    property var origins: new Map()
    function anchorTo(window, x, y, screenName) { origins.set(window, {x: x, y: y, screen: screenName}) }
    function forget(window) { origins.delete(window) }
    function locate(item, x, y) {
        const p = item.mapToItem(null, x, y), o = origins.get(item.QsWindow?.window) ?? {x: 0, y: 0, screen: ""}
        return {x: p.x + o.x, y: p.y + o.y, screen: o.screen}
    }
    // 模式：below 菜单栏下方，above 程序坞上方，over 原位选择，point 右键位置
    function open(item, list, options) {
        const o = options ?? {}
        const a = locate(item, o.x ?? 0, o.y ?? 0), b = locate(item, item.width, item.height)
        show(list, {x: a.x, y: a.y, right: b.x, bottom: b.y, mode: o.over !== undefined ? "over" : o.mode ?? "below", index: o.over ?? 0, alignRight: !!o.right, minWidth: o.minWidth ?? 0}, o.owner ?? "", a.screen, item)
    }
    function show(list, where, name, screenName, item) {
        items = list; place = where; owner = name ?? ""; screen = screenName ?? ""; source = item ?? null
        serial++
        active = true
    }
    function close(chosen) {
        if (!active) return
        active = false
        if (!source?.focus) byKeys = false      // 键盘操作设置窗口时保留焦点环
        owner = ""
        closed(!!chosen)
    }
}
