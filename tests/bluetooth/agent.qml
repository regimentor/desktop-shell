import QtQuick
import Quickshell
import Daevox.Notifications

ShellRoot {
    BluetoothAgent {
        id: agent
        unlocked: true
        property bool started: false
        onChanged: {
            if (ready && !started) {
                started = true
                perform("/org/bluez/hci0/dev_00_11_22_33_44_55", "Pair", "")
            }
        }
        onPromptChanged: {
            if (!prompt.kind) return
            switch (prompt.kind) {
            case "confirm":
                if (prompt.value === "000042") accept("")
                else cancel()
                break
            case "pin": accept("0012"); break
            case "passkey": accept("000123"); break
            case "authorize": unlocked = false; break
            case "service": cancel(); break
            }
        }
    }
}
