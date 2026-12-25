import QtQuick
import Quickshell

// 一个物理像素的分隔线。放在偶数坐标上时，1.5 倍缩放也保持均匀。
Rectangle {
    height: 1 / (QsWindow.window?.devicePixelRatio ?? 1.5)
    color: Theme.dark ? "#2bffffff" : "#24000000"
}
