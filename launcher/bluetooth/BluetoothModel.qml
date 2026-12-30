import QtQuick

QtObject {
    id: root
    required property var adapter
    property string query: ""
    readonly property var devices: adapter?.enabled
        ? adapter.devices.values.filter(d => !!d) : []
    readonly property string term: query.trim().toLowerCase()
    property var details: ({})
    property bool expanded: false
    readonly property QtObject group: QtObject {}
    readonly property var matches: devices.filter(d => !term || label(d).toLowerCase().includes(term)
        || subtitle(d).toLowerCase().includes(term)
        || (d.address || "").toLowerCase().includes(term) || (d.deviceName || "").toLowerCase().includes(term))
        .sort((a, b) => Number(b.connected) - Number(a.connected) || Number(b.paired) - Number(a.paired)
            || label(a).localeCompare(label(b)))

    function unknown(d) {
        return !displayName(d)
    }
    readonly property var hiddenDevices: matches.filter(unknown)
    readonly property var rows: {
        if (!hiddenDevices.length) return matches
        const main = matches.filter(d => !unknown(d))
        main.push(group)
        return expanded ? main.concat(hiddenDevices) : main
    }

    function displayName(device) {
        for (const value of [device.name, device.deviceName]) {
            const text = (value || "").trim()
            if (text && !/^(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}$/i.test(text)) return text
        }
        return ""
    }

    readonly property var typeNames: ({
        "input-gaming": "Геймпад", "input-mouse": "Мышь", "input-keyboard": "Клавиатура",
        "audio-headset": "Гарнитура", "audio-headphones": "Наушники",
        "audio-speakers": "Динамик", "audio-input-microphone": "Микрофон",
        "fitness": "Фитнес-тренажёр", "watch": "Часы", "heart": "Пульсометр",
        "input": "Устройство ввода", "printer": "Принтер", "camera-photo": "Камера",
        "audio-card": "Аудиоустройство", "phone": "Телефон", "computer": "Компьютер"
    })
    function icon(device) {
        const kind = details[device.dbusPath]?.icon
        if (typeNames[kind]) return kind
        if (typeNames[device.icon]) return device.icon
        if (/dualsense|dualshock|gamepad|xbox wireless controller/i.test(displayName(device))) return "input-gaming"
        return "bluetooth"
    }
    function subtitle(device) {
        const kind = typeNames[icon(device)]
        const company = details[device.dbusPath]?.company
        const info = [kind && !displayName(device) ? "Без имени" : kind || "Тип неизвестен"]
        if (company) info.push("Код компании: " + company)
        return info.join(" · ")
    }
    function label(device) {
        const name = displayName(device)
        if (name) return name
        const type = typeNames[icon(device)] || "Устройство без имени"
        return device.address ? type + " · " + device.address.slice(-5) : type
    }

    function charge(device) {
        return device.batteryAvailable ? Math.round(device.battery * 100) + "%" : ""
    }

    property var selected: null
    onRowsChanged: if (!rows.includes(selected)) selected = rows[0] ?? null
    function move(delta) {
        if (rows.length && !confirming)
            selected = rows[(rows.indexOf(selected) + delta + rows.length) % rows.length]
    }

    property bool confirming: false
    onAdapterChanged: cancel()
    readonly property bool hasConnections: devices.some(d => d.connected)
    onHasConnectionsChanged: if (!hasConnections) cancel()
    function cancel() { confirming = false }

    // Keep observing a timed-out request so a late BlueZ update clears the warning.
    property int timeoutMs: 12000
    property var request: null
    readonly property bool busy: deadline.running
    readonly property string error: request && !busy
        ? (request.trust ? "Изменение доверия" : request.power ? "Изменение питания" : request.pair ? "Сопряжение" : request.value ? "Подключение" : "Отключение")
          + " не подтверждено. Повторите попытку." : ""
    onDevicesChanged: checkRequest()
    property Connections observer: Connections {
        target: root.request?.target ?? null
        ignoreUnknownSignals: true
        function onTrustedChanged() { root.checkRequest() }
        function onConnectedChanged() { root.checkRequest() }
        function onPairedChanged() { root.checkRequest() }
        function onEnabledChanged() { root.checkRequest() }
    }
    function checkRequest() {
        if (!request) return
        const target = request.target
        if (request.power) {
            if (target && target === adapter && target.enabled !== request.value) return
        } else if (target && devices.includes(target)) {
            if (request.trust) {
                if ((target.paired || target.trusted) && target.trusted !== request.value) return
            } else if (request.pair ? !target.paired : target.connected !== request.value) return
        }
        deadline.stop()
        request = null
    }
    property Timer deadline: Timer { interval: root.request?.pair ? 60000 : root.timeoutMs }

    function canToggleTrust(device) {
        return !!device && device !== group && (device.paired || device.trusted === true)
    }

    function toggleTrust() {
        if (busy || confirming || !canToggleTrust(selected)) return
        request = {target: selected, value: !selected.trusted, trust: true}
        deadline.restart()
        selected.trusted = request.value
    }

    function activate() {
        if (!selected || busy || confirming) return
        if (selected === group) {
            expanded = !expanded
            return
        }
        const pair = !selected.connected && !selected.paired
        request = {target: selected, value: !selected.connected, pair: pair}
        deadline.restart()
        if (pair) selected.pair()
        else if (selected.connected) selected.disconnect()
        else selected.connect()
    }

    function power() {
        if (!adapter || busy) return
        if (hasConnections && !confirming) {
            confirming = true
            return
        }
        cancel()
        request = {target: adapter, value: !adapter.enabled, power: true}
        deadline.restart()
        adapter.enabled = !adapter.enabled
    }
}
