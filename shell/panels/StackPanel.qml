import QtQuick
import Qt.labs.folderlistmodel
import qs.ui
import qs.core

// 程序坞“下载”叠放：按时间排列的最近项目。
Panel {
    id: root
    title: "下载"
    footer: "在“文件管理”中打开"
    onFoot: { Desk.close(); Desk.place("DOWNLOAD") }
    limit: 470
    implicitWidth: 376
    FolderListModel { id: folder; folder: "file://" + encodeURI(Desk.folders.DOWNLOAD); showDirs: true; showDotAndDotDot: false; sortField: FolderListModel.Time
        // 按时间排序时 count 不发出变化信号，改随行的增减计数
        onRowsInserted: root.total = count; onRowsRemoved: root.total = count; onModelReset: root.total = count; onCountChanged: root.total = count
    }
    property int total: 0
    function kind(name, dir) {
        if (dir) return "folder"
        const e = name.split(".").pop().toLowerCase()
        return /^(png|jpe?g|webp|gif|bmp|svg|tiff?)$/.test(e) ? "image" : e === "pdf" ? "pdf" : /^(csv|tsv)$/.test(e) ? "table" : /^(docx?|odt|rtf)$/.test(e) ? "document" : /^(xlsx?|ods)$/.test(e) ? "sheet" : /^(pptx?|odp)$/.test(e) ? "slides" : /^(zip|gz|xz|zst|tar|7z|deb|rar)$/.test(e) ? "archive" : /^(mp3|flac|wav|m4a|ogg)$/.test(e) ? "audio" : /^(mp4|mkv|webm|mov)$/.test(e) ? "video" : /^(py|js|c|cpp|h|sh|rs|go|m|r|jl|ipynb|json|toml|ya?ml)$/.test(e) ? "code" : "text"
    }
    Label { visible: root.total === 0; x: 10; height: 44; color: Theme.ink2; text: "“下载”是空的" }
    Grid {
        x: 2; columns: 4; bottomPadding: 6
        Repeater {
            model: Math.min(12, root.total)
            Item {
                id: cell
                required property int index
                readonly property string name: folder.get(index, "fileName") ?? ""
                readonly property string path: folder.get(index, "filePath") ?? ""
                readonly property string kind: root.kind(name, folder.get(index, "fileIsDir"))
                width: 89; height: 96
                activeFocusOnTab: true
                Plate { anchors { fill: parent; margins: 2 } radius: 12; color: Theme.fill; visible: over.hovered || cell.activeFocus }
                AppIcon { visible: !(thumb.status === Image.Ready); icon: Desk.fileIcon(cell.kind); size: 46; x: 21.5; y: 9 }
                Image { id: thumb; source: cell.kind === "image" ? "file://" + encodeURI(cell.path) : ""; asynchronous: true; width: 56; height: 46; x: 16.5; y: 9; fillMode: Image.PreserveAspectFit; sourceSize: Qt.size(168, 138) }
                Label { text: cell.name; width: parent.width - 10; x: 5; y: 59; height: 30; size: 11; lineHeight: 1.1; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignTop; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideMiddle }
                HoverHandler { id: over }
                TapHandler { onTapped: cell.open() }
                function open() { Bridge.send("open", path); Desk.close() }
                Keys.onReturnPressed: open()
            }
        }
    }
}
