.pragma library
// 概览布局。按纵向中心分行、横向中心排序，保持原有方位；取让窗口最大的行数。
// list：[{key, x, y, w, h}]，area：{x, y, w, h}；返回 key → {x, y, k}
function sum(l) { return l.reduce((a, b) => a + b, 0) }
function rows(list, n) {
    const by = list.slice().sort((a, b) => a.y + a.h / 2 - b.y - b.h / 2 || a.x - b.x), out = []
    for (let i = 0, at = 0; i < n; i++) { const c = Math.ceil((by.length - at) / (n - i)); out.push(by.slice(at, at + c).sort((a, b) => a.x + a.w / 2 - b.x - b.w / 2)); at += c }
    return out
}
function arrange(list, area, gap, cap) {
    let best = null
    for (let n = 1; n <= Math.min(list.length, 5); n++) {
        const r = rows(list, n), h = r.map(l => Math.max(...l.map(w => w.h)))
        const k = Math.min(cap, (area.h - gap * 1.25 * (n - 1)) / sum(h), ...r.map(l => (area.w - gap * (l.length - 1)) / sum(l.map(w => w.w))))
        if (!best || k > best.k * 1.03) best = {k: k, r: r, h: h}
    }
    const out = {}
    if (!best) return out
    const k = best.k, high = sum(best.h) * k + gap * 1.25 * (best.r.length - 1)
    let y = area.y + (area.h - high) / 2
    best.r.forEach((l, i) => {
        const room = best.h[i] * k, wide = sum(l.map(w => w.w)) * k + gap * (l.length - 1)
        let x = area.x + (area.w - wide) / 2
        for (const w of l) { out[w.key] = {x: x, y: y + (room - w.h * k) / 2, k: k}; x += w.w * k + gap }
        y += room + gap * 1.25
    })
    return out
}
// 方向键：在给定方向上取最近的窗口，优先同行同列
function next(list, from, dx, dy) {
    let best = null, low = Infinity
    for (const w of list) {
        if (w === from) continue
        const x = w.cx - from.cx, y = w.cy - from.cy, along = x * dx + y * dy, off = Math.abs(x * dy) + Math.abs(y * dx)
        if (along < 8) continue
        const cost = along + off * 2.2
        if (cost < low) { low = cost; best = w }
    }
    return best
}
