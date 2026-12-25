.pragma library
.import "readings.js" as Readings
const map = (() => { const m = {}; for (const g of Readings.table.split(" ")) { const k = g.match(/^[a-z]+/)[0]; for (const c of g.slice(k.length)) m[c] = k } return m })()
// 返回 {full: "keyan", head: "ky"}，非汉字原样小写保留
function of(text) {
    let full = "", head = ""
    for (const c of text.toLowerCase()) { const p = map[c]; full += p ?? c; head += p ? p[0] : /[a-z0-9]/.test(c) ? c : "" }
    return {full: full.replace(/\s+/g, ""), head: head}
}
