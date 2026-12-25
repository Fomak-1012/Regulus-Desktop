import QtQuick
import qs.ui
import qs.core

// 菜单栏右侧的一项。按下立即显示高亮，面板打开期间保持。
Item {
    id: root
    property string panel               // 对应的浮层
    property string symbol
    property string tip
    property real glyph: 16
    property bool open: panel !== "" && (Desk.popup === "panel" && Desk.detail.kind === panel || Desk.popup === panel)
    property color ink: "white"
    property real pad: 10.5
    default property alias content: slot.data
    property color dot: "transparent"
    signal hit
    height: parent?.height ?? 30
    width: Math.max(26, (symbol ? glyph : slot.childrenRect.width) + pad * 2)
    Accessible.role: Accessible.Button
    Accessible.name: tip
    Plate {
        anchors.centerIn: parent
        width: parent.width; height: Theme.barPill; radius: height / 2; smoothing: 0
        color: root.ink.hslLightness > .5 ? "#30ffffff" : "#1f000000"
        opacity: root.open || tap.pressed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 90 } }
    }
    Symbol { visible: !!root.symbol; name: root.symbol; size: root.glyph; color: root.ink; weight: 1.06; anchors.centerIn: parent }
    Rectangle { visible: root.dot.a > 0; width: 6; height: 6; radius: 3; color: root.dot; x: root.width / 2 + 5; y: 6 }
    Item { id: slot; width: childrenRect.width; height: parent.height; anchors.centerIn: parent }
    TapHandler {
        id: tap
        acceptedButtons: Qt.LeftButton
        gesturePolicy: TapHandler.WithinBounds
        onTapped: {
            if (!root.panel) { root.hit(); return }
            if (root.open && Date.now() - over.since < 450) return    // 悬停刚切换过来，这次点按不再收起
            const spot = Menus.locate(root, root.width / 2, root.height)
            if (["center", "history", "launcher"].includes(root.panel)) Desk.show(root.panel, {x: spot.x, screen: spot.screen})
            else Desk.show("panel", {kind: root.panel, x: spot.x, screen: spot.screen})
        }
    }
    // 已有面板打开时，悬停切换到相邻面板
    HoverHandler { id: over; property real since: 0; onHoveredChanged: if (hovered && root.panel && !root.open && Desk.popup === "panel" && root.panel !== "launcher" && root.panel !== "center" && root.panel !== "history") { since = Date.now(); const s = Menus.locate(root, root.width / 2, 0); Desk.show("panel", {kind: root.panel, x: s.x, screen: s.screen, keep: true}) } }
}
