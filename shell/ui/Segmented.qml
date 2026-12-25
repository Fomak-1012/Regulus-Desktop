import QtQuick

// 分段选择。选中底随选择滑动，可中断。
Item {
    id: root
    property var model: []              // [{text, value, symbol}]
    property var value
    property real cell: 0
    signal picked(var value)
    readonly property int index: Math.max(0, model.findIndex(m => m.value === value))
    implicitHeight: 26
    implicitWidth: (cell || widest + 24) * model.length + 4
    readonly property real widest: { let w = 0; for (let i = 0; i < metrics.count; i++) w = Math.max(w, metrics.itemAt(i)?.implicitWidth ?? 0); return w }
    activeFocusOnTab: true
    readonly property real unit: (width - 4) / Math.max(1, model.length)
    Repeater { id: metrics; model: root.model; Label { required property var modelData; visible: false; text: modelData.text ?? "" } }
    Plate { anchors.fill: parent; radius: height / 2; smoothing: 0; color: Theme.dark ? "#24ffffff" : "#12000000" }
    Plate {
        width: root.unit; height: parent.height - 4; y: 2
        x: 2 + root.index * root.unit
        radius: height / 2; smoothing: 0
        color: Theme.dark ? "#6b6c72" : "white"
        shadow: Theme.dark ? .2 : .14; shadowSize: 4; shadowY: 1
        Behavior on x { NumberAnimation { duration: Theme.calm; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
    }
    Ring { radius: height / 2; smoothing: 0; shown: root.activeFocus }
    Row {
        x: 2; height: parent.height
        Repeater {
            model: root.model
            Item {
                required property var modelData
                required property int index
                width: root.unit; height: parent.height
                Row {
                    anchors.centerIn: parent; spacing: 5
                    Symbol { visible: !!modelData.symbol; name: modelData.symbol ?? ""; size: 14; anchors.verticalCenter: parent.verticalCenter }
                    Label { visible: !!modelData.text; text: modelData.text ?? ""; weight: root.index === index ? Font.Medium : Font.Normal }
                }
                TapHandler { onTapped: root.picked(modelData.value) }
            }
        }
    }
    Keys.onLeftPressed: if (index > 0) picked(model[index - 1].value)
    Keys.onRightPressed: if (index < model.length - 1) picked(model[index + 1].value)
}
