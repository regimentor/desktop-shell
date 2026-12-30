import QtQuick
import Quickshell
import "shared"

ShellRoot {
    id: root
    property int calls: 0
    property int step: 0
    function action(enabled, children) {
        return {enabled, hasChildren: !!children, items: children, text: "Action", icon: "",
            isSeparator: false, buttonType: 0, triggered: () => ++root.calls}
    }
    DaevoxTheme { id: paletteTheme }
    PanelWindow {
        anchors { top: true; right: true }
        implicitWidth: 48
        implicitHeight: 24
        color: "transparent"
        Item { id: first; width: 24; height: 24 }
        Item { id: second; x: 24; width: 24; height: 24 }
        DaevoxTooltip {
            id: tip
            theme: paletteTheme
            target: first
            hovered: false
            text: "Test"
            delay: 150
        }
        DaevoxContextMenu {
            id: menu
            // Synthetic opening has no Wayland input serial for a popup grab.
            grabFocus: false
            theme: paletteTheme
            source: Component {
                QtObject {
                    required property var handle
                    readonly property var children: ({values: handle.items})
                }
            }
        }
    }
    Timer {
        running: true
        repeat: true
        interval: 100
        onTriggered: {
            switch (++root.step) {
            case 1: tip.hovered = true; break
            case 2: tip.hovered = false; break
            case 3:
                if (tip.visible) console.error("FAIL cancellation")
                tip.target = second
                tip.hovered = true
                break
            case 5:
                if (!tip.visible) console.error("FAIL tooltip")
                tip.hovered = false
                menu.open(second, {items: [root.action(false), root.action(true, [root.action(true)])]})
                break
            case 6:
                if (!menu.visible || menu.target !== second) console.error("FAIL target")
                menu.currentPage.choose(menu.currentPage.entries[0])
                if (root.calls || !menu.visible) console.error("FAIL disabled")
                menu.currentPage.select(1)
                menu.currentPage.choose(menu.currentPage.entries[1])
                break
            case 7:
                if (menu.currentPage.entries.length !== 1) console.error("FAIL submenu")
                menu.back()
                if (menu.currentPage.entries.length !== 2) console.error("FAIL back")
                menu.currentPage.choose(menu.currentPage.entries[1])
                menu.currentPage.choose(menu.currentPage.entries[0])
                break
            case 8:
                if (menu.visible || root.calls !== 1) console.error("FAIL action")
                else console.log("POPUPS_PASS")
                Qt.quit()
            }
        }
    }
}
