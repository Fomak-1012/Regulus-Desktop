import QtQuick

// 窗口右上角的三枚按钮，由浅到深为最小化、缩放、关闭。指针靠近时同时显示字形，落在关闭上变为暖红，窗口失去焦点后变灰。
Item {
    id: root
    property bool active: true
    property bool canMinimize: true
    property bool canZoom: true
    signal closed
    signal minimized
    signal zoomed
    implicitWidth: 60; implicitHeight: 14
    HoverHandler { id: near; margin: 5 }
    Repeater {
        model: [{tint: Theme.minimize, glyph: "minus", name: "最小化", on: root.canMinimize}, {tint: Theme.zoom, glyph: "square", name: "缩放", on: root.canZoom}, {tint: Theme.close, glyph: "close", name: "关闭", on: true}]
        Item {
            id: lamp
            required property var modelData
            required property int index
            readonly property bool usable: modelData.on
            readonly property bool lit: usable && (root.active || near.hovered)
            readonly property color tint: index === 2 && over.hovered ? Theme.closeHover : modelData.tint
            x: index * 23; width: 14; height: 14
            Plate { anchors.fill: parent; radius: 7; smoothing: 0; color: lamp.lit ? (press.pressed ? Qt.darker(lamp.tint, 1.22) : lamp.tint) : Theme.idle; border: lamp.lit ? "#24000000" : Theme.dark ? "#16ffffff" : "#16000000"; borderWidth: .6 }
            Symbol { visible: near.hovered && lamp.usable; name: lamp.modelData.glyph; size: 9.5; weight: 1.7; color: "#cc0d1c40"; anchors.centerIn: parent }
            HoverHandler { id: over }
            TapHandler { id: press; enabled: lamp.usable; margin: 4; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: [root.minimized, root.zoomed, root.closed][lamp.index]() }
            Accessible.role: Accessible.Button; Accessible.name: modelData.name
        }
    }
}
