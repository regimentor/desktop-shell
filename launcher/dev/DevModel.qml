pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    property string path: Quickshell.env("XDG_RUNTIME_DIR") + "/daevox-dev.sock"
    property bool ready: false
    property bool incus: false
    property var containers: []
    property string error: ""
    property string actionError: ""
    property var stream: null
    property var request: null
    property int retryMs: 500
    property string previous: ""
    readonly property bool busy: request !== null

    Component.onCompleted: subscribe()
    function subscribe(): void {
        stream = factory.createObject(root, {payload: {v: 1, op: "subscribe"}});
        watchdog.restart();
        stream.connected = true;
    }
    function command(op: string, container: var, port: int, host: int): void {
        if (!ready || busy) return;
        actionError = "";
        request = factory.createObject(root, {payload: {v: 1, op, project: container.project,
            name: container.name, enabled: !container.auto, port, host}});
        deadline.restart();
        request.connected = true;
    }
    function finish(socket: var, reason: string): void {
        if (!socket) return;
        if (socket === stream) {
            stream = null;
            watchdog.stop();
            ready = incus = false;
            containers = [];
            previous = "";
            error = reason;
            retry.interval = retryMs;
            retryMs = Math.min(15000, retryMs * 2);
            retry.restart();
        } else if (socket === request) {
            request = null;
            deadline.stop();
            actionError = reason;
        } else return;
        socket.connected = false;
        socket.destroy();
    }
    function receive(socket: var, data: string): void {
        try {
            if (socket === stream && data === previous && data.length) {
                watchdog.restart();
                return;
            }
            const state = JSON.parse(data);
            if (state.v !== 1) throw Error("IPC version");
            if (socket === request) {
                finish(socket, state.error || "");
            } else if (socket === stream) {
                if (!Array.isArray(state.containers)) throw Error(state.error || "IPC snapshot");
                previous = data;
                containers = state.containers;
                incus = state.incus;
                ready = true;
                error = state.error || "";
                retryMs = 500;
                watchdog.restart();
            }
        } catch (e) { finish(socket, String(e)); }
    }
    function launch(c: var, codex: bool): void {
        if (!ready || c.status !== "Running") return;
        const args = ["uwsm", "app", "-t", "service", "--", "ghostty", "-e",
            "incus", "exec", "--force-local", "--project", c.project, "-t", c.name, "--", "runuser", "-l", c.user];
        if (codex) args.push("-c", 'exec "$SHELL" -ic "exec codex"');
        Quickshell.execDetached(args);
    }
    Timer { id: retry; onTriggered: root.subscribe() }
    Timer { id: watchdog; interval: 22000; onTriggered: root.finish(root.stream, "IPC timeout") }
    Timer { id: deadline; interval: 28000; onTriggered: root.finish(root.request, "Action timeout") }
    Component {
        id: factory
        Socket {
            id: socket
            required property var payload
            path: root.path
            parser: SplitParser { onRead: data => root.receive(socket, data) }
            onConnectionStateChanged: {
                if (connected) {
                    write(JSON.stringify(payload) + "\n");
                    flush();
                } else Qt.callLater(() => root.finish(socket, "Disconnected"));
            }
            onError: Qt.callLater(() => root.finish(socket, "Backend unavailable"))
        }
    }
}
