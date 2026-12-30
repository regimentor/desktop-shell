import QtQuick
import QtTest
import "../../launcher/bluetooth"
import "../../launcher"

TestCase {
    name: "BluetoothPane"
    when: windowShown
    width: 540
    height: 280
    visible: true
    Theme { id: theme }
    QtObject {
        id: headset
        property string name: "Headset"
        property string deviceName: ""
        property string address: "00:11:22:33:44:55"
        property string icon: ""
        property bool paired: true
        property bool trusted: false
        property bool connected: false
        property bool batteryAvailable: true
        property real battery: 0.8
        function connect() { connected = true }
        function disconnect() { connected = false }
    }
    QtObject {
        id: radio
        property bool enabled: true
        property bool discovering: false
        property QtObject devices: QtObject { property var values: [headset] }
    }
    BluetoothPane {
        id: pane
        anchors.fill: parent
        active: false
        adapter: null
        theme: theme
        query: ""
    }
    function test_controls() {
        verify(!pane.available)
        pane.adapter = radio
        tryVerify(() => pane.available)
        waitForRendering(pane)
        mouseClick(pane, 100, 72)
        verify(headset.connected)
        mouseClick(pane, 100, 24)
        verify(radio.enabled)
        verify(pane.handleKey({key: Qt.Key_Escape}))
        verify(pane.handleKey({key: Qt.Key_Return}))
        verify(!headset.connected)
        verify(radio.enabled)
        pane.adapter = null
        verify(!pane.available)
    }
    function test_discovery() {
        pane.adapter = radio
        const status = findChild(pane, "bluetoothStatus")
        const dots = findChild(pane, "discoveryDots")
        pane.query = "Head"
        verify(!dots.visible)
        radio.discovering = true
        compare(status.text, "Поиск устройств")
        verify(dots.visible)
        tryVerify(() => dots.children[0].opacity > 0.6)
        radio.enabled = false
        verify(!dots.visible)
        radio.enabled = true
        radio.discovering = false
        verify(!dots.visible)
        compare(status.text, "Bluetooth включён")
        pane.adapter = null
    }
    function test_lateName() {
        pane.query = ""
        headset.name = headset.address
        pane.adapter = radio
        const list = findChild(pane, "bluetoothDevices")
        tryVerify(() => list.currentItem !== null)
        compare(findChild(list.currentItem, "deviceTitle").text, "Устройства без имени (1)")
        mouseClick(pane, 100, 72)
        tryCompare(list, "count", 2)
        pane.handleKey({key: Qt.Key_Return})
        tryCompare(list, "count", 1)
        headset.deviceName = "DualSense Wireless Controller"
        tryVerify(() => list.currentItem !== null)
        compare(findChild(list.currentItem, "deviceTitle").text, "DualSense Wireless Controller")
        const title = findChild(list.currentItem, "deviceTitle")
        waitForRendering(pane)
        const point = title.mapToItem(list.currentItem, 0, 0)
        verify(point.x >= 36 && point.x < 60, "name x " + point.x + " width " + title.width)
        verify(title.width >= title.implicitWidth, "name width " + title.width + " / " + title.implicitWidth)
        headset.deviceName = ""
        tryCompare(findChild(list.currentItem, "deviceTitle"), "text", "Устройства без имени (1)")
        pane.adapter = null
        headset.name = "Headset"
    }
    function test_open() {
        pane.adapter = radio
        pane.active = true
        const dots = findChild(pane, "discoveryDots")
        tryCompare(dots, "visible", true, 500)
        pane.active = false
        verify(!radio.discovering)
        pane.adapter = null
    }
    function test_scan_lifecycle() {
        const timer = findChild(pane, "scanTimeout")
        timer.interval = 100
        radio.discovering = true
        pane.adapter = radio
        pane.active = true
        pane.active = false
        verify(radio.discovering)
        radio.discovering = false
        radio.enabled = false
        pane.active = true
        verify(!radio.discovering)
        radio.enabled = true
        verify(radio.discovering)
        tryCompare(radio, "discovering", false)
        verify(!findChild(pane, "discoveryDots").visible)
        pane.active = false
        pane.adapter = null
    }
    function test_trust_controls() {
        pane.query = ""
        pane.adapter = radio
        const list = findChild(pane, "bluetoothDevices")
        tryVerify(() => list.currentItem !== null)
        const button = findChild(list.currentItem, "trustButton")
        verify(button !== null)
        mouseClick(button)
        verify(headset.trusted)
        verify(!headset.connected)
        compare(button.text, "Доверено")
        const shortcut = {key: Qt.Key_T, modifiers: Qt.AltModifier}
        verify(pane.handleKey(shortcut))
        verify(!headset.trusted)
        compare(button.text, "Доверять")
        headset.trusted = true
        compare(button.text, "Доверено")
        headset.trusted = false
        pane.adapter = null
    }
}
