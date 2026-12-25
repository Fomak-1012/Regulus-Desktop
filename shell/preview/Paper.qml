import QtQuick
import Quickshell
import qs.ui
import qs.core

// PDF 连续阅读。只渲染可见页附近，记住阅读位置；查找结果可跳转，跳转后能返回原处。
Item {
    id: root
    required property var file
    required property var win
    readonly property real ratio: QsWindow.window?.devicePixelRatio ?? 1.5
    property real zoom: 1
    readonly property real sheet: Math.max(120, (view.width - 20) * zoom)
    property var images: ({})           // 页码 → {image, width, height} 或 {error}
    property bool searching: false
    property var hits: null
    property string asked: ""
    property bool readable: true
    readonly property int now: { const i = list.indexAt(list.contentX + list.width / 2, list.contentY + eye); return list.atYEnd && !list.atYBeginning ? file.pages : i < 0 ? mark.page : i + 1 }
    readonly property var tools: [{glyph: "minus", name: "缩小", act: () => scaleBy(.8)}, {glyph: "plus", name: "放大", act: () => scaleBy(1.25)}, {glyph: "search", name: "查找", on: searching, act: () => searching ? stopSearch() : startSearch()}]

    function scaleBy(k) {
        const x = (list.contentX + list.width / 2) / Math.max(1, list.contentWidth)
        zoom = k === 0 ? 1 : Math.max(.5, Math.min(3, zoom * k))
        Qt.callLater(() => { list.contentX = Math.max(0, x * list.contentWidth - list.width / 2) })
    }

    // —— 阅读位置 ——
    // 以视口上部约三分之一处为准。改变窗口大小、缩放和重新打开后都停在同一处。
    readonly property real eye: list.height * .35
    property var mark: Desk.papers[file.path] ?? ({page: 1, rest: 0})
    property var back: null             // 跳转前的位置
    function note() { const i = list.itemAtIndex(now - 1); if (i && list.height > 0) mark = {page: now, rest: (list.contentY + eye - i.y) / sheet} }
    function settle() {
        if (list.height < 1) return
        list.forceLayout()
        list.positionViewAtIndex(mark.page - 1, ListView.Beginning)
        const i = list.itemAtIndex(mark.page - 1); if (!i) return
        list.contentY = i.y + mark.rest * sheet - eye
        list.returnToBounds(); still.stop()
    }
    Timer { id: still; interval: 120; onTriggered: root.note() }
    onEyeChanged: Qt.callLater(settle)
    function jump(page, quiet) { if (!quiet) { note(); back = mark } mark = {page: page, rest: (eye - 10) / sheet}; settle() }
    function turn(n) {
        if (Math.abs(n) > 1000) { mark = n < 0 ? {page: 1, rest: 0} : {page: file.pages, rest: 9}; settle(); return }
        const i = Math.max(0, list.indexAt(list.contentX + list.width / 2, list.contentY + 14)), top = list.itemAtIndex(i)
        const page = n > 0 ? i + 2 : top && list.contentY - top.y > 2 ? i + 1 : i
        jump(Math.max(1, Math.min(file.pages, page)), true)
    }
    function startSearch() { searching = true; field.input.forceActiveFocus() }
    function stopSearch() { searching = false; hits = null; stage_.forceActiveFocus() }
    function launch() { Bridge.send("paper.open", {path: file.path, page: now}) }
    function url(p) { return "file://" + p.split("/").map(encodeURIComponent).join("/") }

    // 缩放停下后再按新尺寸重新渲染，拖动期间沿用旧图
    property int want: 0
    Timer { id: fetch; interval: 160; onTriggered: root.want = Math.ceil(root.sheet * root.ratio / 80) * 80 }
    onSheetChanged: { fetch.restart(); Qt.callLater(settle) }
    Component.onCompleted: { want = Math.ceil(sheet * ratio / 80) * 80; Qt.callLater(settle) }
    Component.onDestruction: { if (still.running) note(); Desk.papers = Object.assign({}, Desk.papers, {[file.path]: mark}) }
    Connections {
        target: Bridge
        function onReply(kind, data, all) {
            if (kind === "page" && data?.path === root.file.path) { const n = Object.assign({}, root.images); n[data.page] = data; root.images = n }
            else if (kind === "found" && all.path === root.file.path) { root.hits = data ?? []; root.asked = all.text; root.readable = all.readable !== false }
        }
    }
    FocusScope { id: stage_; anchors.fill: parent; focus: true }

    Plate { anchors.fill: parent; radius: 13; color: Theme.dark ? "#101113" : "#dfe4e9" }
    Item {
        id: view
        width: parent.width - (panel.x < parent.width ? parent.width - panel.x : 0); height: parent.height; clip: true
        ListView {
            id: list
            anchors { fill: parent; leftMargin: 0 }
            model: root.file.pages; spacing: 10; topMargin: 10; bottomMargin: 44
            contentWidth: Math.max(width, root.sheet + 20); flickableDirection: root.zoom > 1 ? Flickable.HorizontalAndVerticalFlick : Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 900; maximumFlickVelocity: 6000; flickDeceleration: 4200
            delegate: Item {
                id: page
                required property int index
                readonly property var art: root.images[index + 1] ?? null
                readonly property real shape: art?.width ? art.height / art.width : root.file.height / Math.max(1, root.file.width)
                width: list.contentWidth; height: Math.round(root.sheet * shape)
                function ask() { if (root.want) Bridge.send("preview.page", {path: root.file.path, page: index + 1, width: root.want}) }
                Component.onCompleted: ask()
                Connections { target: root; function onWantChanged() { page.ask() } }
                Item {
                    width: root.sheet; height: parent.height; x: Math.max(10, (parent.width - width) / 2)
                    Plate { anchors.fill: parent; radius: 3; smoothing: 0; color: "white"; shadow: Theme.dark ? .5 : .16; shadowSize: 9; shadowY: 2 }
                    Image { anchors.fill: parent; source: page.art?.image ? root.url(page.art.image) : ""; asynchronous: true; smooth: true; mipmap: root.zoom < .7; retainWhileLoading: true }
                    Spinner { visible: !page.art; size: 20; color: "#80000000"; anchors.centerIn: parent }
                    Label { visible: !!page.art?.error; anchors.centerIn: parent; text: page.art?.error ?? ""; color: "#99000000" }
                }
            }
        }
        // 滚动条与页码
        Plate {
            id: thumb
            readonly property real span: Math.max(1, list.contentHeight - list.height)
            visible: opacity > 0 && list.contentHeight > list.height; opacity: list.moving || roll.running || pull.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
            x: parent.width - 11; width: 7; height: Math.max(34, list.height * list.height / Math.max(1, list.contentHeight)); y: 4 + (list.height - height - 8) * Math.max(0, Math.min(1, list.contentY / span)); radius: 3.5; smoothing: 0; color: "#80000000"
            DragHandler { id: pull; target: null; property real at: 0; onActiveChanged: at = list.contentY; onTranslationChanged: if (active) list.contentY = Math.max(0, Math.min(thumb.span, at + translation.y * thumb.span / (list.height - thumb.height))) }
        }
        Timer { id: roll; interval: 900 }
        Connections { target: list; function onContentYChanged() { roll.restart(); still.restart() } }
        Row {
            anchors { bottom: parent.bottom; bottomMargin: 10; horizontalCenter: parent.horizontalCenter }
            spacing: 8
            Item {
                visible: !!root.back && root.back.page !== root.now; width: backText.implicitWidth + 40; height: 28
                Plate { anchors.fill: parent; radius: 14; smoothing: 0; color: Theme.dark ? "#f02f3136" : "#f7ffffff"; shadow: .24; shadowSize: 9; shadowY: 2 }
                Symbol { name: "undo"; size: 14; x: 11; anchors.verticalCenter: parent.verticalCenter }
                Label { id: backText; x: 29; height: 28; text: `返回第 ${root.back?.page ?? 1} 页`; size: 12 }
                TapHandler { onTapped: { root.mark = root.back; root.back = null; root.settle() } }
                Accessible.role: Accessible.Button; Accessible.name: backText.text
            }
            Item {
                width: count.implicitWidth + 26; height: 28
                Plate { anchors.fill: parent; radius: 14; smoothing: 0; color: "#99202226" }
                Label { id: count; anchors.centerIn: parent; text: `${root.now} / ${root.file.pages}`; size: 12; color: "white"; digits: true }
            }
        }
        PinchHandler { target: null; onScaleChanged: d => root.scaleBy(d) }
        WheelHandler { acceptedModifiers: Qt.ControlModifier; onWheel: e => root.scaleBy(e.angleDelta.y > 0 ? 1.1 : 1 / 1.1) }
    }

    // —— 查找 ——
    Item {
        id: panel
        width: 252; height: parent.height
        x: root.searching ? parent.width - width : parent.width + 2
        visible: root.searching || x < parent.width
        Behavior on x { NumberAnimation { duration: Theme.calm; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.settle } }
        Item {
            anchors { fill: parent; leftMargin: 5 }
            Plate { anchors.fill: parent; radius: 13; color: Theme.window }
            Field { id: field; x: 10; y: 10; width: parent.width - 20; height: 28; capsule: true; symbol: "search"; hint: "在文稿中查找"; onAccepted: if (text.trim()) Bridge.send("paper.find", {path: root.file.path, text: text.trim()}); input.Keys.onEscapePressed: root.stopSearch() }
            Label { y: 44; x: 16; width: parent.width - 32; height: 24; size: 11.5; color: Theme.ink2; text: root.hits === null ? "按回车开始查找" : !root.readable ? "扫描版文稿没有文字层，无法查找" : root.hits.length ? `找到 ${root.hits.length}${root.hits.length >= 60 ? " 处以上" : " 处"}` : `没有找到“${root.asked}”` }
            Scroll {
                y: 70; width: parent.width; height: parent.height - y - 8; contentHeight: results.implicitHeight
                Column {
                    id: results
                    width: parent.width
                    Repeater {
                        model: root.hits ?? []
                        Item {
                            id: hit
                            required property var modelData
                            width: results.width; height: words.implicitHeight + 34
                            Plate { x: 6; width: parent.width - 12; height: parent.height - 2; radius: 9; color: over.hovered ? Theme.fill : "transparent" }
                            Label { x: 16; y: 6; height: 16; text: `第 ${hit.modelData.page} 页`; size: 11; weight: Font.DemiBold; color: Theme.accent }
                            Text {
                                id: words
                                x: 16; y: 24; width: parent.width - 32
                                readonly property var at: hit.modelData.at
                                function safe(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;") }
                                text: { const s = hit.modelData.excerpt, a = at[0], b = a + at[1]; return safe(s.slice(0, a)) + `<b>${safe(s.slice(a, b))}</b>` + safe(s.slice(b)) }
                                textFormat: Text.StyledText; wrapMode: Text.Wrap; maximumLineCount: 4; elide: Text.ElideRight
                                color: Theme.ink; font.family: Theme.sans; font.pixelSize: 12; lineHeight: 1.25; renderType: Text.NativeRendering; font.hintingPreference: Font.PreferNoHinting
                            }
                            HoverHandler { id: over }
                            TapHandler { onTapped: root.jump(hit.modelData.page) }
                        }
                    }
                }
            }
        }
    }
}
