.pragma library
// 大小与时间的统一写法。大小按 1000 进位，与文件管理一致。
function size(n) {
    if (n === null || n === undefined) return "--"
    if (n < 1000) return n + " 字节"
    const units = ["KB", "MB", "GB", "TB"]
    let i = -1
    do { n /= 1000; i++ } while (n >= 999.5 && i < 3)
    return (i && n < 100 ? n.toFixed(1).replace(/\.0$/, "") : String(Math.round(n))) + " " + units[i]
}
function clock(d) { return d.getHours() + ":" + String(d.getMinutes()).padStart(2, "0") }
function time(seconds) {
    const d = new Date(seconds * 1000), now = new Date()
    const days = Math.round((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 864e5)
    if (days === 0) return "今天 " + clock(d)
    if (days === 1) return "昨天 " + clock(d)
    return (d.getFullYear() === now.getFullYear() ? "" : d.getFullYear() + "年") + (d.getMonth() + 1) + "月" + d.getDate() + "日 " + clock(d)
}
