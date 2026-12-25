import QtQuick
import qs.ui

// 边栏与条目前的小图标：渐变底板加白色符号。
Item {
    id: root
    property string symbol
    property color tint: Theme.gray
    property real size: 20
    implicitWidth: size; implicitHeight: size
    Plate { anchors.fill: parent; radius: root.size * .27; color: Qt.lighter(root.tint, 1.16); colorEnd: Qt.darker(root.tint, 1.07); border: "#1a000000"; borderWidth: .6; gloss: .22 }
    Symbol { name: root.symbol; size: root.size * .7; color: "white"; cut: root.tint; weight: 1.05; anchors.centerIn: parent }
}
