.pragma library
// 各应用的菜单。只收录已核对存在的操作：send 为发给该窗口的快捷键，call 为应用导出的 D-Bus 操作，
// run 为外壳自身动作，place 为常用位置。没有登记的应用只显示应用菜单与窗口菜单。
// 菜单显示的快捷键直接取自实际发给应用的按键。
const modifiers = {CTRL: "Ctrl", SHIFT: "Shift", ALT: "Alt"}
const keyNames = {Return: "Enter", space: "空格", Prior: "PgUp", Next: "PgDn", grave: "`", equal: "=", minus: "-", comma: ",", Left: "←", Right: "→", Up: "↑", Down: "↓"}
function shortcut(send) {
    const [mods, key] = send
    const parts = mods ? mods.split(" ").map(m => modifiers[m] ?? m) : []
    parts.push(keyNames[key] ?? (key.length === 1 ? key.toUpperCase() : key))
    return parts.join("+")
}
const s = (text, send, more) => Object.assign({text, keys: shortcut(send), send}, more)
const line = {line: true}
const C = "CTRL", S = "CTRL SHIFT", A = "ALT"
const edit = (find, extra) => [s("撤销", [C, "z"]), s("重做", [S, "z"]), line, s("剪切", [C, "x"]), s("拷贝", [C, "c"]), s("粘贴", [C, "v"]), s("全选", [C, "a"]), line, s(find ?? "查找…", [C, "f"]), ...(extra ?? [])]
const zoom = [s("放大", [C, "equal"]), s("缩小", [C, "minus"]), s("实际大小", [C, "0"])]

const places = [
    {text: "个人", symbol: "home", place: "HOME"}, {text: "桌面", symbol: "dock", place: "DESKTOP"}, {text: "文稿", symbol: "doc-text", place: "DOCUMENTS"},
    {text: "下载", symbol: "download", place: "DOWNLOAD"}, {text: "图片", symbol: "photo", place: "PICTURES"}, line, {text: "废纸篓", symbol: "trash", place: "trash:///"}
]

const apps = {
    "org.gnome.Nautilus": {
        about: ["org.gnome.Nautilus", "/org/gnome/Nautilus", "about"], prefs: ["org.gnome.Nautilus", "/org/gnome/Nautilus", "preferences"], help: ["org.gnome.Nautilus", "/org/gnome/Nautilus", "help"],
        keysheet: ["org.gnome.Nautilus", "/org/gnome/Nautilus", "shortcuts"],
        menus: [
            {title: "文件", items: [s("新建窗口", [C, "n"], {symbol: "window"}), s("新建标签页", [C, "t"], {symbol: "plus"}), s("新建文件夹", [S, "n"], {symbol: "folder"}), line, s("打开", ["", "Return"], {symbol: "arrow"}), s("快速预览", ["", "space"], {symbol: "eye"}), s("显示属性", [A, "Return"], {symbol: "info"}), line, s("移到废纸篓", ["", "Delete"], {symbol: "trash"}), line, s("关闭标签页", [C, "w"], {symbol: "close"})]},
            {title: "编辑", items: [s("撤销", [C, "z"], {symbol: "undo"}), s("重做", [S, "z"], {symbol: "redo"}), line, s("剪切", [C, "x"]), s("拷贝", [C, "c"], {symbol: "copy"}), s("粘贴", [C, "v"], {symbol: "clipboard"}), s("全选", [C, "a"]), line, s("重新命名", ["", "F2"], {symbol: "pencil"}), s("查找…", [C, "f"], {symbol: "search"})]},
            {title: "显示", items: [s("作为图标", [C, "2"], {symbol: "grid"}), s("作为列表", [C, "1"], {symbol: "list"}), line, s("显示或隐藏边栏", ["", "F9"], {symbol: "sidebar"}), s("显示或隐藏隐藏文件", [C, "h"], {symbol: "eye"}), line, ...zoom, line, s("重新载入", ["", "F5"], {symbol: "refresh"})]},
            {title: "前往", items: [s("后退", [A, "Left"], {symbol: "left"}), s("前进", [A, "Right"], {symbol: "right"}), s("上层文件夹", [A, "Up"], {symbol: "arrow-up"}), line, ...places, line, s("前往文件夹…", [C, "l"], {symbol: "arrow-right"})]}
        ]
    },
    "com.mitchellh.ghostty": {
        menus: [
            {title: "Shell", items: [s("新建窗口", [S, "n"], {symbol: "window"}), s("新建标签页", [S, "t"], {symbol: "plus"}), line, s("向右分屏", [S, "o"], {symbol: "split"}), s("向下分屏", [S, "e"]), line, {text: "快捷终端", keys: "Super+`", symbol: "terminal", run: "quick"}]},
            {title: "编辑", items: [s("拷贝", [S, "c"], {symbol: "copy"}), s("粘贴", [S, "v"], {symbol: "clipboard"}), s("全选", [S, "a"])]},
            {title: "显示", items: [s("放大", [C, "equal"]), s("缩小", [C, "minus"]), s("默认字体大小", [C, "0"])]}
        ]
    },
    "google-chrome": {
        menus: [
            {title: "文件", items: [s("新建标签页", [C, "t"]), s("新建窗口", [C, "n"]), s("新建无痕窗口", [S, "n"]), s("重新打开关闭的标签页", [S, "t"]), line, s("打开位置…", [C, "l"]), s("存储页面…", [C, "s"]), s("打印…", [C, "p"]), line, s("关闭标签页", [C, "w"])]},
            {title: "编辑", items: edit("查找…")},
            {title: "显示", items: [s("重新载入", [C, "r"]), s("忽略缓存重新载入", [S, "r"]), line, ...zoom, line, s("进入或退出全屏幕", ["", "F11"])]},
            {title: "历史记录", items: [s("后退", [A, "Left"]), s("前进", [A, "Right"]), line, s("显示完整历史记录", [C, "h"]), s("下载内容", [C, "j"])]},
            {title: "书签", items: [s("为此标签页添加书签…", [C, "d"]), s("显示或隐藏书签栏", [S, "b"]), s("书签管理器", [S, "o"])]}
        ]
    },
    "org.gnome.TextEditor": {
        prefsKey: [C, "comma"], menus: [
            {title: "文件", items: [s("新建标签页", [C, "t"]), s("新建窗口", [C, "n"]), s("打开…", [C, "o"]), line, s("存储", [C, "s"]), s("存储为…", [S, "s"]), line, s("打印…", [C, "p"]), s("关闭标签页", [C, "w"])]},
            {title: "编辑", items: edit("查找…", [s("查找与替换…", [C, "h"])])}, {title: "显示", items: zoom}
        ]
    },
    "org.gnome.Papers": {
        menus: [
            {title: "文件", items: [s("打开…", [C, "o"]), s("存储为…", [C, "s"]), s("打印…", [C, "p"]), line, s("属性", [A, "Return"]), s("关闭", [C, "w"])]},
            {title: "编辑", items: [s("拷贝", [C, "c"]), s("全选", [C, "a"]), line, s("查找…", [C, "f"])]},
            {title: "显示", items: [...zoom, line, s("显示或隐藏边栏", ["", "F9"]), s("向右旋转", [C, "Right"]), line, s("放映", ["", "F5"])]},
            {title: "前往", items: [s("上一页", [C, "Prior"]), s("下一页", [C, "Next"]), s("第一页", [C, "Home"]), s("最后一页", [C, "End"])]}
        ]
    },
    "org.gnome.Loupe": {
        menus: [
            {title: "文件", items: [s("打开…", [C, "o"]), s("打印…", [C, "p"]), line, s("移到废纸篓", ["", "Delete"]), s("关闭", [C, "w"])]},
            {title: "编辑", items: [s("拷贝", [C, "c"])]},
            {title: "显示", items: [...zoom, line, s("向右旋转", [C, "r"]), s("全屏幕", ["", "F11"])]},
            {title: "前往", items: [s("上一张", ["", "Left"]), s("下一张", ["", "Right"])]}
        ]
    },
    "com.microsoft.VSCode": {
        prefsKey: [C, "comma"], menus: [
            {title: "文件", items: [s("新建文件", [C, "n"]), s("新建窗口", [S, "n"]), s("打开文件…", [C, "o"]), line, s("存储", [C, "s"]), s("存储为…", [S, "s"]), line, s("关闭编辑器", [C, "w"])]},
            {title: "编辑", items: edit("查找…", [s("替换…", [C, "h"]), s("在文件中查找…", [S, "f"])])},
            {title: "显示", items: [s("命令面板…", [S, "p"]), s("快速打开…", [C, "p"]), line, s("资源管理器", [S, "e"]), s("显示或隐藏边栏", [C, "b"]), s("终端", [C, "grave"]), line, s("放大", [C, "equal"]), s("缩小", [C, "minus"])]}
        ]
    },
    "regulus:preview": {menus: [
        {title: "文件", items: [s("用默认应用打开", [C, "o"], {symbol: "arrow-right"}), line, s("关闭", [C, "w"], {symbol: "close"})]},
        {title: "编辑", items: [s("拷贝", [C, "c"], {symbol: "copy"}), s("查找…", [C, "f"], {symbol: "search"})]},
        {title: "显示", items: [s("放大", [C, "equal"], {symbol: "plus"}), s("缩小", [C, "minus"], {symbol: "minus"}), s("适合窗口", [C, "0"]), line, s("上一页", ["", "Prior"], {symbol: "up"}), s("下一页", ["", "Next"], {symbol: "down"})]}]},
    "regulus:capture": {menus: [
        {title: "文件", items: [s("存储", [C, "s"], {symbol: "download"}), s("拷贝到剪贴板", [C, "c"], {symbol: "copy"}), line, s("关闭", [C, "w"], {symbol: "close"})]},
        {title: "编辑", items: [s("撤销", [C, "z"], {symbol: "undo"}), s("重做", [S, "z"], {symbol: "redo"}), line, s("删除所选标注", ["", "Delete"], {symbol: "trash"})]},
        {title: "工具", items: [s("选择与移动", ["", "v"], {symbol: "cursor"}), s("箭头", ["", "a"], {symbol: "arrow"}), s("文字", ["", "t"], {symbol: "text"}), s("方框", ["", "r"], {symbol: "square"}), s("椭圆", ["", "o"], {symbol: "circle"}), s("画笔", ["", "p"], {symbol: "scribble"}), s("实色遮盖", ["", "m"], {symbol: "redact"}), line, s("裁剪", ["", "k"], {symbol: "crop"})]}]},
    "zotero": {menus: [{title: "编辑", items: edit("查找…")}]},
    "md.obsidian.Obsidian": {prefsKey: [C, "comma"], menus: [
        {title: "文件", items: [s("新建笔记", [C, "n"]), s("快速切换…", [C, "o"]), s("关闭当前标签页", [C, "w"])]},
        {title: "编辑", items: edit("查找…")}, {title: "显示", items: [s("命令面板…", [C, "p"]), s("切换阅读与编辑", [C, "e"]), line, ...zoom]}]},
    "office": {menus: [
        {title: "文件", items: [s("新建", [C, "n"]), s("打开…", [C, "o"]), line, s("存储", [C, "s"]), s("存储为…", [S, "s"]), line, s("打印…", [C, "p"]), s("关闭", [C, "w"])]},
        {title: "编辑", items: [s("撤销", [C, "z"]), s("重做", [C, "y"]), line, s("剪切", [C, "x"]), s("拷贝", [C, "c"]), s("粘贴", [C, "v"]), s("粘贴无格式文本", ["CTRL ALT SHIFT", "v"]), s("全选", [C, "a"]), line, s("查找…", [C, "f"]), s("查找与替换…", [C, "h"])]}]}
}
function of(id) { return apps[id] ?? (id.startsWith("regulus:") && /writer|sheet|slides|draw/.test(id) ? apps.office : /quick/.test(id) ? apps["com.mitchellh.ghostty"] : {}) }
const actions = {"new-window": "新建窗口", "new-private-window": "新建无痕窗口", "new-empty-window": "新建空窗口", "new-document": "新建文稿", "new-tab": "新建标签页", "NewWindow": "新建窗口", "Preferences": "偏好设置"}
