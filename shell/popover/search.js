.pragma library
.import "../core/pinyin.js" as Pinyin

// 匹配得分：完整相同 > 前缀 > 词首 > 包含 > 拼音 > 首字母。0 表示不匹配。
const cache = new Map()
function reading(text) { let r = cache.get(text); if (!r) { r = Pinyin.of(text); cache.set(text, r); if (cache.size > 4000) cache.clear() } return r }
function score(text, query, extra) {
    if (!query) return 1
    const t = text.toLowerCase(), q = query.toLowerCase().trim()
    if (!q) return 1
    if (t === q) return 100
    if (t.startsWith(q)) return 90 - Math.min(20, t.length - q.length)
    const at = t.indexOf(q)
    if (at > 0) return /[\s\-_./“（(]/.test(t[at - 1]) ? 68 : 58
    if (/^[a-z0-9' ]+$/.test(q)) {
        const p = q.replace(/[' ]/g, ""), r = reading(text)
        if (r.full.startsWith(p)) return 78 - Math.min(14, r.full.length - p.length)
        if (p.length > 1 && r.head.startsWith(p)) return 66
        if (p.length > 2 && r.full.includes(p)) return 44
        if (p.length > 1 && r.head.includes(p)) return 38
    }
    if (extra) { const e = extra.toLowerCase(); if (e.split(/[\s;,]+/).some(w => w.startsWith(q))) return 50; if (q.length > 2 && e.includes(q)) return 30 }
    // 多个词分别命中
    const words = q.split(/\s+/)
    if (words.length > 1 && words.every(w => t.includes(w) || (extra ?? "").toLowerCase().includes(w))) return 46
    return 0
}

// 本机算式。只接受数字、运算符与少量函数，逐字解析，不执行代码。
function calculate(text) {
    const s = text.replace(/\s+/g, "").replace(/×/g, "*").replace(/÷/g, "/").replace(/（/g, "(").replace(/）/g, ")").replace(/，/g, "").replace(/π/g, "pi").replace(/=$/, "")
    if (!/\d|pi/.test(s) || !/[-+*/^%()]|sqrt|sin|cos|tan|ln|log|exp/.test(s.slice(1)) || s.length > 80) return null
    let i = 0
    const f = {sqrt: Math.sqrt, sin: Math.sin, cos: Math.cos, tan: Math.tan, ln: Math.log, log: Math.log10, exp: Math.exp, abs: Math.abs}
    const fail = () => { throw 0 }
    function atom() {
        if (s[i] === "(") { i++; const v = sum(); if (s[i++] !== ")") fail(); return v }
        if (s[i] === "-") { i++; return -power() }
        if (s[i] === "+") { i++; return power() }
        const m = /^(\d+\.?\d*(e[-+]?\d+)?|\.\d+(e[-+]?\d+)?)/i.exec(s.slice(i))
        if (m) { i += m[0].length; return parseFloat(m[0]) }
        const w = /^[a-z]+/.exec(s.slice(i))
        if (!w) fail()
        i += w[0].length
        if (w[0] === "pi") return Math.PI
        if (w[0] === "e") return Math.E
        if (!f[w[0]] || s[i] !== "(") fail()
        return f[w[0]](atom())
    }
    function power() { let v = atom(); while (s[i] === "%") { i++; v /= 100 } if (s[i] === "^") { i++; v = Math.pow(v, power()) } return v }
    function product() { let v = power(); while (s[i] === "*" || s[i] === "/") { const o = s[i++], r = power(); v = o === "*" ? v * r : v / r } return v }
    function sum() { let v = product(); while (s[i] === "+" || s[i] === "-") { const o = s[i++], r = product(); v = o === "+" ? v + r : v - r } return v }
    try { const v = sum(); return i === s.length && isFinite(v) ? String(parseFloat(v.toPrecision(12))) : null } catch (e) { return null }
}
