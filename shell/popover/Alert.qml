import QtQuick
import qs.ui
import qs.core

// 居中确认框。默认按钮响应回车，Esc 等同取消。
FocusScope {
    id: root
    property var data_: Desk.detail
    property real phase: 1
    anchors.fill: parent
    focus: true
    Rectangle { anchors.fill: parent; color: "#000000"; opacity: .12 * root.phase }
    MouseArea { anchors.fill: parent; hoverEnabled: true }
    Glass {
        id: card
        width: 272; height: body.implicitHeight + 36
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * .4 - height / 2
        radius: 26
        preset: Theme.panel
        opacity: root.phase
        scale: Theme.still ? 1 : 1.06 - .06 * root.phase
        Column {
            id: body
            x: 18; y: 20; width: parent.width - 36
            spacing: 0
            AppIcon { icon: root.data_.icon || "org.regulus.settings"; size: 52 }
            Item { width: 1; height: 14 }
            Label { width: parent.width; text: root.data_.title ?? ""; weight: Font.Bold; size: 13.5; wrapMode: Text.Wrap; maximumLineCount: 4 }
            Item { width: 1; height: 6 }
            Label { width: parent.width; text: root.data_.text ?? ""; size: 11.5; wrapMode: Text.Wrap; maximumLineCount: 6; lineHeight: 1.18; visible: !!text }
            Item { width: 1; height: 18 }
            Row {
                spacing: 8
                Repeater {
                    id: buttons
                    model: root.data_.buttons ?? []
                    Button {
                        required property var modelData
                        required property int index
                        width: (body.width - 8 * (buttons.count - 1)) / buttons.count
                        capsule: true; onGlass: false
                        text: modelData.text
                        prominent: !!modelData.prominent
                        danger: !!modelData.danger
                        focus: index === buttons.count - 1
                        onClicked: { Desk.close(); if (modelData.action) modelData.action() }
                    }
                }
            }
        }
    }
    Keys.onEscapePressed: Desk.close()
    Keys.onReturnPressed: { const b = data_.buttons?.findLast(x => x.prominent) ; if (b) { Desk.close(); if (b.action) b.action() } }
}
