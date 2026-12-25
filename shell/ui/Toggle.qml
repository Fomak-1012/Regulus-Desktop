import QtQuick

// 开关。扁宽轨道配胶囊滑块，可点按、拖动与键盘操作。
Item {
    id: root
    property bool checked: false
    property bool busy: false
    signal toggled(bool value)
    implicitWidth: 38; implicitHeight: 18
    activeFocusOnTab: true
    opacity: enabled ? 1 : .42
    Accessible.role: Accessible.CheckBox
    Accessible.checked: checked
    property real place: drag.active ? Math.max(0, Math.min(1, start + drag.translation.x / 16)) : checked ? 1 : 0
    property real start: 0
    Behavior on place { enabled: !drag.active; NumberAnimation { duration: Theme.still ? 0 : 180; easing.type: Easing.OutCubic } }
    Plate {
        anchors.fill: parent
        radius: height / 2; smoothing: 0
        color: Theme.mix(Theme.dark ? Qt.color("#4a4b50") : Qt.color("#d6d6da"), Theme.accent, Math.max(0, Math.min(1, root.place)))
        border: Theme.dark ? "#14ffffff" : "#10000000"; borderWidth: .7
    }
    Plate {
        width: tap.pressed || drag.active ? 25 : 23; height: 14
        x: 2 + (root.width - 4 - width) * root.place; y: 2
        radius: 7; smoothing: 0
        color: "white"
        shadow: .22; shadowSize: 3; shadowY: .8
        Behavior on width { NumberAnimation { duration: Theme.still ? 0 : 160 } }
    }
    Ring { radius: height / 2; smoothing: 0; shown: root.activeFocus }
    TapHandler { id: tap; onTapped: root.toggled(!root.checked) }
    DragHandler {
        id: drag
        target: null; yAxis.enabled: false; dragThreshold: 3
        onActiveChanged: {
            if (active) root.start = root.checked ? 1 : 0
            else { const next = Math.max(0, Math.min(1, root.start + activeTranslation.x / 16)) > .5; if (next !== root.checked) root.toggled(next) }
        }
    }
    Keys.onSpacePressed: root.toggled(!root.checked)
}
