import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ui
import qs.core

// 快速预览。内容由桥接解析，窗口按内容取合适大小；方向键交回文件管理器移动选中项。
FloatingWindow {
    id: win
    readonly property var file: Desk.previewed ?? last
    property var last: ({name: "", kind: "other"})
    Connections { target: Desk; function onPreviewedChanged() { if (Desk.previewed) { win.last = Desk.previewed; win.moved = true; win.settle() } } }
    title: file.name || "快速预览"
    readonly property bool active: stage.Window.active
    readonly property var self: ToplevelManager.toplevels.values.find(w => w.appId === "org.regulus.desk" && w.title === win.title) ?? null
    // 标题随文件变化，地址保持不变
    property string address: ""
    onSelfChanged: if (self) { const a = Apps.address(self); if (a) address = a; if (moved) settle() }
    property bool moved: false
    color: Lens.reduced ? Theme.card : Theme.dark ? "#d626282c" : "#d9f3f6fa"
    surfaceFormat.opaque: false
    minimumSize: Qt.size(360, 200)
    onVisibleChanged: if (!visible) Desk.closePreview()
    Component.onCompleted: { if (Desk.previewed) last = Desk.previewed; const s = measure(last); implicitWidth = s.width; implicitHeight = s.height }

    // —— 尺寸 ——
    readonly property var monitor: Hyprland.focusedMonitor
    function measure(f) {
        const W = (monitor ? monitor.width / monitor.scale : 1440) * .72, H = (monitor ? monitor.height / monitor.scale : 900) - Theme.bar - Theme.dockPlate - 60, k = monitor?.scale || 1.5
        const box = (w, h) => Qt.size(Math.round(Math.max(420, Math.min(W, w))), Math.round(Math.max(220, Math.min(H, h))))
        if (f.error) return box(460, 260)
        if (f.kind === "image") { const w = f.width / k, h = f.height / k, s = Math.min(1, (W - 10) / w, (H - 46) / h, 3); return box(w * s + 10, h * s + 46) }
        if (f.kind === "pdf") return box(Math.max(640, (H - 46) * f.width / f.height + 30), H)
        if (f.kind === "table") return box(Math.max(560, (f.columns?.length ?? 4) * 128 + 30), 46 + 27 * ((f.rows?.length ?? 1) + 2))
        if (f.kind === "text" || f.kind === "code") return box(720, Math.max(320, 90 + ((f.text ?? "").split("\n", 60).length) * 19))
        return box(480, 236)
    }
    function settle() {
        const a = address || self && Apps.address(self); if (!a || !monitor) return
        moved = false
        const s = measure(file), W = monitor.width / monitor.scale, H = monitor.height / monitor.scale
        Hyprland.dispatch(`resizewindowpixel exact ${s.width} ${s.height},${a}`)
        Hyprland.dispatch(`movewindowpixel exact ${Math.round(monitor.x + (W - s.width) / 2)} ${Math.round(monitor.y + Theme.bar + (H - Theme.bar - Theme.dockPlate - 8 - s.height) / 2)},${a}`)
    }
    readonly property var opener: ({pdf: "文稿阅读", image: "图片查看", text: "文本编辑", code: "文本编辑", document: "文稿", sheet: "表格", slides: "演示文稿", table: "表格", folder: "文件管理"})[file.kind] ?? "默认应用"

    FocusScope {
        id: stage
        anchors.fill: parent
        focus: true
        HoverHandler { onHoveredChanged: if (hovered) Hyprland.refreshToplevels() }
        Keys.onPressed: e => {
            const mod = e.modifiers & (Qt.ControlModifier | Qt.MetaModifier), v = body.item
            e.accepted = true
            if (e.key === Qt.Key_Escape && v?.searching) v.stopSearch()
            else if (e.key === Qt.Key_Escape || e.key === Qt.Key_Space || mod && e.key === Qt.Key_W) Desk.closePreview()
            else if (mod && e.key === Qt.Key_F && v?.startSearch) v.startSearch()
            else if (mod && (e.key === Qt.Key_Equal || e.key === Qt.Key_Plus) && v?.scaleBy) v.scaleBy(1.25)
            else if (mod && e.key === Qt.Key_Minus && v?.scaleBy) v.scaleBy(.8)
            else if (mod && e.key === Qt.Key_0 && v?.scaleBy) v.scaleBy(0)
            else if (mod && e.key === Qt.Key_C && v?.copy) v.copy()
            else if (mod && e.key === Qt.Key_O) win.launch()
            else if (e.key === Qt.Key_PageDown && v?.turn) v.turn(1)
            else if (e.key === Qt.Key_PageUp && v?.turn) v.turn(-1)
            else if (e.key === Qt.Key_Home && v?.turn) v.turn(-1e6)
            else if (e.key === Qt.Key_End && v?.turn) v.turn(1e6)
            else if (!mod && [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].includes(e.key)) Bridge.send("preview.step", {[Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down"}[e.key])
            else e.accepted = false
            if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) Menus.byKeys = true
        }

        // —— 标题栏 ——
        component Tool: Item {
            id: tool
            property string glyph
            property string name
            property bool on: false
            signal clicked
            width: 30; height: 28
            Plate { anchors.fill: parent; radius: 8; color: press.pressed || tool.on ? Theme.fill2 : Theme.fill; visible: near.hovered || press.pressed || tool.on }
            Symbol { name: tool.glyph; size: 17; color: tool.on ? Theme.accent : Theme.glyph; anchors.centerIn: parent }
            HoverHandler { id: near }
            TapHandler { id: press; onTapped: tool.clicked() }
            readonly property bool hovered: near.hovered
            Accessible.role: Accessible.Button; Accessible.name: name
        }
        Item {
            id: head
            width: parent.width; height: 40; z: 5
            DragHandler { target: null; onActiveChanged: if (active) win.startSystemMove() }
            TapHandler { onDoubleTapped: if (win.self) Desk.zoomWindow(win.self) }
            Lights { id: lights; x: parent.width - width - 13; y: 13; active: win.active; onClosed: Desk.closePreview(); onMinimized: if (win.self) Apps.minimize(win.self); onZoomed: if (win.self) Desk.zoomWindow(win.self) }
            Label { x: 14; width: tools.x - 24; height: 40; text: win.file.name; size: 14; weight: Font.Bold; color: Theme.dark ? "#e6ffffff" : "#cc101820"; opacity: win.active ? 1 : .6; elide: Text.ElideMiddle }
            Row {
                id: tools
                anchors { right: lights.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
                spacing: 2
                Repeater { model: body.item?.tools ?? []; Tool { required property var modelData; glyph: modelData.glyph; name: modelData.name; on: !!modelData.on; onClicked: modelData.act() } }
                Item { width: 6; height: 1 }
                Button { capsule: true; implicitHeight: 28; text: `用“${win.opener}”打开`; visible: !!win.file.path; onClicked: win.launch(); anchors.verticalCenter: parent.verticalCenter }
            }
        }

        // —— 内容 ——
        Item {
            id: frame
            x: 5; y: 40; width: parent.width - 10; height: parent.height - 45
            Loader {
                id: body
                anchors.fill: parent
                readonly property string sort: win.file.error ? "Blank" : ({pdf: "Paper", image: "Picture", table: "Sheet", text: "Prose", code: "Prose"})[win.file.kind] ?? "Blank"
                // 同类文件切换时重建内容，避免上一份的滚动位置与缩放残留
                property string key: sort + "|" + (win.file.path ?? "") + "|" + (win.file.time ?? 0)
                onKeyChanged: load()
                Component.onCompleted: load()
                function load() { setSource(sort + ".qml", {file: win.file, win: win}) }
            }
        }
    }
    function launch() { const f = file; if (!f.path) return; if (body.item?.launch) body.item.launch(); else Bridge.send("open", f.path); Desk.closePreview() }
}
