pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "../../shared" as Shared

Item {
    id: pane
    required property var theme
    required property string query
    required property bool active
    property var service: null
    property var agent: null
    property var audio: null
    property bool silenced: false
    readonly property var runtime: service || backend.item
    readonly property var batteries: monitor.batteries
    readonly property bool modal: !!dialog.page
    signal promptRequested()
    signal searchRequested()
    property var adapter: runtime?.adapter ?? null
    readonly property bool loaded: !!runtime
    readonly property bool available: !!devices.adapter
    readonly property bool discovering: !!adapter?.enabled && !!adapter.discovering && !devices.confirming
    readonly property var scanTarget: active && adapter?.enabled ? adapter : null
    property var scanOwner: null
    readonly property bool searching: discovering || (!!scanOwner && !devices.confirming)
    readonly property string hint: devices.confirming ? "Enter Выключить · Esc Отмена"
        : devices.failure || devices.error || (devices.busy ? "Ожидание ответа Bluetooth…"
        : "Enter Действие · Alt+B Питание · Alt+E Настройки"
            + (devices.canToggleTrust(devices.selected) ? " · Alt+T Доверие" : ""))

    // Keep the backend alive after first use to observe outstanding operations.
    Loader {
        id: backend
        source: "Bluez.qml"
        active: false
    }
    Binding {
        target: pane.runtime
        property: "watching"
        value: pane.active
        when: !!pane.runtime
    }
    readonly property var levels: runtime?.levels ?? ({})
    onActiveChanged: {
        if (!active) {
            devices.expanded = false
            if (modal) dialog.dismiss()
            if (devices.request?.pair && devices.busy) agent?.cancel()
        }
        if (active && !service && !adapter) backend.active = true
        else devices.cancel()
    }
    function stopScan() {
        scanTimeout.stop()
        const previous = scanOwner
        scanOwner = null
        if (previous?.enabled) previous.discovering = false
    }

    onScanTargetChanged: {
        stopScan()
        if (scanTarget && !scanTarget.discovering) {
            scanOwner = scanTarget
            scanTimeout.start()
            scanTarget.discovering = true
        }
    }
    Component.onDestruction: stopScan()
    Timer {
        id: scanTimeout
        objectName: "scanTimeout"
        interval: 15000
        onTriggered: pane.stopScan()
    }

    Timer {
        id: startup
        interval: 2000
        running: pane.loaded && !pane.available
    }
    DeviceMonitor {
        id: monitor
        adapter: pane.service?.adapter ?? null
        agent: pane.agent
        audio: pane.audio
        silenced: pane.silenced
    }
    DeviceDialog {
        id: dialog
        anchors.fill: parent
        theme: pane.theme
        devices: devices
        monitor: monitor
        agent: pane.agent
        onPromptRequested: pane.promptRequested()
        onClosed: pane.searchRequested()
    }
    BluetoothModel {
        id: devices
        adapter: pane.adapter
        agent: pane.agent
        monitor: monitor
        details: pane.runtime?.details ?? ({})
        query: pane.query
    }

    function handleKey(event) {
        if (modal) return dialog.handleKey(event)
        const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
        if (devices.confirming) {
            if (event.key === Qt.Key_Escape) devices.cancel()
            else if (enter && !event.isAutoRepeat) devices.power()
        } else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_E) {
            if (!event.isAutoRepeat && devices.selected && devices.selected !== devices.group && !devices.busy)
                dialog.show(devices.selected, "device")
        } else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_A) {
            if (!event.isAutoRepeat) dialog.show(null, "agent")
        } else if (event.key === Qt.Key_Escape && devices.request?.pair && devices.busy && agent) {
            agent.cancel()
        } else if (event.key === Qt.Key_Down) devices.move(1)
        else if (event.key === Qt.Key_Up) devices.move(-1)
        else if (enter) {
            if (!event.isAutoRepeat) devices.activate()
        } else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_T) {
            if (!event.isAutoRepeat) devices.toggleTrust()
        } else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_B) {
            if (!event.isAutoRepeat) devices.power()
        } else return false
        return true
    }

    component LabelText: Text {
        font.family: pane.theme.fontFamily
        font.pixelSize: pane.theme.fontSize
        color: pane.theme.text
        textFormat: Text.PlainText
        elide: Text.ElideRight
        anchors.verticalCenter: parent.verticalCenter
    }

    component ActivityDots: Row {
        id: dots
        spacing: 3
        Repeater {
            model: 3
            Rectangle {
                required property int index
                width: 5
                height: 5
                radius: 3
                color: pane.theme.accent
                opacity: 0.25
                SequentialAnimation on opacity {
                    running: dots.visible && dots.Window.window?.visible === true
                    loops: Animation.Infinite
                    PauseAnimation { duration: index * 140 }
                    NumberAnimation { from: 0.25; to: 1; duration: 220 }
                    NumberAnimation { from: 1; to: 0.25; duration: 300 }
                    PauseAnimation { duration: 480 - index * 140 }
                }
            }
        }
    }

    Rectangle {
        id: header
        width: parent.width
        height: pane.theme.rowHeight
        radius: pane.theme.radius / 2
        color: powerMouse.containsMouse ? pane.theme.surface : pane.theme.transparent
        visible: pane.available
        Shared.Icon {
            id: icon
            name: "bluetooth"
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            color: devices.adapter?.enabled ? pane.theme.accent : pane.theme.textMuted
        }
        LabelText {
            id: status
            objectName: "bluetoothStatus"
            x: 42
            width: Math.min(implicitWidth, action.x - x - 8)
            color: pane.searching ? pane.theme.accent : pane.theme.text
            text: devices.confirming ? "Все устройства потеряют связь. Выключить?"
                : pane.discovering ? "Поиск устройств"
                : pane.searching ? "Запуск поиска"
                : devices.adapter?.enabled ? "Bluetooth включён" : "Bluetooth выключен"
        }
        ActivityDots {
            objectName: "discoveryDots"
            anchors.left: status.right
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            visible: pane.searching
        }
        LabelText {
            id: action
            anchors.right: parent.right
            anchors.rightMargin: agentButton.visible ? 94 : 12
            color: devices.confirming ? pane.theme.urgent : pane.theme.accent
            text: devices.request?.power && devices.busy ? "Ожидание…"
                : devices.adapter?.enabled ? "Выключить" : "Включить"
        }
        MouseArea {
            id: powerMouse
            anchors.fill: parent
            enabled: !devices.busy
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: devices.power()
        }
        Button {
            id: agentButton
            visible: !!pane.agent && !devices.confirming
            enabled: !!pane.agent?.unlocked && !devices.busy
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 82
            height: 30
            text: pane.agent?.defaultGranted ? "Агент ✓" : "Агент"
            focusPolicy: Qt.NoFocus
            background: Rectangle { color: pane.theme.surface; radius: 6 }
            contentItem: LabelText {
                horizontalAlignment: Text.AlignHCenter
                text: agentButton.text
                color: agentButton.enabled ? pane.theme.text : pane.theme.textMuted
            }
            onClicked: dialog.show(null, "agent")
        }
    }

    ActivityDots {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: emptyState.top
        anchors.bottomMargin: 10
        visible: startup.running
    }
    LabelText {
        id: emptyState
        anchors.horizontalCenter: parent.horizontalCenter
        color: pane.theme.textMuted
        visible: !devices.rows.length || devices.confirming
        text: devices.confirming ? "Отмена"
            : !pane.available ? (startup.running ? "Загрузка Bluetooth…" : "Bluetooth недоступен")
            : !devices.adapter?.enabled ? "Включите Bluetooth для подключения устройств"
            : pane.searching && !devices.term ? "Ищем устройства поблизости…"
            : devices.term ? "Совпадений нет" : "Устройства не найдены"
        MouseArea {
            anchors.fill: parent
            enabled: devices.confirming
            cursorShape: Qt.PointingHandCursor
            onClicked: devices.cancel()
        }
    }

    ListView {
        id: list
        objectName: "bluetoothDevices"
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        width: parent.width
        clip: true
        visible: !devices.confirming
        model: devices.rows
        currentIndex: devices.rows.indexOf(devices.selected)
        highlightMoveDuration: pane.theme.motionQuick
        ScrollBar.vertical: ScrollBar {}
        delegate: Rectangle {
            id: row
            required property var modelData
            width: list.width
            height: pane.theme.rowHeight
            radius: pane.theme.radius / 2
            color: ListView.isCurrentItem || mouse.containsMouse ? pane.theme.surface : pane.theme.transparent
            readonly property bool isGroup: modelData === devices.group
            readonly property var rssi: isGroup ? undefined : pane.levels[modelData.dbusPath]
            readonly property string kind: isGroup ? (devices.expanded ? "go-down" : "go-next")
                : devices.icon(modelData)
            readonly property bool activityIcon: kind === "fitness" || kind === "heart"
            Image {
                visible: row.activityIcon
                x: 11
                anchors.verticalCenter: parent.verticalCenter
                width: 20
                height: 20
                sourceSize: Qt.size(48, 48)
                source: !visible ? "" : "data:image/svg+xml," + encodeURIComponent(
                    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="'
                    + pane.theme.accent + '" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="'
                    + (row.kind === "fitness" ? "M2 10v4m3-7v10m3-12v14m8-14v14m3-12v10m3-7v4M8 12h8"
                        : "M2 12h5l3-8 4 16 3-8h5") + '"/></svg>')
            }
            ToolButton {
                visible: !row.activityIcon
                x: 5
                width: 32
                height: parent.height
                focusPolicy: Qt.NoFocus
                background: null
                icon.width: 20
                icon.height: 20
                icon.color: row.isGroup ? pane.theme.textMuted : pane.theme.accent
                icon.name: (({watch: "alarm", input: "input-keyboard"})[row.kind] || row.kind) + "-symbolic"
            }
            Column {
                anchors.left: parent.left
                anchors.leftMargin: 44
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: bars.visible ? bars.left : stateText.left
                anchors.rightMargin: 10
                spacing: 2
                Text {
                    objectName: "deviceTitle"
                    width: parent.width
                    font.family: pane.theme.fontFamily
                    font.pixelSize: pane.theme.fontSize
                    color: pane.theme.text
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: row.isGroup ? "Устройства без имени (" + devices.hiddenDevices.length + ")"
                        : devices.label(row.modelData)
                }
                Text {
                    width: parent.width
                    visible: !row.isGroup
                    font.family: pane.theme.fontFamily
                    font.pixelSize: pane.theme.smallFontSize
                    color: pane.theme.textMuted
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: row.isGroup ? "" : devices.subtitle(row.modelData)
                }
            }
            Row {
                id: bars
                visible: Number.isFinite(row.rssi)
                anchors.right: stateText.left
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Accessible.name: visible ? "Сигнал " + row.rssi + " дБм" : ""
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        width: 3
                        height: 4 + 4 * index
                        y: 16 - height
                        radius: 1
                        color: row.rssi >= [-127, -80, -67, -55][index] ? pane.theme.accent : pane.theme.border
                    }
                }
            }
            LabelText {
                id: stateText
                anchors.right: trust.visible ? trust.left : settings.visible ? settings.left : parent.right
                anchors.rightMargin: trust.visible ? 8 : 14
                color: row.modelData.connected ? pane.theme.accent : pane.theme.textMuted
                text: row.isGroup ? (devices.expanded ? "Свернуть" : "Раскрыть")
                    : devices.busy && devices.request?.target === row.modelData && !devices.request.trust
                    ? (devices.request.pair ? "Сопряжение…" : devices.request.value ? "Подключение…" : "Отключение…")
                    : (row.modelData.connected ? "Подключено" : row.modelData.paired ? "Сопряжено" : "Сопрячь")
                      + (row.modelData.batteryAvailable ? " · " + devices.charge(row.modelData) : "")
            }
            Button {
                id: settings
                visible: !row.isGroup && !!pane.agent
                enabled: !devices.busy && !!pane.agent?.unlocked
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 32
                height: 30
                focusPolicy: Qt.NoFocus
                text: "⋯"
                Accessible.name: "Настройки устройства"
                background: Rectangle { color: settings.hovered ? pane.theme.border : pane.theme.transparent; radius: 6 }
                contentItem: LabelText { text: "⋯"; horizontalAlignment: Text.AlignHCenter }
                onClicked: dialog.show(row.modelData, "device")
            }
            Button {
                id: trust
                objectName: "trustButton"
                visible: devices.canToggleTrust(row.modelData)
                enabled: !devices.busy
                anchors.right: parent.right
                anchors.rightMargin: settings.visible ? 34 : 10
                anchors.verticalCenter: parent.verticalCenter
                width: 88
                height: 28
                focusPolicy: Qt.NoFocus
                hoverEnabled: true
                readonly property bool trusted: row.modelData.trusted === true
                readonly property string trustAction: trusted ? "Отозвать доверие" : "Доверять устройству"
                text: devices.busy && devices.request?.trust && devices.request.target === row.modelData
                    ? "Ожидание…" : trusted ? "Доверено" : "Доверять"
                Accessible.name: trustAction + " · " + (row.isGroup ? "" : devices.label(row.modelData))
                ToolTip.visible: hovered
                ToolTip.delay: 400
                ToolTip.text: trustAction + " (Alt+T)"
                background: Rectangle {
                    radius: pane.theme.radius / 2
                    border.color: trust.trusted || trust.hovered ? pane.theme.accent : pane.theme.border
                    color: trust.trusted ? pane.theme.accent : pane.theme.background
                    opacity: trust.down ? 0.7 : 1
                }
                contentItem: Text {
                    text: trust.text
                    font.family: pane.theme.fontFamily
                    font.pixelSize: pane.theme.smallFontSize
                    color: trust.trusted ? pane.theme.background : pane.theme.text
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                onClicked: {
                    devices.selected = row.modelData
                    devices.toggleTrust()
                }
            }
            MouseArea {
                id: mouse
                anchors.fill: parent
                anchors.rightMargin: (settings.visible ? 34 : 0) + (trust.visible ? trust.width + 12 : 0)
                enabled: !devices.busy
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    devices.selected = row.modelData
                    devices.activate()
                }
            }
        }
    }
}
