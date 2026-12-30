pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    required property var adapter
    required property var agent
    required property var audio
    required property bool silenced
    readonly property var devices: adapter?.devices.values ?? []
    readonly property var batteries: adapter?.enabled ? devices.filter(d => d.connected && d.batteryAvailable)
        .map(d => ({name: d.name, percent: Math.round(d.battery * 100)})) : []

    function manual(device, disconnect) {
        for (let i = 0; i < policies.count; ++i) {
            const policy = policies.objectAt(i)
            if (policy?.device === device) {
                policy.connecting = !disconnect
                policy.setManual(disconnect)
            }
        }
    }

    Instantiator {
        id: policies
        model: root.adapter?.devices ?? null
        delegate: DevicePolicy {
            required property var modelData
            device: modelData
            agent: root.agent
            audio: root.audio
            powered: !!root.adapter?.enabled
            silenced: root.silenced
        }
    }
}
