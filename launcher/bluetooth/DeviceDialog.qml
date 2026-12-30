pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Rectangle {
    id: dialog
    required property var theme
    required property var agent
    required property var devices
    required property var monitor
    property var target: null
    property string page: ""
    readonly property var prompt: agent?.prompt ?? ({})
    readonly property string kind: prompt.kind || ""
    readonly property bool entering: kind === "pin" || kind === "passkey"
    readonly property bool displayOnly: kind.startsWith("display")
    readonly property var options: agent?.preferences[target?.dbusPath] || ({})
    readonly property var promptDevice: kind ? devices.devices.find(d => d.dbusPath === prompt.device) : null
    readonly property string title: page === "agent" ? "Системный агент Bluetooth"
        : target ? devices.label(target) : ""
    signal closed()
    signal promptRequested()
    visible: page !== ""
    color: theme.background
    z: 10

    function show(device, mode) {
        if (!agent || !agent.unlocked || kind) return
        target = device
        page = mode
        input.text = mode === "device" ? devices.displayName(device) : ""
        if (mode === "agent") agentSwitch.forceActiveFocus()
        else forceActiveFocus()
    }
    function dismiss() {
        if (kind && page === "prompt") agent.cancel()
        if (!page) return
        page = ""
        input.clear()
        target = null
        closed()
    }
    function handleKey(event) {
        if (event.key === Qt.Key_Escape) { dismiss(); return true }
        return false
    }
    Keys.onEscapePressed: dismiss()
    Connections {
        target: dialog.agent
        function onChanged() {
            if (!dialog.agent.unlocked) dialog.dismiss()
        }
        function onPromptChanged() {
            if (!dialog.kind) {
                if (dialog.page === "prompt") dialog.dismiss()
                return
            }
            if (!dialog.promptDevice || !dialog.agent.unlocked) {
                dialog.agent.cancel()
                return
            }
            dialog.target = dialog.promptDevice
            dialog.page = "prompt"
            input.clear()
            dialog.promptRequested()
            Qt.callLater(() => {
                if (!dialog.visible) return
                if (dialog.entering) input.forceActiveFocus()
                else dialog.forceActiveFocus()
            })
        }
    }
    Connections {
        target: dialog.devices
        function onDevicesChanged() {
            if (dialog.page && dialog.page !== "agent" && !dialog.devices.devices.includes(dialog.target))
                dialog.dismiss()
        }
    }
    MouseArea { anchors.fill: parent }
    component Caption: Text {
        width: content.width
        color: dialog.theme.text
        font.family: dialog.theme.fontFamily
        font.pixelSize: dialog.theme.fontSize
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }
    component Action: Button {
        id: control
        property bool primary: false
        implicitHeight: 32
        implicitWidth: Math.max(96, implicitContentWidth + 22)
        focusPolicy: Qt.StrongFocus
        background: Rectangle {
            radius: 6
            color: control.primary ? dialog.theme.accent : dialog.theme.surface
            border.color: control.activeFocus || control.hovered ? dialog.theme.text : color
        }
        contentItem: Text {
            text: control.text
            color: control.primary ? dialog.theme.background : dialog.theme.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.family: dialog.theme.fontFamily
            font.pixelSize: dialog.theme.fontSize
        }
        opacity: enabled ? 1 : 0.5
    }
    Column {
        id: content
        x: 12
        width: parent.width - 24
        anchors.verticalCenter: parent.verticalCenter
        spacing: 9
        Caption {
            text: dialog.title
            font.pixelSize: dialog.theme.searchFontSize
            color: dialog.theme.accent
        }
        Caption {
            visible: !!dialog.target
            text: dialog.target?.address || ""
            color: dialog.theme.textMuted
        }
        Caption {
            visible: dialog.page !== "device"
            text: {
                if (dialog.page === "agent")
                    return "Daevox будет принимать входящие запросы сопряжения и доступа к службам вместо текущего системного агента."
                if (dialog.page === "forget") return "Забыть устройство? Сопряжение и настройки будут удалены."
                switch (dialog.kind) {
                case "confirm": return "Код совпадает с кодом на устройстве?"
                case "pin": return "Введите PIN устройства"
                case "passkey": return "Введите цифровой код устройства"
                case "displayPin": case "displayPass": return "Введите этот код на устройстве"
                case "authorize": return "Разрешить сопряжение?"
                case "service": {
                    const uuid = dialog.prompt.value.toLowerCase()
                    const service = uuid === "00001124-0000-1000-8000-00805f9b34fb" ? "Устройство ввода (HID)" : uuid
                    return "Разрешить доступ к службе?\n" + service
                }
                default: return ""
                }
            }
        }
        Switch {
            id: agentSwitch
            objectName: "bluetoothAgentSwitch"
            visible: dialog.page === "agent"
            enabled: !!dialog.agent?.unlocked && !dialog.kind && !dialog.devices.busy
            text: "Использовать Daevox по умолчанию"
            checked: !!dialog.agent?.useDefault
            onToggled: dialog.agent.useDefault = checked
            padding: 4
            spacing: 10
            opacity: enabled ? 1 : 0.5
            indicator: Rectangle {
                x: agentSwitch.leftPadding
                y: (agentSwitch.height - height) / 2
                implicitWidth: 40
                implicitHeight: 22
                radius: 11
                color: agentSwitch.checked ? dialog.theme.accent : dialog.theme.surface
                border.color: agentSwitch.visualFocus || agentSwitch.hovered ? dialog.theme.text : color
                Rectangle {
                    x: 3 + agentSwitch.visualPosition * 18
                    y: 3
                    width: 16
                    height: 16
                    radius: 8
                    color: agentSwitch.checked ? dialog.theme.background : dialog.theme.text
                    Behavior on x { NumberAnimation { duration: dialog.theme.motionQuick } }
                }
            }
            contentItem: Text {
                leftPadding: agentSwitch.indicator.width + agentSwitch.spacing
                text: agentSwitch.text
                color: dialog.theme.text
                verticalAlignment: Text.AlignVCenter
                font.family: dialog.theme.fontFamily
                font.pixelSize: dialog.theme.fontSize
            }
        }
        Caption {
            visible: dialog.page === "agent"
            text: dialog.agent?.problem || (dialog.agent?.defaultGranted ? "Системный агент активен"
                : dialog.agent?.ready ? "Активен для запросов оболочки" : "Агент недоступен")
            color: dialog.theme.urgent
        }
        Caption {
            visible: dialog.kind === "confirm" || dialog.displayOnly
            text: (dialog.prompt.value || "") + (dialog.kind === "displayPass" ? "  ·  " + dialog.prompt.entered + "/6" : "")
            font.pixelSize: 24
        }
        TextField {
            id: input
            objectName: "bluetoothInput"
            visible: dialog.entering || dialog.page === "device"
            width: parent.width
            height: 34
            maximumLength: dialog.kind === "passkey" ? 6 : dialog.entering ? 16 : 80
            placeholderText: dialog.entering ? "Код" : "Имя устройства"
            color: dialog.theme.text
            background: Rectangle { color: dialog.theme.surface; radius: 6 }
            Keys.onEscapePressed: dialog.dismiss()
            onAccepted: if (submit.enabled && submit.visible) submit.clicked()
        }
        Row {
            visible: dialog.page === "device" && !!dialog.target?.paired
            spacing: 8
            Action {
                text: "Переподключать"
                primary: !!dialog.options.reconnect
                onClicked: dialog.agent.save(dialog.target.dbusPath, !primary, !!dialog.options.output)
            }
            Action {
                text: "Выбирать для звука"
                primary: !!dialog.options.output
                onClicked: dialog.agent.save(dialog.target.dbusPath, !!dialog.options.reconnect, !primary)
            }
        }
        Row {
            spacing: 8
            Action {
                text: dialog.page === "device" || dialog.page === "agent" ? "Закрыть" : "Отмена"
                onClicked: dialog.dismiss()
            }
            Action {
                visible: dialog.page === "device"
                objectName: "bluetoothForget"
                text: "Забыть…"
                onClicked: dialog.page = "forget"
            }
            Action {
                id: submit
                objectName: "bluetoothSubmit"
                primary: true
                visible: !dialog.displayOnly && dialog.page !== "agent"
                enabled: dialog.page === "device" ? !!input.text.trim() && input.text.trim() !== dialog.title
                    : dialog.kind === "passkey" ? /^[0-9]{1,6}$/.test(input.text) : !dialog.entering || !!input.text
                text: dialog.page === "device" ? "Переименовать" : dialog.page === "forget" ? "Забыть"
                    : dialog.entering || dialog.kind === "confirm" ? "Подтвердить" : "Разрешить"
                onClicked: {
                    if (dialog.kind) { dialog.agent.accept(input.text); return }
                    if (dialog.target) {
                        const forget = dialog.page === "forget"
                        if (forget) dialog.monitor.manual(dialog.target, true)
                        dialog.agent.perform(dialog.target.dbusPath, forget ? "RemoveDevice" : "Rename", input.text.trim())
                    }
                    dialog.dismiss()
                }
            }
        }
    }
}
