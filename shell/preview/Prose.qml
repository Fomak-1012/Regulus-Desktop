import QtQuick
import qs.ui
import qs.core

// 文本与代码。可以选取和拷贝，不能编辑。
Item {
    id: root
    required property var file
    required property var win
    property real zoom: 1
    readonly property var tools: []
    readonly property bool plain: file.kind === "code" || /\.(log|csv|tsv|bib)$/i.test(file.name)
    function scaleBy(k) { zoom = k === 0 ? 1 : Math.max(.7, Math.min(2.4, zoom * (k > 1 ? 1.1 : 1 / 1.1))) }
    function turn(n) { view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, view.contentY + n * (view.height - 40))) }
    function copy() { edit.copy() }
    Plate { anchors.fill: parent; radius: 13; color: Theme.window }
    Scroll {
        id: view
        anchors { fill: parent; bottomMargin: tail.visible ? 28 : 0 }
        contentWidth: width; contentHeight: edit.height + 32
        TextEdit {
            id: edit
            x: 20; y: 16; width: view.width - 40
            text: root.file.text ?? ""
            readOnly: true; selectByMouse: true; persistentSelection: true
            textFormat: TextEdit.PlainText; wrapMode: TextEdit.Wrap
            color: Theme.ink; selectionColor: Theme.veil(Theme.accent, .32); selectedTextColor: Theme.ink
            font.family: root.plain ? Theme.mono : Theme.sans
            font.pixelSize: (root.plain ? 12.5 : 14) * root.zoom
            font.hintingPreference: Font.PreferNoHinting
            renderType: Text.NativeRendering
            Keys.forwardTo: [root.parent]
            activeFocusOnPress: false
        }
    }
    Label { id: tail; visible: !!root.file.truncated; anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter } height: 28; text: "文件较大，只显示开头部分"; size: 11.5; color: Theme.ink2 }
}
