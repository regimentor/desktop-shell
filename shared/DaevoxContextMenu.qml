pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell

PopupWindow {
    id: popup
    required property var theme
    property Item target
    readonly property Item currentPage: pages.currentItem
    property Component source: Component {
        QsMenuOpener {
            required property var handle
            menu: handle
        }
    }

    function open(item, handle) {
        if (!handle) return
        visible = false
        target = item
        push(handle)
        visible = true
    }

    function push(handle) {
        const page = pages.push(level, { handle }, StackView.Immediate)
        page.forceActiveFocus()
    }

    function back() {
        if (pages.depth < 2) visible = false
        else {
            pages.pop(StackView.Immediate)
            pages.currentItem.forceActiveFocus()
        }
    }

    onTargetChanged: if (!target) visible = false
    onVisibleChanged: {
        if (visible) {
            pages.currentItem?.forceActiveFocus()
            enter.restart()
        } else {
            pages.clear(StackView.Immediate)
            target = null
        }
    }
    visible: false
    grabFocus: true
    color: "transparent"
    anchor.item: target
    anchor.edges: Edges.Bottom | Edges.Right
    anchor.gravity: Edges.Bottom | Edges.Left
    anchor.margins.bottom: 8
    implicitWidth: 296
    implicitHeight: Math.min((screen?.height ?? 800) - 60, (pages.currentItem?.implicitHeight ?? 32) + 12)

    Rectangle {
        id: surface
        anchors.fill: parent
        color: popup.theme.background
        border.color: popup.theme.border
        radius: 10
        NumberAnimation {
            id: enter
            target: surface
            property: "opacity"
            from: 0
            to: 1
            duration: popup.theme.motionQuick
        }
        StackView {
            id: pages
            anchors.fill: parent
            anchors.margins: 6
            focus: true
        }
    }

    Component {
        id: level
        FocusScope {
            id: page
            required property var handle
            readonly property var opener: popup.source.createObject(page, { handle })
            readonly property var entries: opener?.children.values ?? []
            implicitHeight: Math.max(32, rows.implicitHeight)
            onHandleChanged: if (!handle) popup.visible = false

            function select(direction) {
                const count = entries.length
                for (let step = 1; step <= count; ++step) {
                    const start = list.currentIndex < 0 && direction < 0 ? 0 : list.currentIndex
                    const i = (start + step * direction + count) % count
                    if (entries[i].enabled && !entries[i].isSeparator) {
                        list.currentIndex = i
                        list.currentItem?.ensureVisible()
                        break
                    }
                }
            }

            function choose(entry) {
                if (!entry?.enabled || entry.isSeparator) return
                if (entry.hasChildren) popup.push(entry)
                else {
                    entry.triggered()
                    popup.visible = false
                }
            }

            Keys.onPressed: event => {
                const current = entries[list.currentIndex]
                switch (event.key) {
                case Qt.Key_Escape:
                case Qt.Key_Left: popup.back(); break
                case Qt.Key_Up: select(-1); break
                case Qt.Key_Down: select(1); break
                case Qt.Key_Right: if (current?.hasChildren) choose(current); break
                case Qt.Key_Return:
                case Qt.Key_Enter: choose(current); break
                default: return
                }
                event.accepted = true
            }

            Flickable {
                id: scroll
                anchors.fill: parent
                contentHeight: rows.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                ScrollBar.vertical: ScrollBar {}
                Column {
                    id: rows
                    width: scroll.width
                    Text {
                        visible: page.StackView.index > 0
                        width: parent.width
                        height: 32
                        leftPadding: 10
                        text: "‹  Назад"
                        verticalAlignment: Text.AlignVCenter
                        color: backMouse.containsMouse ? popup.theme.text : popup.theme.accent
                        font.family: popup.theme.fontFamily
                        font.pixelSize: 12
                        MouseArea {
                            id: backMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: popup.back()
                        }
                    }
                    Column {
                        id: list
                        property int currentIndex: -1
                        readonly property var currentItem: items.itemAt(currentIndex)
                        width: parent.width
                        Repeater {
                            id: items
                            model: page.entries
                            onCountChanged: list.currentIndex = -1
                            delegate: Rectangle {
                                id: row
                                required property var modelData
                                required property int index
                                readonly property var entry: modelData
                                width: list.width
                                height: entry.isSeparator ? 9 : 32
                                enabled: entry.enabled && !entry.isSeparator
                                opacity: enabled || entry.isSeparator ? 1 : 0.45
                                radius: 6
                                color: enabled && list.currentIndex === index ? popup.theme.surface : "transparent"
                                Behavior on color { ColorAnimation { duration: popup.theme.motionQuick } }
                                function ensureVisible() {
                                    const top = list.y + y
                                    scroll.contentY = Math.max(0, Math.min(top, Math.max(scroll.contentY, top + height - scroll.height)))
                                }
                                Rectangle {
                                    visible: row.entry.isSeparator
                                    anchors.centerIn: parent
                                    width: parent.width - 16
                                    height: 1
                                    color: popup.theme.border
                                }
                                Image {
                                    x: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 16
                                    height: 16
                                    source: row.entry.icon
                                }
                                Text {
                                    anchors.fill: parent
                                    leftPadding: 32
                                    rightPadding: 30
                                    verticalAlignment: Text.AlignVCenter
                                    textFormat: Text.PlainText
                                    text: row.entry.isSeparator ? "" : row.entry.text.replace(/&&|&(.)/g, (_, c) => c || "&")
                                    elide: Text.ElideRight
                                    color: popup.theme.text
                                    font.family: popup.theme.fontFamily
                                    font.pixelSize: 12
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: popup.theme.accent
                                    text: row.entry.hasChildren ? "›"
                                        : row.entry.buttonType === QsMenuButtonType.None ? ""
                                        : row.entry.checkState === Qt.PartiallyChecked ? "−"
                                        : row.entry.buttonType === QsMenuButtonType.RadioButton
                                            ? (row.entry.checkState === Qt.Checked ? "●" : "○")
                                            : (row.entry.checkState === Qt.Checked ? "✓" : "□")
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onPositionChanged: list.currentIndex = row.index
                                    onClicked: page.choose(row.entry)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
