pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "../../shared" as Shared

Item {
    id: root
    objectName: "devPane"
    required property var theme
    required property var backend
    required property var keyHandler
    property string query: ""
    property string selectedKey: ""
    property int action: 0
    readonly property var rows: buildRows()
    readonly property int selectedIndex: Math.max(0, rows.findIndex(r => r.key === selectedKey))
    readonly property var selected: rows[selectedIndex] || null
    readonly property var actions: choices(selected)
    readonly property string hint: backend?.actionError || backend?.error || selected?.c.error ||
        (backend?.busy ? "Выполняется…" : "↑ ↓ Выбор · Tab Действие · Enter Выполнить")
    signal searchFocusRequested()
    signal launched()

    function buildRows(): var {
        const result = [];
        const needle = query.trim().toLowerCase();
        for (const c of backend?.containers || []) {
            const key = c.project + "/" + c.name;
            const detail = [c.os, ...(c.ip || []), c.auto ? "Auto on" : "Auto off"].join("  ");
            const matches = [key, detail, c.status, c.error].join(" ").toLowerCase().includes(needle);
            if (matches) result.push({key, c, title: key, detail: c.error || detail, status: c.status});
            for (const p of c.ports || []) {
                const address = "127.0.0.1:" + p.host;
                const title = c.name + ":" + p.source + " → " + address;
                const reason = "TCP  " + (p.address || "") + "  " + p.reason;
                if (matches || [title, reason, p.status].join(" ").toLowerCase().includes(needle))
                    result.push({key: key + ":" + p.source, c, p, title, address, detail: reason, status: p.status});
            }
        }
        return result;
    }
    function choices(row: var): var {
        if (!row) return [];
        if (row.p) {
            const items = row.status === "forwarded" ? ["Copy", "HTTP", "HTTPS"] : [];
            return items.concat([row.p.excluded ? "Restore" : "Exclude", "Map"]);
        }
        const items = row.status === "Running" ? ["Terminal", "Codex", "Restart", "Stop"]
            : row.status === "Stopped" ? ["Start"] : [];
        return items.concat([row.c.auto ? "Auto off" : "Auto on"]);
    }
    function choose(i: int): void {
        selectedKey = rows[i].key;
        action = 0;
        list.positionViewAtIndex(i, ListView.Contain);
    }
    function activate(label: string): void {
        if (!selected || !backend?.ready || backend.busy) return;
        const r = selected;
        if (label === "Terminal" || label === "Codex") {
            backend.launch(r.c, label === "Codex");
            launched();
        } else if (label === "Copy") {
            clipboard.text = r.address;
            clipboard.selectAll();
            clipboard.copy();
        } else if (label === "HTTP" || label === "HTTPS") {
            Qt.openUrlExternally(label.toLowerCase() + "://" + r.address);
            launched();
        } else if (label === "Map") {
            mapping.text = String(r.p.host);
            mapping.visible = true;
            mapping.forceActiveFocus();
            mapping.selectAll();
        } else backend.command(label.startsWith("Auto") ? "auto" : label.toLowerCase(), r.c, r.p?.source || 0, 0);
    }
    function handleKey(event: var): bool {
        if (!rows.length) return false;
        const k = event.key;
        if (k === Qt.Key_Up || k === Qt.Key_Down)
            choose((selectedIndex + rows.length + (k === Qt.Key_Up ? -1 : 1)) % rows.length);
        else if (k === Qt.Key_Tab || k === Qt.Key_Backtab)
            action = (action + actions.length + (k === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1)) % actions.length;
        else if (k === Qt.Key_Enter || k === Qt.Key_Return) {
            if (!event.isAutoRepeat) activate(actions[action]);
        } else return false;
        return true;
    }
    onQueryChanged: { selectedKey = ""; action = 0; }
    onVisibleChanged: { mapping.visible = false; action = 0; selectedKey = ""; }
    onActionsChanged: if (action >= actions.length) action = 0
    onSelectedChanged: if (mapping.visible) { mapping.visible = false; searchFocusRequested(); }

    TextInput { id: clipboard; visible: false }
    component Caption: Text {
        font.family: root.theme.fontFamily
        font.pixelSize: root.theme.fontSize
        color: root.theme.text
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    ListView {
        id: list
        anchors.fill: parent
        anchors.bottomMargin: 42
        clip: true
        model: root.rows
        currentIndex: root.selectedIndex
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: root.theme.motionQuick
        highlight: Rectangle { radius: 7; color: root.theme.surface }
        ScrollBar.vertical: ScrollBar {}
        delegate: Item {
            id: row
            required property int index
            required property var modelData
            width: list.width
            height: root.theme.rowHeight
            Shared.Icon {
                x: row.modelData.p ? 20 : 6
                anchors.verticalCenter: parent.verticalCenter
                name: row.modelData.p ? "filter" : "dev"
                color: row.ListView.isCurrentItem ? root.theme.accent : root.theme.textMuted
            }
            Column {
                x: 48
                width: row.width - 155
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Caption { width: parent.width; text: row.modelData.title }
                Caption {
                    width: parent.width
                    text: row.modelData.detail
                    color: root.theme.textMuted
                    font.pixelSize: root.theme.smallFontSize
                }
            }
            Caption {
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                text: row.modelData.status
                color: ["conflict", "error", "Error", "Unavailable"].includes(text) ? root.theme.urgent : root.theme.accent
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: { root.choose(row.index); root.searchFocusRequested(); }
                ToolTip.visible: containsMouse
                hoverEnabled: true
                ToolTip.text: row.modelData.detail
            }
        }
        Caption {
            anchors.centerIn: parent
            visible: !list.count
            color: root.theme.textMuted
            text: !root.backend?.ready ? "Dev Environments · backend недоступен"
                : root.query ? "Нет совпадений" : "Нет доступных окружений"
        }
    }
    Row {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 5
        spacing: 5
        visible: !mapping.visible
        enabled: !root.backend?.busy
        Repeater {
            model: root.actions
            delegate: Button {
                id: button
                required property string modelData
                required property int index
                focusPolicy: Qt.NoFocus
                text: modelData
                height: 30
                horizontalPadding: 9
                contentItem: Caption {
                    text: button.text
                    font.pixelSize: root.theme.smallFontSize
                    verticalAlignment: Text.AlignVCenter
                    color: button.index === root.action ? root.theme.accent : root.theme.text
                }
                background: Rectangle {
                    radius: 7
                    color: button.hovered ? root.theme.surface : root.theme.background
                    border.color: button.index === root.action ? root.theme.accent : root.theme.border
                }
                onClicked: { root.action = index; root.activate(modelData); }
            }
        }
    }
    TextField {
        id: mapping
        visible: false
        anchors.bottom: parent.bottom
        width: parent.width
        height: 36
        color: root.theme.accent
        font.family: root.theme.fontFamily
        background: Rectangle { radius: 7; color: root.theme.surface }
        validator: IntValidator { bottom: 1; top: 65535 }
        maximumLength: 5
        Caption { anchors.centerIn: parent; text: "Порт хоста · Enter сохранить" }
        onAccepted: {
            root.backend.command("map", root.selected.c, root.selected.p.source, Number(text));
            visible = false;
            root.searchFocusRequested();
        }
        Keys.onEscapePressed: { visible = false; root.searchFocusRequested(); }
        Keys.onPressed: event => { if (event.modifiers & Qt.AltModifier) root.keyHandler(event); }
    }
}
