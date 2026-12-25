.pragma library
.import "../core/pinyin.js" as Pinyin
// 设置目录与搜索索引。key 对应页面内条目，命中后短暂高亮。
const blue = "#2f7cf6", gray = "#8b8d93", black = "#1d1d20", green = "#33bd57", red = "#f5483f", pink = "#f73d63", cyan = "#2fa9d8", indigo = "#5856d6", orange = "#f58a1f"
const pages = [
    {id: "about", file: "AboutPage", text: "关于本机", symbol: "laptop", tint: gray, words: [["机型与规格", "about cpu 内存 存储 型号 处理器"]]},
    {id: "network", file: "NetworkPage", text: "Wi‑Fi 与网络", symbol: "wifi", tint: blue, words: [["Wi‑Fi", "wifi 无线 网络 wlan", "wifi"], ["有线与 VPN", "ethernet vpn 以太网 代理"]]},
    {id: "bluetooth", file: "BluetoothPage", text: "蓝牙", symbol: "bluetooth", tint: blue, words: [["蓝牙", "bluetooth 耳机 鼠标 配对", "bluetooth"]]},
    {id: "battery", file: "BatteryPage", text: "电池", symbol: "battery", tint: green, words: [["电源模式", "power profile 节能 平衡 性能", "profile"], ["充电保护", "charge limit 75 80 充电上限 充满", "charge"], ["电池健康", "health cycles 循环"]]},
    {id: "appearance", file: "AppearancePage", text: "外观", symbol: "contrast", tint: black, gap: true, words: [["浅色与深色", "dark light theme 主题 夜间 自动", "theme"], ["降低透明度", "transparency glass 玻璃 模糊", "opaque"], ["减少动态效果", "motion animation 动画", "still"], ["应用外观", "gtk 应用 图标 红绿灯", "clients"], ["终端配色", "terminal ghostty 终端 颜色", "terminal"]]},
    {id: "wallpaper", file: "WallpaperPage", text: "壁纸", symbol: "wallpaper", tint: cyan, words: [["更换壁纸", "wallpaper background 背景 图片 照片", "wallpaper"]]},
    {id: "dock", file: "DockPage", text: "菜单栏与程序坞", symbol: "dock", tint: black, words: [["程序坞大小", "dock size", "dockSize"], ["程序坞放大", "magnification 放大", "zoom"], ["将窗口最小化为应用图标", "minimize 最小化", "minIcon"], ["自动隐藏程序坞", "hide dock 隐藏", "dock"], ["自动隐藏菜单栏", "hide menu bar 隐藏 顶栏", "top"], ["电池百分比", "percent 电量", "percent"], ["显示秒", "seconds clock 时钟 时间", "seconds"], ["新窗口摆放方式", "window tile float 平铺 浮动 窗口", "arrange"]]},
    {id: "displays", file: "DisplaysPage", text: "显示器", symbol: "display", tint: blue, words: [["亮度", "brightness", "brightness"], ["外接显示器", "external mirror extend 投屏 镜像 扩展", "mode"]]},
    {id: "sound", file: "SoundPage", text: "声音", symbol: "speaker-3", tint: pink, gap: true, words: [["输出音量", "volume sound 音量 静音", "volume"], ["输出设备", "output speaker headphones 扬声器 耳机"], ["输入设备", "input microphone 麦克风"]]},
    {id: "notifications", file: "NotificationsPage", text: "通知", symbol: "bell", tint: red, words: [["勿扰模式", "dnd quiet 静音 专注", "quiet"], ["通知历史", "history 清除"]]},
    {id: "keyboard", file: "KeyboardPage", text: "键盘与触控板", symbol: "keyboard", tint: gray, gap: true, words: [["输入法", "ime fcitx pinyin 拼音 中文 shift", "ime"], ["键盘快捷键", "shortcut 快捷键 热键"], ["手势", "gesture trackpad 触控板 三指 四指 滑动"]]},
    {id: "privacy", file: "PrivacyPage", text: "隐私与安全", symbol: "shield", tint: blue, gap: true, words: [["剪贴板历史", "clipboard 复制 粘贴", "clipboard"], ["锁定屏幕", "lock sleep 锁屏 睡眠", "lock"]]},
    {id: "update", file: "UpdatePage", text: "更新与恢复", symbol: "refresh", tint: gray, words: [["软件版本", "update version ubuntu 更新 升级", "versions"], ["诊断", "doctor diagnose 检查 修复", "doctor"], ["撤销本次外观变更", "undo rollback 回退 恢复 还原", "undo"]]}
]
function spoken(text, low) { const r = Pinyin.of(text); return r.full.startsWith(low) || r.head.startsWith(low) }
function find(q) {
    const low = q.toLowerCase(), out = []
    for (const p of pages) {
        const all = [[p.text, p.id, ""], ...p.words]
        for (const [text, words, key] of all) {
            const at = text.toLowerCase().indexOf(low)
            const score = at === 0 ? 3 : at > 0 ? 2.5 : (words || "").toLowerCase().split(/\s+/).some(w => w.startsWith(low)) ? 2 : spoken(text, low) ? 1.5 : 0
            if (score) out.push({page: p, text: text, key: key || "", score: score})
        }
    }
    const seen = new Set()
    return out.sort((a, b) => b.score - a.score).filter(h => !seen.has(h.page.id + h.text) && seen.add(h.page.id + h.text)).slice(0, 12)
}
