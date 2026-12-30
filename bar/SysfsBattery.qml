import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    required property bool active
    property var battery: null

    // One shared reader for all screens when UPower has no display device.
    Timer {
        running: root.active
        triggeredOnStart: true
        repeat: true
        interval: 10000
        onTriggered: reader.running = true
    }
    Process {
        id: reader
        command: ["sh", "-c", `
            pack=
            status=Unknown
            online=0
            for dev in /sys/class/power_supply/*; do
                [ -r "$dev/type" ] && read -r type < "$dev/type" || continue
                case "$type" in
                    Battery)
                        if [ -r "$dev/scope" ]; then
                            read -r scope < "$dev/scope"
                            [ "$scope" = Device ] && continue
                        fi
                        if [ -r "$dev/present" ]; then
                            read -r present < "$dev/present"
                            [ "$present" = 1 ] || continue
                        fi
                        # Leave aggregation of multiple batteries to UPower.
                        [ -z "$pack" ] || exit 0
                        pack=$dev ;;
                    Mains|USB*)
                        [ -r "$dev/online" ] && read -r connected < "$dev/online" &&
                            [ "$connected" = 1 ] && online=1 ;;
                esac
            done
            [ -n "$pack" ] && [ -r "$pack/capacity" ] && read -r capacity < "$pack/capacity" || exit 0
            [ -r "$pack/status" ] && read -r status < "$pack/status"
            echo "$capacity $online $status"
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                const fields = /^(\d+) ([01]) (.*)$/.exec(text.trim())
                root.battery = fields ? {
                    level: Number(fields[1]) / 100,
                    plugged: fields[2] === "1",
                    charging: fields[3] === "Charging"
                } : null
            }
        }
    }
}
