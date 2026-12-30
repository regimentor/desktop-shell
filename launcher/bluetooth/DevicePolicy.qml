import QtQuick

// One instance per BlueZ object, independent of filtering and launcher visibility.
QtObject {
    id: policy
    required property var device
    required property var agent
    required property var audio
    required property bool powered
    property bool silenced: false
    readonly property string key: device.dbusPath
    readonly property var options: agent?.preferences[key] || ({})
    readonly property bool autoConnect: !!options.reconnect && !!device.paired
    readonly property bool autoOutput: !!options.output && !!device.paired
    readonly property bool connected: !!device.connected
    readonly property real charge: connected && device.batteryAvailable ? device.battery : -1
    property bool initialized: false
    property bool manual: false
    property bool connecting: false
    property int attempts: 0
    property int retryDelay: 5000
    property bool notifiedLow: false
    property bool waitingOutput: false
    readonly property var sink: waitingOutput && audio?.ready ? audio.outputs.find(node => {
        const address = device.address.toUpperCase()
        const props = node.properties
        return address && ((props["api.bluez5.address"] || "").toUpperCase() === address
            || (node.name || "").toUpperCase().startsWith("BLUEZ_OUTPUT." + address.replace(/:/g,"_") + "."))
    }) : null

    function announce(text) {
        if (!silenced && agent?.unlocked) agent.notify(text, device.name || device.deviceName || "Bluetooth")
    }
    function checkBattery() {
        if (!initialized || charge < 0) return
        if (charge > 0.25) notifiedLow = false
        if (charge <= 0.2 && !notifiedLow) {
            notifiedLow = true
            announce("Низкий заряд · " + Math.round(device.battery * 100) + "%")
        }
    }
    function reconcile() {
        if (!initialized) return
        const eligible = autoConnect && powered && !manual && !connecting && !connected && agent?.ready && agent.unlocked
        if (!eligible) retry.stop()
        else if (attempts < 3 && !retry.running) retry.restart()
    }
    function setManual(value) {
        manual = value
        attempts = 0
        reconcile()
    }
    function selectOutput() {
        if (!waitingOutput || !connected || !autoOutput || !sink) return
        const output = sink
        waitingOutput = false
        audio.setDefaultOutput(output)
    }
    function waitForSink() {
        waitingOutput = powered && connected && autoOutput
        if (waitingOutput) {
            outputTimeout.restart()
            Qt.callLater(selectOutput)
        }
    }
    onSinkChanged: Qt.callLater(selectOutput)
    onAutoOutputChanged: if (initialized) waitForSink()
    onConnectedChanged: {
        if (!initialized) return
        if (connected) {
            connecting = false
            manual = false
            attempts = 0
            checkBattery()
        }
        announce(connected ? "Устройство подключено" : "Устройство отключено")
        waitForSink()
        reconcile()
    }
    onPoweredChanged: {
        attempts = 0
        if (!powered) { waitingOutput = false; connecting = false }
        else manual = false
        reconcile()
    }
    onChargeChanged: checkBattery()
    onAutoConnectChanged: setManual(false)
    property Connections events: Connections {
        target: policy.agent
        function onChanged() {
            if (!policy.agent.ready) policy.connecting = false
            policy.reconcile()
        }
        function onFinished(device, method, error) {
            if (device !== policy.key || method !== "Connect") return
            policy.connecting = false
            if (["AuthenticationRejected","AuthenticationCanceled","Rejected","NotAuthorized"].includes(error))
                policy.manual = true
            policy.reconcile()
        }
    }
    property Connections manualSelection: Connections {
        target: policy.audio
        ignoreUnknownSignals: true
        function onOutputChosen() { policy.waitingOutput = false }
    }
    property Timer retry: Timer {
        interval: policy.retryDelay * (policy.attempts + 1)
        onTriggered: {
            if (!policy.autoConnect || !policy.powered || policy.manual || policy.connected ||
                !policy.agent?.ready || !policy.agent.unlocked || policy.attempts >= 3) return
            policy.connecting = true
            policy.attempts++
            policy.agent.perform(policy.key, "Connect", "")
        }
    }
    property Timer outputTimeout: Timer {
        interval: 15000
        onTriggered: policy.waitingOutput = false
    }
    Component.onCompleted: {
        initialized = true
        reconcile()
        waitForSink()
        checkBattery()
    }
}
