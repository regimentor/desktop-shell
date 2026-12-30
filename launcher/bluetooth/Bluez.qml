import QtQuick
import Quickshell.Bluetooth
import Quickshell.Io
import "Metadata.js" as Metadata

Item {
    id: root
    readonly property var adapter: Bluetooth.defaultAdapter
    property bool watching: false
    property var details: ({})
    property var levels: ({})
    readonly property bool enabledAdapter: watching && !!adapter?.enabled

    function refresh() {
        if (enabledAdapter && !reader.running) reader.running = true
    }
    onEnabledAdapterChanged: {
        if (enabledAdapter) refresh()
        else levels = {}
    }
    Timer {
        running: root.enabledAdapter && !!root.adapter?.discovering
        interval: 1800
        repeat: true
        onTriggered: root.refresh()
        onRunningChanged: if (!running) root.refresh()
    }
    Process {
        id: reader
        command: ["busctl", "--system", "--timeout=3s", "--json=short", "call",
            "org.bluez", "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.enabledAdapter || !text) return
                try {
                    const result = Metadata.snapshot(text)
                    if (JSON.stringify(root.details) !== JSON.stringify(result.details))
                        root.details = result.details
                    root.levels = result.levels
                } catch (error) {
                    console.warn("Bluetooth: не удалось прочитать сведения об устройствах")
                }
            }
        }
    }
}
