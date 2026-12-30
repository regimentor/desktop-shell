import QtQuick
import QtTest
import "../../launcher/bluetooth"
import "../../launcher/bluetooth/Metadata.js" as Metadata

TestCase {
    name: "DeviceDetails"
    QtObject {
        id: tag
        property string dbusPath: "/tag"
        property string name: ""
        property string address: "00:11:22:33:44:55"
        property bool paired: false
        property bool connected: false
    }
    QtObject {
        id: adapter
        property bool enabled: true
        property QtObject devices: QtObject { property var values: [tag] }
    }
    BluetoothModel { id: model; adapter: adapter }
    function test_metadata() {
        const result = Metadata.snapshot(JSON.stringify({data: [{
            "/tag": {"org.bluez.Device1": {ManufacturerData: {data: {"76": {}}}, RSSI: {data: -62}}},
            "/speaker": {"org.bluez.Device1": {Class: {data: 0x240414}, Icon: {data: "audio-card"}}},
            "/exercise": {"org.bluez.Device1": {UUIDs: {data: ["00001826-0000-1000-8000-00805f9b34fb"]}}},
            "/pad": {"org.bluez.Device1": {Appearance: {data: 964}}}
        }]}))
        compare(result.levels["/tag"], -62)
        compare(result.levels["/pad"], undefined)
        compare(result.details["/pad"].icon, "input-gaming")
        compare(result.details["/speaker"].icon, "audio-speakers")
        compare(result.details["/exercise"].icon, "fitness")
        model.details = result.details
        compare(model.rows, [model.group])
        model.query = "apple"
        compare(model.rows, [model.group])
        model.activate()
        compare(model.rows, [model.group, tag])
        model.activate()
        model.query = "44:55"
        compare(model.rows, [model.group])
        model.query = ""
        tag.paired = true
        tag.connected = true
        compare(model.rows, [model.group])
        verify(model.hasConnections)
        tag.name = "Headset"
        model.query = "apple"
        compare(model.rows, [tag])
    }
}
