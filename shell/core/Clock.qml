pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root
    readonly property var zh: Qt.locale("zh_CN")
    readonly property date now: clock.date
    readonly property string text: zh.toString(clock.date, "M月d日 ddd ") + zh.toString(clock.date, Prefs.seconds ? "H:mm:ss" : "H:mm")
    SystemClock { id: clock; precision: Prefs.seconds ? SystemClock.Seconds : SystemClock.Minutes }
}
