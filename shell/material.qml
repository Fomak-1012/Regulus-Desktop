//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import Quickshell
import Quickshell.Wayland
import "ui"

// 仅用于隔离环境的材质标定。场景由环境变量给出，不随部署安装。
ShellRoot {
    id: root
    readonly property var scene: JSON.parse(Quickshell.env("SCENE") || "{}")
    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "regulus-background"
        Image { anchors.fill: parent; source: root.scene.background ? "file://" + root.scene.background : ""; fillMode: Image.PreserveAspectCrop }
    }
    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        margins.top: -4
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "regulus-glass-material"
        color: "transparent"
        Strip {}
        Repeater {
            model: root.scene.items ?? []
            Glass {
                required property var modelData
                x: modelData.x; y: modelData.y + 4
                width: modelData.w; height: modelData.h
                id: glass
                Component.onCompleted: {
                    for (const k in modelData.set) glass[k] = modelData.set[k]
                }
            }
        }
    }
}
