import QtQuick
import QtTest
import Quickshell
import "../../launcher"
import "../../launcher/dev" as Dev

ShellRoot {
    id: root
    property int phase: 0
    Dev.DevModel { id: backend }
    QtObject {
        id: desktopState
        property string language: "EN"
        function screenFor(screens) { return screens[0]; }
    }
    Launcher { id: window; desktop: desktopState; devModel: backend }
    TestCase { id: tester; when: false }
    function check(value, message) {
        if (!value) { console.error("DEV_FAIL", message); Qt.quit(); }
    }
    Timer {
        running: true
        repeat: true
        interval: 80
        onTriggered: {
            const pane = tester.findChild(window, "devPane");
            const field = tester.findChild(window, "launcherSearch");
            if (root.phase === 0) {
                window.openMode("dev");
                root.check(window.mode === "dev", "open");
                root.phase++;
            } else if (root.phase === 1 && backend.ready) {
                root.check(pane.rows.length === 3 && pane.selected.status === "Running", "container");
                window.handleKey({key: Qt.Key_Down, modifiers: 0}, true);
                root.check(pane.selected.status === "forwarded", "forwarded");
                field.text = "conflict";
                root.check(pane.rows.length === 1 && pane.selected.p.source === 4000, "conflict search");
                field.text = "3000";
                root.check(pane.selected.address === "127.0.0.1:3000", "port search");
                field.text = "dev";
                root.check(pane.rows.length === 3, "container search");
                field.text = "conflict";
                window.handleKey({key: Qt.Key_Tab, modifiers: 0}, true);
                root.check(pane.action === 1, "tab");
                window.handleKey({key: Qt.Key_Backtab, modifiers: 0}, true);
                window.handleKey({key: Qt.Key_Return, modifiers: 0}, true);
                root.phase++;
            } else if (root.phase === 2 && pane.hint === "denied") {
                root.phase++;
            } else if (root.phase === 3 && !backend.ready) {
                root.check(pane.rows.length === 0, "clear stale state");
                root.phase++;
            } else if (root.phase === 4 && backend.ready) {
                root.check(pane.rows.length === 1, "reconnect");
                window.handleKey({key: Qt.Key_Escape, modifiers: 0}, true);
                root.check(field.text === "", "escape search");
                window.closeImmediately();
                console.log("DEV_PASS");
                Qt.quit();
            }
        }
    }
}
