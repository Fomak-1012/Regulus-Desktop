import QtQuick

// 所有界面文字。不做字形微调，字距略收，接近参考字形的疏密。
Text {
    property real size: Theme.body
    property int weight: Font.Normal
    property bool digits: false
    color: Theme.ink
    font.family: Theme.sans
    font.pixelSize: size
    font.weight: weight
    font.letterSpacing: size > 20 ? -size * .016 : -size * .006
    font.hintingPreference: Font.PreferNoHinting
    font.features: digits ? ({"tnum": 1}) : ({})
    renderType: Text.NativeRendering
    textFormat: Text.PlainText
    elide: Text.ElideRight
    maximumLineCount: 1
    verticalAlignment: Text.AlignVCenter
}
