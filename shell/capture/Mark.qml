import QtQuick
import QtQuick.Shapes
import "marks.js" as Marks

// 一条标注，坐标为图片像素。
Item {
    id: root
    property var mark: null
    property size bound: Qt.size(0, 0)
    readonly property string kind: mark?.kind ?? ""
    readonly property var tip: kind === "arrow" ? Marks.arrow(mark) : null
    readonly property size textSize: Qt.size(words.item?.width ?? 0, words.item?.height ?? 0)
    Shape {
        visible: !["text", "redact", ""].includes(root.kind)
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.mark?.color ?? "transparent"; strokeWidth: root.mark?.width ?? 1; fillColor: "transparent"
            capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
            PathSvg { path: root.kind === "arrow" ? root.tip.line : root.kind === "box" ? Marks.box(root.mark) : root.kind === "ellipse" ? Marks.ellipse(root.mark) : root.kind === "pen" ? Marks.pen(root.mark) : "" }
        }
        ShapePath {
            strokeColor: root.tip ? root.mark.color : "transparent"; strokeWidth: root.tip ? root.mark.width * .35 : -1; fillColor: root.tip ? root.mark.color : "transparent"
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: root.tip?.tip ?? "" }
        }
    }
    Rectangle {
        visible: root.kind === "redact"
        readonly property var r: visible ? Marks.cover(root.mark, root.bound.width, root.bound.height) : [0, 0, 0, 0]
        x: r[0]; y: r[1]; width: Math.max(0, r[2]); height: Math.max(0, r[3]); color: root.mark?.color ?? "#1c1c1e"; antialiasing: false
    }
    Loader {
        id: words
        active: root.kind === "text"
        sourceComponent: Text { x: root.mark.at[0]; y: root.mark.at[1]; text: root.mark.text; color: root.mark.color; font { family: "Noto Sans CJK SC"; weight: Font.Bold; pixelSize: root.mark.size } renderType: Text.CurveRendering; textFormat: Text.PlainText }
    }
}
