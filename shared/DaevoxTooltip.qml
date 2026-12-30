pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

PopupWindow {
    id: tip
    required property var theme
    required property Item target
    required property bool hovered
    required property string text
    property string description: ""
    property string icon: ""
    property int delay: 500
    readonly property bool requested: hovered && !!target?.visible && !!(text || description)

    visible: false
    grabFocus: false
    color: "transparent"
    anchor.item: target
    anchor.edges: Edges.Bottom
    anchor.gravity: Edges.Bottom
    anchor.margins.bottom: 8
    implicitWidth: body.implicitWidth + 24
    implicitHeight: body.implicitHeight + 18

    onRequestedChanged: {
        if (!requested) visible = false
    }
    Timer {
        interval: tip.delay
        running: tip.requested
        onTriggered: tip.visible = tip.requested
    }
    onVisibleChanged: if (visible) enter.restart()
    Rectangle {
        id: surface
        anchors.fill: parent
        color: tip.theme.background
        border.color: tip.theme.border
        radius: 9
        NumberAnimation {
            id: enter
            target: surface
            property: "opacity"
            from: 0
            to: 1
            duration: tip.theme.motionQuick
        }
        Row {
            id: body
            anchors.centerIn: parent
            spacing: 10
            Image {
                visible: !!tip.icon && status !== Image.Error
                source: tip.icon
                width: 22
                height: 22
                anchors.verticalCenter: parent.verticalCenter
            }
            Column {
                spacing: 4
                Repeater {
                    model: [tip.text, tip.description]
                    Text {
                        required property string modelData
                        required property int index
                        visible: !!modelData
                        text: modelData
                        textFormat: Text.PlainText
                        width: Math.min(implicitWidth, 380)
                        wrapMode: Text.Wrap
                        maximumLineCount: 12
                        elide: Text.ElideRight
                        color: index ? tip.theme.textMuted : tip.theme.text
                        font.family: tip.theme.fontFamily
                        font.pixelSize: 12
                    }
                }
            }
        }
    }
}
