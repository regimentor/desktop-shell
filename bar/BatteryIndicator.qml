import QtQuick
import QtQuick.Shapes

Item {
    id: root
    required property var theme
    property real level: -1
    property bool charging: false
    property bool plugged: false

    width: 25
    height: 24
    visible: Number.isFinite(level) && level >= 0 && level <= 1

    HoverHandler { id: hover }
    readonly property bool hovered: visible && hover.hovered
    readonly property string tooltipText: Math.round(level * 100) + "% · " + (charging ? "Заряжается"
        : plugged ? (level === 1 ? "Полностью заряжена" : "Питание от сети")
        : "Питание от батареи")

    Rectangle {
        y: 6
        width: 22
        height: 12
        radius: 3
        color: "transparent"
        border.color: root.theme.textMuted
        Rectangle {
            x: 2
            y: 2
            width: root.visible ? Math.round(18 * root.level) : 0
            height: 8
            radius: 1
            color: root.theme.text
        }
    }
    Rectangle {
        x: 23
        y: 10
        width: 2
        height: 4
        radius: 1
        color: root.theme.textMuted
    }

    Shape {
        anchors.fill: parent
        visible: root.charging || root.plugged
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.theme.background
            strokeWidth: 1.5
            joinStyle: ShapePath.RoundJoin
            fillColor: root.theme.text
            PathSvg {
                path: root.charging ? "M13 3 L5 14 H10 L9 21 L17 10 H12 Z"
                    : "M6 9 H7 V5 H10 V9 H12 V5 H15 V9 H16 Q16 15 12.5 16 V19 H9.5 V16 Q6 15 6 9 Z"
            }
        }
    }
}
