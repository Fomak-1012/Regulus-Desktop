import QtQuick
import Quickshell
import qs.ui
import qs.core

Page {
    id: root
    readonly property var v: Bridge.versions
    readonly property var project: v?.project
    readonly property var ubuntu: v?.ubuntu
    readonly property var exam: Bridge.doctor
    readonly property string restoreCommand: project?.rollback ?? ""
    property bool asking: false
    Component.onCompleted: Bridge.send("versions")
    onExamChanged: asking = false
    Timer { running: root.asking; interval: 45000; onTriggered: root.asking = false }
    function date(t) { return t ? Clock.zh.toString(new Date(t * 1000), "yyyy年M月d日 H:mm") : "未知" }
    Group {
        title: "桌面项目"
        note: "三类版本分别管理：这里的操作只影响本项目，不会升级应用或 Ubuntu。"
        Entry { key: "versions"; icon: "org.regulus.settings"; text: "Regulus 桌面"; note: root.project?.installed ? "安装于 " + root.date(root.project.installed) : "尚未安装"; value: root.project?.release ? root.project.release.slice(0, 8) : "–" }
        Entry { text: "正在运行"; value: root.project?.running ? (root.project.running.length > 12 ? root.project.running.slice(0, 8) : root.project.running) : "–" }
        Entry { visible: !!root.project?.source; text: "源码"; value: root.project?.source ?? "" }
        Entry { visible: root.project?.clean === false; text: "登录配置已被其他程序改动"; note: "撤销前会先核对，不会覆盖你的改动"; danger: true }
    }
    Group {
        title: "恢复"
        note: "即使桌面外壳无法启动，也可以按 Ctrl+Alt+F3 进入纯文本终端，登录后运行上面的命令，再回到登录界面。"
        Entry { key: "undo"; text: "撤销本次外观变更"; note: root.project?.previous ? "回到上一版本 " + root.project.previous.slice(0, 8) + "，下次登录生效" : "还原安装前的登录配置，下次登录生效"
            Button { text: "撤销…"; danger: true; enabled: !!root.project?.undo; onClicked: Desk.alert({title: "要撤销本次外观变更吗？", text: "只还原本项目写入的登录配置，个人文件、应用与当前会话都不受影响，下次登录后生效。", buttons: [{text: "取消"}, {text: "撤销", danger: true, action: () => Bridge.send("undo")}]}) } }
        Entry { text: "在纯文本终端中恢复"; note: root.restoreCommand || "进入源码目录，运行 ./regulus rollback"; Button { text: "拷贝命令"; enabled: !!root.restoreCommand; onClicked: { Quickshell.clipboardText = root.restoreCommand; Desk.say("命令已拷贝") } } }
    }
    Group {
        title: "诊断"
        Entry { key: "doctor"; text: root.asking ? "正在检查…" : !root.exam ? "检查桌面、服务与依赖" : root.exam.ok ? "没有发现问题" : "有 " + root.exam.items.filter(i => !i.ok).length + " 项需要留意"; note: "只读检查，不修改任何设置"; busy: root.asking; Button { text: "开始检查"; enabled: !root.asking; onClicked: { root.asking = true; Bridge.send("doctor") } } }
        Repeater { model: root.exam?.items ?? []; Entry { required property var modelData; text: modelData.name; note: modelData.detail; Symbol { name: modelData.ok ? "check-circle" : "warning"; size: 17; color: modelData.ok ? Theme.green : Theme.orange; anchors.verticalCenter: parent.verticalCenter } } }
    }
    Group {
        title: "Ubuntu"
        note: "这里只读取本机记录。需要升级时请自行运行“软件更新”，桌面不会自动升级系统。"
        Entry { text: root.ubuntu?.release ?? "正在读取…"; note: root.ubuntu ? "内核 " + root.ubuntu.kernel : ""; value: root.ubuntu?.reboot ? "需要重新启动" : "" }
        Entry { text: "可用更新"; note: root.ubuntu?.checked ? "上次检查 " + root.date(root.ubuntu.checked) : ""; value: root.ubuntu?.updates == null ? "未知" : root.ubuntu.updates ? root.ubuntu.updates + " 项" + (root.ubuntu.security ? "，含安全更新 " + root.ubuntu.security + " 项" : "") : "没有"; Button { visible: !!Apps.info("update-manager"); text: "软件更新…"; onClicked: Apps.launch("update-manager") } }
    }
    Group {
        title: "应用"
        Repeater { model: root.v?.apps ?? []; Entry { required property var modelData; text: modelData.name; value: modelData.version; implicitHeight: 32 } }
    }
}
