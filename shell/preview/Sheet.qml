import QtQuick
import qs.ui
import qs.core

// 表格。首行作为表头固定在上方，左右滚动时一起移动。
Item {
    id: root
    required property var file
    required property var win
    property real zoom: 1
    readonly property int rowHeight: Math.round(27 * zoom)
    readonly property var tools: [{glyph: "minus", name: "缩小", act: () => scaleBy(.8)}, {glyph: "plus", name: "放大", act: () => scaleBy(1.25)}]
    readonly property var columns: file.columns ?? []
    readonly property var rows: file.rows ?? []
    function measure(s) { let n = 0; for (const c of String(s)) n += c > "\u2e80" ? 13 : 7.4; return n }
    readonly property var widths: columns.map((c, i) => { let w = measure(c) * 1.08; for (let r = 0; r < Math.min(rows.length, 80); r++) w = Math.max(w, measure(rows[r][i] ?? "")); return Math.max(56, Math.min(280, w + 26)) })
    readonly property var numeric: columns.map((c, i) => { let n = 0, all = 0; for (let r = 0; r < Math.min(rows.length, 40); r++) { const v = rows[r][i]; if (v === "") continue; all++; if (/^[-+]?[\d.,]+([eE][-+]?\d+)?%?$/.test(v)) n++ } return all > 0 && n / all > .8 })
    readonly property real total: (widths.reduce((a, b) => a + b, 0) + 40) * zoom
    function scrollTo(y) { list.contentY = list.originY + Math.max(0, Math.min(list.count * rowHeight - list.height, y)) }
    function turn(n) { scrollTo(list.contentY - list.originY + n * Math.max(rowHeight, list.height - rowHeight)) }
    function scaleBy(k) {
        // 记住左上角的列偏移和行号。改变行高后，ListView 的原点也可能改变。
        const x = side.contentX / zoom, row = (list.contentY - list.originY) / rowHeight
        zoom = k === 0 ? 1 : Math.max(.7, Math.min(2.4, zoom * k))
        list.forceLayout()
        side.contentX = Math.max(0, Math.min(side.contentWidth - side.width, x * zoom))
        scrollTo(row * rowHeight)
    }
    Plate { anchors.fill: parent; radius: 13; color: Theme.window }
    Flickable {
        id: side
        anchors { fill: parent; bottomMargin: 28 }
        contentWidth: Math.max(width, root.total); clip: true; boundsBehavior: Flickable.StopAtBounds; flickableDirection: Flickable.HorizontalFlick
        component Cells: Row {
            property var cells: []
            property bool bold: false
            x: 40 * root.zoom
            Repeater {
                model: parent.cells
                Label {
                    required property var modelData
                    required property int index
                    width: (root.widths[index] ?? 80) * root.zoom; height: root.rowHeight; leftPadding: 10 * root.zoom; rightPadding: 12 * root.zoom
                    text: modelData; size: 12.5 * root.zoom; weight: parent.bold ? Font.DemiBold : Font.Normal; digits: true
                    horizontalAlignment: root.numeric[index] ? Text.AlignRight : Text.AlignLeft
                }
            }
        }
        Item { id: top_; width: side.contentWidth; height: root.rowHeight + Math.round(3 * root.zoom); Cells { y: 2 * root.zoom; cells: root.columns; bold: true } Hair { y: parent.height; x: 10; width: parent.width - 20 } }
        ListView {
            id: list
            y: top_.height + 1; width: side.contentWidth; height: side.height - y
            model: root.rows.length; clip: true; boundsBehavior: Flickable.StopAtBounds; flickableDirection: Flickable.VerticalFlick
            delegate: Item {
                required property int index
                width: list.width; height: root.rowHeight
                Rectangle { x: 6; width: parent.width - 12; height: parent.height; radius: 6; color: index % 2 ? "transparent" : Theme.dark ? "#0affffff" : "#08000000" }
                Label { width: 34 * root.zoom; height: parent.height; horizontalAlignment: Text.AlignRight; text: index + 1; size: 11 * root.zoom; color: Theme.ink3; digits: true }
                Cells { cells: root.rows[index] }
            }
        }
    }
    PinchHandler { target: null; onScaleChanged: d => root.scaleBy(d) }
    WheelHandler { acceptedModifiers: Qt.ControlModifier; onWheel: e => root.scaleBy(e.angleDelta.y > 0 ? 1.1 : 1 / 1.1) }
    Label { anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter } height: 28; size: 11.5; color: Theme.ink2; text: `${root.rows.length} 行，${root.columns.length} 列` + (root.file.truncated ? " · 文件较大，只显示开头部分" : "") }
}
