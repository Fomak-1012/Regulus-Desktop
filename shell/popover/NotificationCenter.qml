import QtQuick
import Quickshell
import qs.ui
import qs.core
import "../hud"

// 通知中心：日历与历史。历史只在内存中保留。
FocusScope {
    id: root
    property real phase: 0
    property real wipe: 0
    NumberAnimation { id: sweep; target: root; property: "wipe"; from: 0; to: 1; duration: 200; easing.type: Easing.OutCubic; onFinished: { Notes.clear(); root.wipe = 0 } }
    anchors.fill: parent
    readonly property real base: (Desk.top > .5 ? Theme.bar : 0) + 10
    Item {
        id: pane
        width: 344; height: parent.height - root.base - 12
        x: parent.width - width - 14 + 36 * (1 - root.phase); y: root.base
        opacity: root.phase
        // 月历
        Glass {
            id: calendar
            width: parent.width; height: head.height + days.height + 24
            radius: 26; preset: Theme.panel
            property int shift: 0
            readonly property date today: Clock.now
            readonly property date first: new Date(today.getFullYear(), today.getMonth() + shift, 1)
            readonly property int lead: (first.getDay() + 6) % 7
            readonly property int count: new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate()
            Item {
                id: head
                x: 20; y: 10; width: parent.width - 32; height: 34
                Label { height: parent.height; text: Clock.zh.toString(calendar.first, "yyyy年M月"); weight: Font.Bold; size: 14 }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 2
                    Button { bare: true; symbol: "left"; symbolSize: 12; onClicked: calendar.shift-- }
                    Button { bare: true; text: "今天"; visible: calendar.shift !== 0; onClicked: calendar.shift = 0 }
                    Button { bare: true; symbol: "right"; symbolSize: 12; onClicked: calendar.shift++ }
                }
            }
            Grid {
                id: days
                x: 14; anchors.top: head.bottom
                columns: 7
                Repeater { model: ["一", "二", "三", "四", "五", "六", "日"]; Label { required property string modelData; required property int index; width: 45; height: 22; text: modelData; size: 11; weight: Font.Medium; color: index > 4 ? Theme.ink3 : Theme.ink2; horizontalAlignment: Text.AlignHCenter } }
                Repeater {
                    model: Math.ceil((calendar.lead + calendar.count) / 7) * 7
                    Item {
                        id: day
                        required property int index
                        readonly property int n: index - calendar.lead + 1
                        readonly property bool real_: n > 0 && n <= calendar.count
                        readonly property bool now: real_ && calendar.shift === 0 && n === calendar.today.getDate()
                        width: 45; height: 29
                        Plate { visible: day.now; width: 26; height: 26; radius: 13; smoothing: 0; color: Theme.red; anchors.centerIn: parent }
                        Label { anchors.centerIn: parent; text: day.real_ ? day.n : ""; digits: true; size: 12.5; weight: day.now ? Font.Bold : Font.Normal; color: day.now ? "white" : day.index % 7 > 4 ? Theme.ink2 : Theme.ink }
                    }
                }
            }
        }

        Item {
            id: bar
            y: calendar.height + 14; width: parent.width; height: 30
            // 标题与右侧按钮同用深色玻璃，压在白色窗口上也看得清
            Glass {
                width: title.implicitWidth + 26; height: 28; radius: 14; smoothing: 0; preset: Theme.tile; anchors.verticalCenter: parent.verticalCenter
                Label { id: title; anchors.centerIn: parent; text: Notes.hidden ? "通知已隐藏" : Notes.visibleHistory.length ? "通知" : Prefs.quiet ? "勿扰已开启，通知会收在这里" : "没有新通知"; weight: Notes.visibleHistory.length ? Font.Bold : Font.Medium; size: 13; color: Theme.onGlass }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 8
                component Pill: Glass {
                    id: pill
                    property string text
                    property string symbol
                    property bool on: false
                    signal hit
                    width: row.implicitWidth + 22; height: 28; radius: 14; smoothing: 0; preset: Theme.tile; lift: tap.pressed ? .1 : 0
                    activeFocusOnTab: true
                    Plate { anchors.fill: parent; radius: 14; smoothing: 0; color: "white"; visible: pill.on }
                    Row { id: row; anchors.centerIn: parent; spacing: 5
                        Symbol { visible: !!pill.symbol; name: pill.symbol; size: 14; color: pill.on ? Theme.indigo : Theme.onGlass; anchors.verticalCenter: parent.verticalCenter }
                        Label { text: pill.text; size: 12; weight: Font.Medium; color: pill.on ? "#1c1c1e" : Theme.onGlass }
                    }
                    Ring { radius: 14; smoothing: 0; shown: pill.activeFocus }
                    TapHandler { id: tap; onTapped: pill.hit() }
                    Keys.onReturnPressed: hit()
                    Keys.onSpacePressed: hit()
                    Accessible.role: Accessible.Button; Accessible.name: text
                }
                Pill { text: "勿扰"; symbol: "moon-fill"; on: Prefs.quiet; onHit: Prefs.set("quiet", !Prefs.quiet) }
                Pill { text: "清除全部"; visible: Notes.visibleHistory.length > 0; onHit: { if (Theme.still) { Notes.clear(); return } for (let i = 0; i < cards.count; i++) cards.itemAt(i).gone = Qt.binding(() => root.wipe); sweep.start() } }
            }
        }
        Scroll {
            y: bar.y + 38; x: -10; width: parent.width + 20; height: parent.height - y
            contentHeight: list.implicitHeight + 12; bar: false
            Column {
                id: list
                x: 10; width: parent.width - 20; spacing: 10; topPadding: 4
                move: Transition { NumberAnimation { properties: "y"; duration: Theme.calm; easing.type: Easing.OutCubic } }
                Repeater { id: cards; model: ScriptModel { values: Notes.visibleHistory.map(n => String(n.key)) } NoteCard { id: card; required property string modelData; required property int index; readonly property var latest: Notes.visibleHistory.find(n => String(n.key) === modelData) ?? null; onLatestChanged: if (latest) note = latest; listed: true } }
            }
        }
    }
}
