// SPDX-License-Identifier: GPL-2.0-or-later
// User override for org.kde.plasma.quicksetting.waydroid:
// Queries `systemctl --user is-active droidloom.service` whenever the action
// drawer opens so launching an Android app directly updates the tile immediately.

import QtQuick

import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.private.mobileshell.quicksettingsplugin as QS
import org.kde.plasma.private.mobileshell.state as MobileShellState

QS.QuickSetting {
    id: root

    property string unitState: "inactive"
    property bool busy: false

    readonly property string checkCmd: "systemctl --user is-active droidloom.service || true"

    text: i18nc("@action:button", "Droidloom")
    icon: "folder-android-symbolic"
    settingsCommand: "/usr/local/bin/y700-tools --tab droidloom"
    enabled: root.unitState === "active" || root.unitState === "activating"
    status: {
        if (root.unitState === "active") return i18nc("@info:status", "Running");
        if (root.unitState === "activating") return i18nc("@info:status", "Starting…");
        if (root.unitState === "deactivating") return i18nc("@info:status", "Stopping…");
        return i18nc("@info:status", "Stopped");
    }

    function refreshState() {
        exec.connectSource(root.checkCmd);
    }

    function toggle() {
        if (root.busy) {
            return;
        }
        root.busy = true;
        if (root.unitState === "active" || root.unitState === "activating") {
            root.unitState = "deactivating";
            exec.connectSource("systemctl --user stop droidloom.service && " + root.checkCmd);
        } else {
            root.unitState = "activating";
            exec.connectSource("systemctl --user start droidloom.service && " + root.checkCmd);
        }
    }

    Component.onCompleted: refreshState()

    Connections {
        target: MobileShellState.ShellDBusClient
        function onIsActionDrawerOpenChanged() {
            if (MobileShellState.ShellDBusClient.isActionDrawerOpen) {
                root.refreshState();
            }
        }
    }

    Timer {
        id: pollTimer
        interval: 2500
        repeat: true
        running: MobileShellState.ShellDBusClient.isActionDrawerOpen
        onTriggered: root.refreshState()
    }

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            const out = (data["stdout"] || "").trim().split("\n");
            const last = out.length > 0 ? out[out.length - 1].trim() : "";
            disconnectSource(source);
            root.busy = false;
            if (last === "active" || last === "activating" || last === "deactivating" || last === "inactive" || last === "failed") {
                root.unitState = last;
            }
        }
    }
}
