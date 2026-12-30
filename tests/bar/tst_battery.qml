import QtQuick
import QtTest
import "../../bar"

TestCase {
    name: "PanelBattery"
    when: windowShown
    visible: true
    width: 240
    height: 120

    BatteryIndicator {
        id: battery
        x: 100
        theme: Theme {}
    }

    function init() {
        battery.level = -1
        battery.charging = false
        battery.plugged = false
    }

    function test_levels() {
        for (const level of [-1, NaN, 1.2]) {
            battery.level = level
            verify(!battery.visible)
        }
        battery.level = 0
        verify(battery.visible)
        compare(battery.tooltipText, "0% · Питание от батареи")
        battery.level = 1
        battery.plugged = true
        compare(battery.tooltipText, "100% · Полностью заряжена")
        battery.level = 0.795
        compare(battery.tooltipText, "80% · Питание от сети")
    }

    function test_hover() {
        verify(!battery.visible)
        battery.level = 0.73
        battery.charging = true
        verify(battery.visible)
        const widthBefore = battery.width
        verify(!battery.hovered)
        mouseMove(battery, 10, 12)
        tryVerify(() => battery.hovered)
        compare(battery.tooltipText, "73% · Заряжается")
        compare(battery.width, widthBefore)
        mouseMove(this, 10, 90)
        tryVerify(() => !battery.hovered)
    }
}
