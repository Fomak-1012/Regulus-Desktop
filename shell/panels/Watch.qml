import QtQuick
import qs.core

// 面板存在期间订阅后端主题，销毁即取消。
QtObject {
    required property string topic
    Component.onCompleted: Bridge.watch(topic, true)
    Component.onDestruction: Bridge.watch(topic, false)
}
