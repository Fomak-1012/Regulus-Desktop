import QtQuick
import qs.ui

// 一组设置：标题、圆角卡片与说明。卡片内条目自动以细线分隔。
Column {
    id: root
    property string title
    property string note
    property bool plain: false
    default property alias content: inner.data
    width: parent?.width ?? 460
    Label { visible: !!root.title; x: 10; width: parent.width - 20; height: 30; text: root.title; weight: Font.Bold; verticalAlignment: Text.AlignTop; topPadding: 4 }
    Item {
        width: parent.width; height: inner.height
        Plate { anchors.fill: parent; radius: 10; color: Theme.card; visible: !root.plain && inner.height > 0 }
        Column { id: inner; width: parent.width }
    }
    Label { visible: !!root.note; x: 10; width: parent.width - 20; topPadding: 8; text: root.note; size: 11; color: Theme.ink2; wrapMode: Text.Wrap; maximumLineCount: 6; lineHeight: 1.25 }
}
