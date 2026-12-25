import QtQuick
import qs.ui
import qs.core

// 通知卡片。横幅与通知中心共用。
Item {
    id: root
    property var note: ({})
    property bool listed: false
    property real enter: 1              // 入场进度，由所在列表给出
    property real gone: 0
    opacity: enter * (1 - gone)
    transform: Translate { x: 90 * (1 - root.enter) + moved.x + 120 * root.gone }
    // 向右滑出后再移除，减少动态效果时直接移除
    function dismiss() { if (Theme.still) Notes.drop(note.key); else if (!exit.running) exit.start() }
    NumberAnimation { id: exit; target: root; property: "gone"; to: 1; duration: 200; easing.type: Easing.OutCubic; onFinished: Notes.drop(root.note.key) }
    readonly property alias hovered: hover.hovered
    width: 344
    height: Math.max(62, column.implicitHeight + 24)
    Accessible.role: Accessible.Notification
    Accessible.name: note.title ?? ""
    Glass { anchors.fill: parent; radius: 23; preset: Theme.panel }
    AppIcon { id: icon; visible: !root.note.symbol; icon: root.note.icon ?? ""; size: 34; x: 14; y: 14 }
    Plate { visible: !!root.note.symbol; x: 14; y: 14; width: 34; height: 34; radius: 17; smoothing: 0; color: Theme.fill2; Symbol { name: root.note.symbol ?? ""; size: 19; anchors.centerIn: parent } }
    Column {
        id: column
        x: 58; y: 12; width: parent.width - 58 - (thumb.visible ? 60 : 16)
        spacing: 1
        Item {
            width: parent.width; height: Math.max(root.note.brief ? 38 : 18, title.implicitHeight)
            // 外壳自身的提示没有正文，标题可以占两行
            Label { id: title; text: root.note.title || root.note.app || ""; weight: Font.DemiBold; width: parent.width - when.width - 8; height: parent.height; wrapMode: root.note.brief ? Text.Wrap : Text.NoWrap; maximumLineCount: root.note.brief ? 3 : 1; lineHeight: 1.1 }
            Label { id: when; anchors.right: parent.right; text: root.note.brief ? "" : Notes.when(root.note.time ?? 0); size: 11; color: Theme.ink2; height: parent.height }
        }
        Label { visible: !!text; width: parent.width; text: root.note.body ?? ""; wrapMode: Text.Wrap; maximumLineCount: root.listed ? 6 : 3; lineHeight: 1.12 }
        Label { visible: root.listed && !!root.note.title; text: root.note.app ?? ""; size: 11; color: Theme.ink2 }
        Row {
            visible: (root.note.actions?.length ?? 0) > 0
            topPadding: 7; spacing: 8
            Repeater { model: root.note.actions ?? []; Button { required property var modelData; text: modelData.text; onClicked: Notes.act(root.note, modelData.id) } }
        }
    }
    Image { id: thumb; visible: !!root.note.image && status === Image.Ready; source: root.note.image ?? ""; width: 40; height: 40; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(80, 80); anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } }
    HoverHandler { id: hover }
    TapHandler { enabled: !root.note.brief; onTapped: Notes.open(root.note) }
    // 悬停时左上角出现关闭按钮，也可向右滑走
    Plate {
        width: 20; height: 20; radius: 10; smoothing: 0; x: -6; y: -6
        color: Theme.dark ? "#55565b" : "#ffffff"; shadow: .24; shadowSize: 5; shadowY: 1
        opacity: hover.hovered ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 100 } }
        Symbol { name: "close"; size: 9; weight: 1.5; anchors.centerIn: parent }
        TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: root.dismiss() }
    }
    DragHandler { id: slide; target: null; yAxis.enabled: false; onActiveChanged: if (!active && activeTranslation.x > 90) root.dismiss() }
    Translate { id: moved; x: slide.active ? Math.max(0, slide.activeTranslation.x) : 0; Behavior on x { enabled: !slide.active; NumberAnimation { duration: Theme.calm; easing.type: Easing.OutCubic } } }
}
