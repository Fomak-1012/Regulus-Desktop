import QtQuick
import Quickshell
import qs.ui

// 用户头像。只读本机已有的头像文件，没有时不显示。
Rounded {
    id: root
    readonly property bool shown: art.status === Image.Ready
    radius: width / 2
    visible: shown
    Image { id: art; anchors.fill: parent; source: "file://" + Quickshell.env("HOME") + "/.face"; sourceSize: Qt.size(128, 128); fillMode: Image.PreserveAspectCrop; asynchronous: true }
}
