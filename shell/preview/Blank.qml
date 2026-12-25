import QtQuick
import qs.ui
import qs.core
import "../core/text.js" as Text_

// 没有画面可显示时：图标、名称、大小与原因。
Item {
    id: root
    required property var file
    required property var win
    readonly property var kinds: ({folder: "文件夹", pdf: "PDF 文稿", image: "图片", text: "文本", table: "表格", document: "文稿", sheet: "电子表格", slides: "演示文稿", code: "代码", archive: "归档文件", audio: "音频", video: "视频", other: "文件"})
    AppIcon { id: icon; icon: Desk.fileIcon(root.file.kind); size: 104; x: 34; anchors.verticalCenter: parent.verticalCenter }
    Column {
        x: 162; width: parent.width - x - 20; anchors.verticalCenter: parent.verticalCenter; spacing: 4
        Label { width: parent.width; text: root.file.name; size: 17; weight: Font.Bold; elide: Text.ElideMiddle; wrapMode: Text.WrapAnywhere; maximumLineCount: 2 }
        Label { width: parent.width; color: Theme.ink2; text: [root.kinds[root.file.kind] ?? "文件", root.file.count != null ? root.file.count + " 个项目" : "", root.file.size != null ? Text_.size(root.file.size) : ""].filter(Boolean).join(" · ") }
        Label { width: parent.width; visible: !!root.file.time; color: Theme.ink2; size: 12; text: "修改于 " + Clock.zh.toString(new Date((root.file.time ?? 0) * 1000), "yyyy年M月d日 H:mm") }
        Item { width: 1; height: 6 }
        Label { width: parent.width; size: 12; wrapMode: Text.Wrap; maximumLineCount: 3; color: root.file.error ? Theme.dark ? "#ff8a80" : "#c4281c" : Theme.ink2; text: root.file.error ? root.file.error : root.file.kind === "folder" ? "" : "这类文件没有预览，可以用对应应用打开" ; visible: !!text }
    }
}
