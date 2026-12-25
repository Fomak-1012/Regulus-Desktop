pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// 图标查找。项目图标主题优先，其次为系统图标，缺失时给出中性回退。
Singleton {
    id: root
    readonly property string base: (Quickshell.env("REGULUS_HOME") || Quickshell.shellDir + "/..") + "/share/icons/Regulus/"
    // 由图标生成器写出的清单：自绘图标、第三方图标在底板上的比例
    property var sizes: [16, 24, 32, 48, 64, 96, 128, 256]
    property var art: ({})
    property var brands: ({})
    property var inset: ({})
    FileView {
        path: root.base + "manifest.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try { const m = JSON.parse(text()); root.sizes = m.sizes ?? root.sizes; root.brands = m.brands ?? {}; root.inset = m.inset ?? {}; root.art = m.art ?? {} }
            catch (e) { console.warn("图标清单无法读取，使用系统图标") }
        }
    }
    // pixels 为画布需要的物理像素
    function resolve(name, pixels) {
        if (!name) return {kind: "none", source: "", scale: 1}
        const own = art[name]
        if (own) {
            const size = sizes.find(s => s >= pixels - 1) ?? sizes[sizes.length - 1]
            return {kind: "art", source: "file://" + base + size + "/" + own + ".png", inset: inset[own.split("/")[0]] ?? 824 / 1024}
        }
        const path = name.startsWith("/") ? "file://" + name : name.includes("://") ? name : Quickshell.iconPath(name, true)
        const b = brands[name] ?? {}
        return {kind: b.plain ? "plain" : "tile", source: path, scale: b.scale ?? .76, dark: !!b.dark, inset: 1}
    }
}
