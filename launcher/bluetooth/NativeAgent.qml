import QtQuick
import Daevox.Notifications as Native

Item {
    property alias agent: agent
    Native.LockObserver { id: lock }
    Native.BluetoothAgent {
        id: agent
        unlocked: lock.state === "unlocked"
    }
}
