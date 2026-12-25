pragma Singleton
import QtQuick
import Quickshell

// 全部颜色、尺寸、字体与动效的唯一来源。单位为逻辑像素，按 1440×900、150% 调校。
Singleton {
    id: t
    property bool dark: false
    property bool opaque: false     // 降低透明度
    property bool still: false      // 减少动态效果

    // 文字
    readonly property color ink: dark ? "#ebffffff" : "#d9000000"
    readonly property color ink2: dark ? "#8cffffff" : "#80000000"
    readonly property color ink3: dark ? "#4dffffff" : "#42000000"
    readonly property color ink4: dark ? "#24ffffff" : "#1a000000"
    readonly property color glyph: dark ? "#e8edf7" : "#1e2636"       // 符号用不透明色，避免笔画相叠处变深
    // 控制中心、提示条等压暗玻璃上的文字，深浅两版一致
    readonly property color onGlass: "#f5ffffff"
    readonly property color onGlass2: "#b8ffffff"
    readonly property color onGlass3: "#70ffffff"

    // 填充与线条
    readonly property color hair: dark ? "#26ffffff" : "#1f000000"
    readonly property color fill: dark ? "#1cffffff" : "#0f000000"
    readonly property color fill2: dark ? "#2effffff" : "#1a000000"
    readonly property color fill3: dark ? "#47ffffff" : "#29000000"
    readonly property color accent: dark ? "#5b8aee" : "#3767d6"
    readonly property color accentInk: "#ffffff"
    // 菜单与列表的选中底色，左亮右深
    readonly property color pick: dark ? "#5a87ea" : "#6a92ec"
    readonly property color pickEnd: dark ? "#3b64c8" : "#4672da"

    readonly property color select: dark ? "#3a63c4" : "#3767d6"       // 边栏选中

    readonly property color red: dark ? "#ff453a" : "#ff3b30"
    readonly property color orange: dark ? "#ff9f0a" : "#ff9500"
    readonly property color yellow: dark ? "#ffd60a" : "#ffcc00"
    readonly property color green: dark ? "#30d158" : "#34c759"
    readonly property color teal: dark ? "#40c8e0" : "#30b0c7"
    readonly property color indigo: dark ? "#5e5ce6" : "#5856d6"
    readonly property color purple: dark ? "#bf5af2" : "#af52de"
    readonly property color pink: dark ? "#ff375f" : "#ff2d55"
    readonly property color gray: "#8e8e93"

    // 窗口
    readonly property color window: dark ? "#131b2b" : "#fcfdff"
    readonly property color sidebar: dark ? "#0f1624" : "#edf2f9"
    readonly property color card: dark ? "#1b2537" : "#f1f5fb"
    readonly property color control: dark ? "#2b3850" : "#ffffff"
    readonly property color capsule: dark ? "#222f47" : "#ffffff"       // 工具栏上的胶囊按钮
    readonly property color windowEdge: dark ? "#3dffffff" : "#24000000"
    // 窗口按钮：由浅到深三枚星蓝，指针落在关闭上变为暖红；idle 为失焦
    readonly property color close: "#3f66cf"
    readonly property color closeHover: "#e8705f"
    readonly property color minimize: "#a9c8ff"
    readonly property color zoom: "#6f9cf2"
    readonly property color idle: dark ? "#3d4a63" : "#cfd6e1"

    // 字体：拉丁与数字用 Inter，中文由字体配置回落到思源黑体简体
    readonly property string sans: inter.status === FontLoader.Ready ? inter.name : "Inter Variable"
    readonly property string mono: "JetBrainsMono Nerd Font"
    readonly property int tiny: 10
    readonly property int small: 11
    readonly property int note: 12
    readonly property int body: 13
    readonly property int title: 15
    readonly property int large: 17
    readonly property int huge: 22
    FontLoader { id: inter; source: "file://" + (Quickshell.env("REGULUS_HOME") || Quickshell.shellDir + "/..") + "/share/fonts/InterVariable.ttf" }

    // 部件尺寸
    readonly property int bar: 30
    readonly property int barPill: 24
    readonly property int menuRow: 24
    readonly property int menuRadius: 12
    readonly property int windowRadius: 12
    readonly property int dockPlate: 74
    readonly property int dockIcon: 48
    readonly property int dockPitch: 62
    readonly property int dockRadius: 24
    readonly property int dockGap: 8
    readonly property int unit: 64          // 控制中心单元
    readonly property int gap: 12

    // 动效。减少动态效果时只保留必要的淡入淡出
    readonly property int quick: still ? 0 : 130 * pace
    readonly property int calm: still ? 0 : 230 * pace
    readonly property int slow: still ? 0 : 340 * pace
    // 慢放倍率，只在隔离测试中用来截取中间帧
    readonly property real pace: Quickshell.env("REGULUS_TEST") === "1" ? Math.max(1, Number(Quickshell.env("REGULUS_PACE")) || 1) : 1
    readonly property int fade: 120
    readonly property var glide: [0.32, 0.72, 0.0, 1.0, 1.0, 1.0]
    readonly property var settle: [0.22, 1.0, 0.36, 1.0, 1.0, 1.0]
    readonly property real spring: still ? 0 : 1
    function out3(t) { return 1 - Math.pow(1 - Math.max(0, Math.min(1, t)), 3) }
    function out5(t) { return 1 - Math.pow(1 - Math.max(0, Math.min(1, t)), 5) }

    function mix(a, b, k) {
        return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, a.a + (b.a - a.a) * k)
    }
    function veil(c, a) { return Qt.rgba(c.r, c.g, c.b, c.a * a) }

    // 玻璃材质。数值由与参考画面同背景逐区比色得到。
    readonly property var menu: dark
        ? ({tone: "#1b2538", body: .62, ambient: .34, frost: 12, vivid: 1.5, guard: .66, rim: .30, outline: .42, shadow: .34, shadowSize: 22, bezel: 8, depth: 8, solid: "#1b2537"})
        : ({tone: "#eff3f9", body: .77, ambient: .58, frost: 10, vivid: 1.2, guard: .70, rim: .16, outline: .25, shadow: .20, shadowSize: 20, bezel: 8, depth: 8, solid: "#f3f6fb"})
    readonly property var plate: dark
        ? ({tone: "#7486b0", body: .15, ambient: .20, frost: 9, vivid: 1.25, guard: 0, rim: .40, outline: .16, dim: .08, shadow: .20, shadowSize: 22, bezel: 11, depth: 12, solid: "#1b2537"})
        : ({tone: "#ffffff", body: .18, ambient: .15, frost: 9, vivid: 1.3, guard: 0, rim: .52, outline: .10, dim: 0, shadow: .14, shadowSize: 22, bezel: 11, depth: 12, solid: "#e9eef4"})
    readonly property var tile: ({tone: "#4a5672", body: .42, ambient: .30, frost: 6, vivid: 1.9, guard: .52, rim: .62, outline: .05, shadow: .10, shadowSize: 14, bezel: 12, depth: 14, solid: dark ? "#26334c" : "#5d6b7c"})
    readonly property var panel: dark
        ? ({tone: "#1a2336", body: .54, ambient: .34, frost: 13, vivid: 1.6, guard: .68, rim: .42, outline: .34, shadow: .36, shadowSize: 34, bezel: 12, depth: 13, solid: "#1b2537"})
        : ({tone: "#f1f5fb", body: .66, ambient: .46, frost: 12, vivid: 1.35, guard: .72, rim: .34, outline: .16, shadow: .22, shadowSize: 34, bezel: 12, depth: 13, solid: "#f1f5fb"})
    readonly property var halo: ({tone: "#000000", body: 0, frost: 8, dim: 0, feather: 64})
}
