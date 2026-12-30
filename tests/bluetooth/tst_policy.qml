import QtQuick
import QtTest
import "../../launcher/bluetooth"
import "../../launcher/audio/Profiles.js" as Profiles

TestCase {
    name: "BluetoothPolicy"
    QtObject {
        id: headphones
        property string dbusPath: "/headphones"
        property string name: "Headphones"
        property string address: "00:11:22:33:44:55"
        property bool connected: false
        property bool paired: true
        property bool batteryAvailable: true
        property real battery: 0.8
    }
    QtObject {
        id: agent
        signal changed()
        signal finished(string device, string method, string error)
        property bool unlocked: true
        property bool ready: true
        property var preferences: ({})
        property int attempts: 0
        property int notices: 0
        function perform(device, method, value) {
            attempts++
            finished(device, method, "Failed")
        }
        function notify(title, message) { notices++ }
    }
    QtObject {
        id: audio
        property bool ready: true
        property var outputs: []
        property int changes: 0
        signal outputChosen()
        function setDefaultOutput(node) { changes++ }
    }
    DevicePolicy {
        id: policy
        device: headphones
        agent: agent
        audio: audio
        retryDelay: 10
        powered: true
    }
    function init() {
        agent.preferences = {}
        headphones.connected = false
        headphones.battery = 0.8
        headphones.paired = true
        policy.powered = true
        policy.silenced = false
        policy.setManual(false)
        agent.attempts = agent.notices = audio.changes = 0
        audio.outputs = []
    }
    function test_retries() {
        wait(60)
        compare(agent.attempts,0)
        agent.preferences = {"/headphones": {reconnect:true}}
        tryCompare(agent, "attempts", 3)
        wait(90)
        compare(agent.attempts,3)
        headphones.connected = true
        policy.setManual(true)
        headphones.connected = false
        wait(70)
        compare(agent.attempts,3)
        policy.setManual(false)
        policy.powered = false
        wait(70)
        compare(agent.attempts,3)
        policy.powered = true
        headphones.paired = false
        wait(70)
        compare(agent.attempts,3)
    }
    function test_delayedOutput() {
        agent.preferences = {"/headphones": {output:true}}
        headphones.connected = true
        const node = {properties:{"api.bluez5.address":headphones.address}}
        audio.outputs = [node]
        tryCompare(audio, "changes", 1)
        headphones.connected = false
        audio.outputs = []
        headphones.connected = true
        audio.outputChosen()
        audio.outputs = [node]
        wait(30)
        compare(audio.changes, 1)
    }
    function test_notifications() {
        headphones.connected = true
        headphones.battery = 0.19
        headphones.battery = 0.18
        compare(agent.notices, 2)
        headphones.battery = 0.22
        headphones.battery = 0.31
        headphones.battery = 0.2
        compare(agent.notices, 3)
        policy.silenced = true
        headphones.connected = false
        compare(agent.notices, 3)
    }
    function test_profiles() {
        const cards = [{name:"bluez_card.test",active_profile:"a2dp-sink",profiles:{
            "a2dp-sink":{}, "headset-head-unit-msbc":{}, "headset-head-unit-cvsd":{available:"no"}, off:{}
        }},{name:"alsa_card.test",profiles:{"a2dp-sink":{}}}]
        const rows = Profiles.rows(cards)
        compare(rows.length, 2)
        verify(rows[0].current)
        verify(rows[1].title.includes("HFP"))
    }
}
