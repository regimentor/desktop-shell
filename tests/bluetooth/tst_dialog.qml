import QtQuick
import QtTest
import "../../launcher/bluetooth"
import "../../launcher"

TestCase {
    name: "BluetoothDialogs"
    when: windowShown
    visible: true
    width: 540
    height: 280
    Theme { id: theme }
    QtObject {
        id: pad
        property string dbusPath: "/pad"
        property string name: "DualSense Wireless Controller"
        property string address: "00:11:22:33:44:55"
        property bool connected: false
        property bool paired: true
        property bool trusted: false
        property bool batteryAvailable: false
    }
    QtObject {
        id: radio
        property bool enabled: true
        property bool discovering: false
        property QtObject devices: QtObject { property var values: [pad] }
    }
    QtObject {
        id: agent
        signal changed()
        signal finished(string device, string method, string error)
        property var prompt: ({})
        property var preferences: ({})
        property bool unlocked: true
        property bool ready: true
        property bool useDefault: false
        property bool defaultGranted: false
        property string problem: ""
        property string last: ""
        function cancel() { last = "cancel"; prompt = {} }
        function accept(input) { last = "accept:" + input; prompt = {} }
        function perform(path, method, value) { last = method + ":" + value }
        function save(path, reconnect, output) { preferences = {"/pad":{reconnect,output}} }
    }
    BluetoothPane {
        id: pane
        anchors.fill: parent
        theme: theme
        adapter: radio
        agent: agent
        active: false
        query: ""
    }
    function test_agentSwitch() {
        const open = {key: Qt.Key_A, modifiers: Qt.AltModifier}
        pane.handleKey(open)
        const control = findChild(pane, "bluetoothAgentSwitch")
        verify(control.visible && !control.checked)
        verify(!findChild(pane, "bluetoothSubmit").visible)
        waitForRendering(pane)
        mouseClick(control)
        verify(agent.useDefault && pane.modal)
        pane.handleKey({key: Qt.Key_Escape})
        pane.handleKey(open)
        verify(control.checked)
        keyClick(Qt.Key_Space)
        verify(!agent.useDefault && radio.enabled)
        agent.useDefault = true
        verify(control.checked)
        agent.useDefault = false
        pane.handleKey({key: Qt.Key_Escape})
    }
    function test_auth() {
        agent.prompt = {device:"/pad", kind:"passkey"}
        tryVerify(() => pane.modal)
        const field = findChild(pane, "bluetoothInput")
        const submit = findChild(pane, "bluetoothSubmit")
        field.text = "abc"
        verify(!submit.enabled)
        field.text = "000042"
        waitForRendering(pane)
        mouseClick(submit)
        compare(agent.last, "accept:000042")
        verify(!pane.modal)
        compare(field.text, "")
        agent.prompt = {device:"/pad", kind:"authorize"}
        agent.unlocked = false
        agent.changed()
        compare(agent.last, "cancel")
        verify(!pane.modal)
        agent.unlocked = true
        agent.prompt = {device:"/pad", kind:"confirm", value:"123456"}
        radio.devices.values = []
        verify(!pane.modal)
        verify(!agent.prompt.kind)
        radio.devices.values = [pad]
    }
    function test_device() {
        const submit = findChild(pane, "bluetoothSubmit")
        const field = findChild(pane, "bluetoothInput")
        const edit = {key:Qt.Key_E, modifiers:Qt.AltModifier}
        pane.handleKey(edit)
        verify(pane.modal)
        field.text = "Gamepad"
        waitForRendering(pane)
        mouseClick(submit)
        compare(agent.last, "Rename:Gamepad")
        pane.handleKey(edit)
        waitForRendering(pane)
        mouseClick(findChild(pane,"bluetoothForget"))
        compare(submit.text, "Забыть")
        waitForRendering(pane)
        compare(agent.last, "Rename:Gamepad")
        mouseClick(submit)
        verify(agent.last.startsWith("RemoveDevice:"))
        verify(!pad.trusted)
    }
    function test_failure() {
        pane.handleKey({key:Qt.Key_Return})
        compare(agent.last,"Connect:")
        pad.connected = true
        agent.finished("/pad","Connect","Rejected")
        verify(pane.hint.includes("отклонено") || pane.hint.includes("отклонён"))
    }
}
