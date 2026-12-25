import QtQuick
import qs.ui

// 设置页面。内容从标题栏下方滚过，间距统一。
Scroll {
    id: root
    default property alias content: column.data
    contentWidth: width
    contentHeight: column.implicitHeight + 52 + 28
    Column { id: column; x: 12; y: 52; width: root.width - 32; spacing: 18 }
}
