pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Services.UPower

Scope {
    id: root
    required property var desktop
    property var batteries: []
    SysfsBattery { id: fallback; active: !UPower.displayDevice?.ready }
    readonly property var battery: {
        const device = UPower.displayDevice
        if (fallback.active) return fallback.battery
        if (!device.isPresent || device.type !== UPowerDeviceType.Battery)
            return null
        return {
            level: device.percentage,
            charging: device.state === UPowerDeviceState.Charging,
            plugged: !UPower.onBattery
        }
    }
    AppIconResolver { id: iconResolver }
    SystemClock { id: wallClock; precision: SystemClock.Minutes }
    Variants {
        model: Quickshell.screens
        Bar {
            required property var modelData
            screen: modelData
            state: root.desktop
            icons: iconResolver
            clock: wallClock
            batteries: root.batteries
            battery: root.battery
        }
    }
}
