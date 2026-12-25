import QtQuick

// 键盘焦点环。仅在键盘移动焦点时出现。
Plate {
    property bool shown: false
    anchors { fill: parent; margins: -2.5 }
    color: "transparent"
    border: Theme.veil(Theme.accent, .55)
    borderWidth: 3
    visible: shown && Menus.byKeys
}
