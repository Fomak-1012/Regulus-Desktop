.pragma library
// 标注几何，单位为图片像素，与 system/capture.py 的 draw() 使用同一套公式。

const N = v => Math.round(v * 100) / 100
function arrow(m) {
    const [x0, y0] = m.from, [x1, y1] = m.to, len = Math.hypot(x1 - x0, y1 - y0), a = Math.atan2(y1 - y0, x1 - x0), head = Math.min(len * .6, m.width * 4.6 + 10)
    if (len <= 1) return {line: "", tip: ""}
    const p = t => `${N(x1 - Math.cos(a + t) * head)} ${N(y1 - Math.sin(a + t) * head)}`
    return {line: `M${N(x0)} ${N(y0)}L${N(x1 - Math.cos(a) * head * .7)} ${N(y1 - Math.sin(a) * head * .7)}`, tip: `M${N(x1)} ${N(y1)}L${p(.46)}L${p(-.46)}Z`}
}
function norm(r) { return [Math.min(r[0], r[0] + r[2]), Math.min(r[1], r[1] + r[3]), Math.abs(r[2]), Math.abs(r[3])] }
function box(m) {
    const [x, y, w, h] = norm(m.rect), r = Math.min(w / 2, h / 2, m.width * 1.5)
    if (w <= 1 || h <= 1) return ""
    return `M${N(x + r)} ${N(y)}H${N(x + w - r)}A${N(r)} ${N(r)} 0 0 1 ${N(x + w)} ${N(y + r)}V${N(y + h - r)}A${N(r)} ${N(r)} 0 0 1 ${N(x + w - r)} ${N(y + h)}H${N(x + r)}A${N(r)} ${N(r)} 0 0 1 ${N(x)} ${N(y + h - r)}V${N(y + r)}A${N(r)} ${N(r)} 0 0 1 ${N(x + r)} ${N(y)}Z`
}
function ellipse(m) {
    const [x, y, w, h] = norm(m.rect)
    return w > 1 && h > 1 ? `M${N(x)} ${N(y + h / 2)}A${N(w / 2)} ${N(h / 2)} 0 1 1 ${N(x + w)} ${N(y + h / 2)}A${N(w / 2)} ${N(h / 2)} 0 1 1 ${N(x)} ${N(y + h / 2)}Z` : ""
}
function pen(m) {
    const p = m.points; if (!p.length) return ""
    let d = `M${N(p[0][0])} ${N(p[0][1])}`
    if (p.length === 1) return d + `l0.01 0`
    for (let i = 1; i < p.length; i++) { const a = p[i], b = p[i + 1] ?? p[p.length - 1]; d += `Q${N(a[0])} ${N(a[1])} ${N((a[0] + b[0]) / 2)} ${N((a[1] + b[1]) / 2)}` }
    return d
}
// 遮盖向外取整，与导出一致
function cover(m, W, H) { const [x, y, w, h] = norm(m.rect), l = Math.max(0, Math.floor(x)), t = Math.max(0, Math.floor(y)); return [l, t, Math.min(W, Math.ceil(x + w)) - l, Math.min(H, Math.ceil(y + h)) - t] }
function useful(m) {
    if (m.kind === "arrow") return Math.hypot(m.to[0] - m.from[0], m.to[1] - m.from[1]) > 8
    if (m.kind === "pen") return m.points.length > 0
    if (m.kind === "text") return !!m.text.trim()
    return Math.abs(m.rect[2]) > 4 && Math.abs(m.rect[3]) > 4
}
function distance(px, py, a, b) { const dx = b[0] - a[0], dy = b[1] - a[1], l = dx * dx + dy * dy, t = l ? Math.max(0, Math.min(1, ((px - a[0]) * dx + (py - a[1]) * dy) / l)) : 0; return Math.hypot(px - a[0] - t * dx, py - a[1] - t * dy) }
// 点按命中，near 为容差；文字需要实际尺寸
function hit(m, x, y, near, size) {
    if (m.kind === "arrow") return distance(x, y, m.from, m.to) < near + m.width
    if (m.kind === "pen") return m.points.some((p, i) => distance(x, y, p, m.points[i + 1] ?? p) < near + m.width / 2)
    if (m.kind === "text") return x > m.at[0] - near && y > m.at[1] - near && x < m.at[0] + (size?.w ?? 40) + near && y < m.at[1] + (size?.h ?? 40) + near
    const [l, t, w, h] = norm(m.rect)
    const inside = x > l - near && x < l + w + near && y > t - near && y < t + h + near
    if (m.kind === "redact") return inside
    return inside && !(x > l + near + m.width && x < l + w - near - m.width && y > t + near + m.width && y < t + h - near - m.width)
}
function moved(m, dx, dy) {
    const n = Object.assign({}, m)
    if (m.kind === "arrow") { n.from = [m.from[0] + dx, m.from[1] + dy]; n.to = [m.to[0] + dx, m.to[1] + dy] }
    else if (m.kind === "pen") n.points = m.points.map(p => [p[0] + dx, p[1] + dy])
    else if (m.kind === "text") n.at = [m.at[0] + dx, m.at[1] + dy]
    else n.rect = [m.rect[0] + dx, m.rect[1] + dy, m.rect[2], m.rect[3]]
    return n
}
function bounds(m, size) {
    if (m.kind === "arrow") return norm([m.from[0], m.from[1], m.to[0] - m.from[0], m.to[1] - m.from[1]])
    if (m.kind === "pen") { const xs = m.points.map(p => p[0]), ys = m.points.map(p => p[1]), l = Math.min(...xs), t = Math.min(...ys); return [l, t, Math.max(...xs) - l, Math.max(...ys) - t] }
    if (m.kind === "text") return [m.at[0], m.at[1], size?.w ?? 40, size?.h ?? 40]
    return norm(m.rect)
}
