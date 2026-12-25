import QtQuick
import QtQuick.Window

// 一块折射玻璃。合成器插件可用时只登记几何与材质，由插件对真实背景折射。
// 插件缺失时退回到合成器模糊与本地高光，减少透明度时使用不透明底色。
Item {
    id: root
    property var preset: ({})
    property real radius: 20
    property real smoothing: 1
    property color tone: preset.tone ?? "#ffffff"
    property real body: preset.body ?? .2             // 底色浓度
    property real frost: preset.frost ?? 8            // 模糊，逻辑像素
    property real vivid: preset.vivid ?? 1.5          // 背景饱和度
    property real rim: preset.rim ?? .6
    property real guard: preset.guard ?? 0            // 最低对比，0 为不干预
    property real bezel: preset.bezel ?? 12           // 折射带宽
    property real depth: preset.depth ?? 12           // 折射深度
    property real shadow: preset.shadow ?? .18
    property real shadowSize: preset.shadowSize ?? 24
    property real feather: preset.feather ?? 0
    property real ambient: preset.ambient ?? 0        // 底色吸收环境色
    property real outline: preset.outline ?? 0        // 轮廓外侧的细暗边
    property real dim: preset.dim ?? 0                // 压暗背景
    property real ceiling: 0                          // 羽化背景不越过的上缘，窗口坐标
    property real lift: 0                             // 按压时整体提亮
    property color solid: preset.solid ?? tone        // 减少透明度时的底色
    property real cover: 0                            // 盖在同一窗口的文字上时补一层底色，避免透字
    readonly property bool lensed: Lens.active && !Lens.reduced && slot >= 0
    property var strip: null
    property int slot: -1
    default property alias content: inner.data

    function join() {
        const next = Lens.find(Window.window)
        if (next === strip) return
        leave()
        if (next) { strip = next; slot = next.take(root); track() }
    }
    function leave() {
        if (strip) strip.give(root)
        strip = null
        slot = -1
    }
    // 每帧同步前读取最终位置，任何上层位移和缩放都会进入同一帧。
    property rect placed: Qt.rect(0, 0, 0, 0)
    property real shown: 1
    function track() {
        if (!strip) return
        const a = root.mapToItem(null, 0, 0), b = root.mapToItem(null, width, height)
        const r = Qt.rect(a.x, a.y, b.x - a.x, b.y - a.y)
        if (r.x !== placed.x || r.y !== placed.y || r.width !== placed.width || r.height !== placed.height) placed = r
        let o = visible ? 1 : 0
        for (let i = root; i && o > 0; i = i.parent) o *= i.opacity
        if (o !== shown) shown = o
    }
    onVisibleChanged: track()
    Component.onCompleted: join()
    Component.onDestruction: leave()
    Window.onWindowChanged: join()
    Connections {
        target: Lens
        function onStripsChanged() { root.join() }
    }
    Connections {
        target: root.Window.window
        function onAfterAnimating() { root.track() }
    }
    ShaderEffect {
        parent: root.strip
        visible: root.lensed
        x: root.strip ? (2 + root.slot * 20) / root.strip.ratio : 0
        width: root.strip ? 20 / root.strip.ratio : 0
        height: 4
        blending: false
        fragmentShader: "beacon.qsb"
        readonly property real grow: root.width > 0 ? root.placed.width / root.width : 1
        property vector4d rect: Qt.vector4d(root.placed.x, root.placed.y, Math.max(0, root.placed.width), Math.max(0, root.placed.height))
        property vector4d tone: Qt.vector4d(root.tone.r, root.tone.g, root.tone.b, root.body)
        property vector4d form: Qt.vector4d(root.radius * grow, root.smoothing, root.shown, root.feather)
        property vector4d light: Qt.vector4d(root.frost, root.vivid, root.rim, root.guard)
        property vector4d edge: Qt.vector4d(root.bezel, root.depth, root.shadow, root.shadowSize)
        property vector4d mood: Qt.vector4d(root.ambient, root.outline, root.dim, root.lift)
        property vector4d rest: Qt.vector4d(root.ceiling, 0, 0, 0)
    }
    Loader {
        anchors.fill: parent
        active: !root.lensed && root.feather === 0
        sourceComponent: Plate {
            radius: root.radius
            smoothing: root.smoothing
            readonly property real strength: Lens.reduced ? 1 : Math.max(.62, root.body + .3)
            color: Lens.reduced ? root.solid : Qt.rgba(root.tone.r, root.tone.g, root.tone.b, strength)
            gloss: root.rim * (Lens.reduced ? .5 : .8)
            shadow: root.shadow
            shadowSize: root.shadowSize
        }
    }
    Loader {
        anchors.fill: parent
        active: root.cover > 0 && root.lensed
        sourceComponent: Plate { radius: root.radius; smoothing: root.smoothing; color: root.solid; opacity: root.cover; gloss: root.rim }
    }
    Item { id: inner; anchors.fill: parent }
}
