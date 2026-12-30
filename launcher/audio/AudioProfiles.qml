pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell.Io
import "Profiles.js" as Profiles

Popup {
    id: root
    required property var theme
    property var rows: []
    property string error: ""
    property var expected: null
    anchors.centerIn: parent
    width: Math.min(490, parent.width - 20)
    height: Math.min(270, parent.height)
    modal: true
    focus: true
    Overlay.modal: Rectangle { color: root.theme.shadow }
    background: Rectangle { color: root.theme.background; radius: 10; border.color: root.theme.accent }
    onOpened: {
        rows = []
        error = ""
        refresh()
        list.forceActiveFocus()
    }
    function refresh() {
        if (!reader.running && !writer.running) reader.running = true
    }
    function choose(index) {
        const row = rows[index]
        if (!row || writer.running || reader.running || row.current) return
        error = ""
        expected = row
        writer.command = ["timeout","6","pactl","set-card-profile",row.card,row.id]
        writer.running = true
    }
    Process {
        id: reader
        command: ["timeout","4","pactl","--format=json","list","cards"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const rows = Profiles.rows(JSON.parse(text))
                    const index = list.currentIndex
                    root.rows = rows
                    list.currentIndex = Math.min(Math.max(index, 0), rows.length - 1)
                    if (root.expected) {
                        const target = root.expected
                        root.expected = null
                        if (rows.some(r => r.card === target.card && r.id === target.id && r.current)) root.close()
                        else root.error = "Смена профиля не подтверждена"
                    }
                } catch (err) {
                    root.rows = []
                    root.error = "Профили недоступны · проверьте pactl и PipeWire Pulse"
                }
            }
        }
    }
    Process {
        id: writer
        onExited: code => {
            if (code !== 0) {
                root.expected = null
                root.error = "Не удалось сменить профиль"
            }
            Qt.callLater(root.refresh)
        }
    }
    Timer { interval: 4000; repeat: true; running: root.visible; onTriggered: root.refresh() }
    contentItem: Item {
        Text {
            id: header
            width: parent.width
            height: 30
            color: root.error ? root.theme.urgent : root.theme.accent
            font.family: root.theme.fontFamily
            font.pixelSize: root.theme.fontSize
            text: root.error || (writer.running ? "Переключение…" : "Профили Bluetooth")
            elide: Text.ElideRight
        }
        ListView {
            id: list
            anchors.top: header.bottom
            anchors.bottom: parent.bottom
            width: parent.width
            clip: true
            model: root.rows
            Keys.onReturnPressed: root.choose(currentIndex)
            Keys.onEnterPressed: root.choose(currentIndex)
            Keys.onEscapePressed: root.close()
            delegate: ItemDelegate {
                id: row
                required property var modelData
                required property int index
                width: list.width
                height: 52
                enabled: !writer.running
                onClicked: root.choose(index)
                background: Rectangle {
                    color: row.hovered || row.ListView.isCurrentItem ? root.theme.surface : root.theme.background
                    radius: 6
                }
                contentItem: Column {
                    Text {
                        width: parent.width
                        text: (row.modelData.current ? "✓ " : "") + row.modelData.title
                        textFormat: Text.PlainText
                        color: row.modelData.current ? root.theme.accent : root.theme.text
                        elide: Text.ElideRight
                        font.pixelSize: root.theme.fontSize
                    }
                    Text {
                        width: parent.width
                        text: row.modelData.description
                        textFormat: Text.PlainText
                        color: root.theme.textMuted
                        elide: Text.ElideRight
                        font.pixelSize: root.theme.smallFontSize
                    }
                }
            }
            Text {
                anchors.centerIn: parent
                visible: !list.count && !root.error
                color: root.theme.textMuted
                text: reader.running ? "Загрузка…" : "Нет доступных профилей Bluetooth"
            }
        }
    }
}
