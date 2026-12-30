import QtQuick
import QtTest
import "../../launcher/bluetooth"

TestCase {
    name: "Bluetooth"
    component Device: QtObject {
        property string name
        property string deviceName: ""
        property string address: ""
        property string icon: ""
        property bool paired: true
        property bool trusted: false
        property bool connected: false
        property bool batteryAvailable: false
        property real battery: 0.42
        property int calls: 0
        function pair() { calls++ }
        function connect() { calls++ }
        function disconnect() { calls++ }
    }
    Device { id: mouse; name: "Mouse" }
    Device { id: buds; name: "Pods"; connected: true; batteryAvailable: true }
    Device { id: nearby; name: "DualSense Wireless Controller"; paired: false }
    QtObject {
        id: radio
        property bool enabled: true
        property QtObject devices: QtObject { property var values: [mouse, buds, nearby] }
    }
    BluetoothModel { id: model; adapter: radio }
    function test_list() {
        compare(model.rows, [buds, mouse, nearby])
        compare(model.charge(buds), "42%")
        compare(model.charge(mouse), "")
        model.query = "MOU"
        compare(model.rows, [mouse])
        model.query = ""
    }
    function test_names() {
        nearby.address = "00:11:22:33:44:55"
        nearby.name = "00-11-22-33-44-55"
        verify(!model.rows.includes(nearby))
        nearby.icon = "input-gaming"
        verify(!model.rows.includes(nearby))
        model.query = "DualSense"
        compare(model.rows.length, 0)
        nearby.deviceName = "DualSense Wireless Controller"
        compare(model.displayName(nearby), nearby.deviceName)
        compare(model.rows, [nearby])
        model.query = ""
        nearby.name = "Мой геймпад"
        compare(model.displayName(nearby), "Мой геймпад")
        nearby.name = nearby.deviceName
    }
    function test_operations() {
        model.timeoutMs = 40
        model.selected = buds
        model.move(1)
        compare(model.selected, mouse)
        model.activate()
        model.activate()
        compare(mouse.calls, 1)
        tryCompare(model, "busy", false)
        verify(model.error.length > 0)
        mouse.connected = true
        compare(model.error, "")
        compare(model.selected, mouse)
        model.activate()
        compare(mouse.calls, 2)
        radio.devices.values = [buds]
        compare(model.selected, buds)
        verify(!model.busy)
        mouse.connected = false
        radio.devices.values = [mouse, buds, nearby]
    }
    function test_pair() {
        model.query = "dualsense"
        compare(model.selected, nearby)
        model.activate()
        compare(nearby.calls, 1)
        nearby.connected = true
        verify(model.busy)
        nearby.paired = true
        verify(!model.busy)
        nearby.connected = false
        nearby.paired = false
        model.query = ""
    }
    function test_power() {
        model.power()
        verify(model.confirming)
        verify(radio.enabled)
        model.cancel()
        verify(!model.confirming)
        model.power()
        model.power()
        verify(!radio.enabled)
        model.power()
        verify(radio.enabled)
    }
    function test_trust() {
        model.selected = nearby
        model.toggleTrust()
        verify(!nearby.trusted)
        model.selected = buds
        model.toggleTrust()
        verify(buds.trusted)
        verify(!model.busy)
        verify(buds.connected)
        model.toggleTrust()
        verify(!buds.trusted)
        compare(buds.calls, 0)
        model.selected = mouse
        model.toggleTrust()
        verify(mouse.trusted)
        verify(!mouse.connected)
        mouse.trusted = false
    }
}
