import QtQuick
import Quickshell.Wayland

// 浮层的键盘焦点。出现时先独占以取得焦点，随即降为按需；
// 若一直独占，合成器会把指针也全部交给浮层，菜单栏等其他图层就无法点按。
Timer {
    id: root
    property bool on: false
    readonly property int focus: !on ? WlrKeyboardFocus.None : running ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
    interval: 120
    onOnChanged: if (on) restart(); else stop()
    Component.onCompleted: if (on) restart()
}
