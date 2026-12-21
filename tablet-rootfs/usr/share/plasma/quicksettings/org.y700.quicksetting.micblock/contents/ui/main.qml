// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.private.mobileshell.quicksettingsplugin as QS
import org.kde.plasma.private.mobileshell.state as MobileShellState

QS.QuickSetting {
    id: root
    property bool allowed: true

    readonly property string statusCmd: "/usr/local/bin/y700-privacy-kill status"
    readonly property string toggleCmd: "/usr/local/bin/y700-privacy-kill toggle mic"

    text: i18n("Mic Access")
    status: root.allowed ? i18n("Allowed") : i18n("Blocked")
    icon: root.allowed ? "audio-input-microphone" : "microphone-sensitivity-muted"
    enabled: root.allowed
    settingsCommand: "/usr/local/bin/y700-tools --tab privacy"

    function refreshState() { exec.connectSource(root.statusCmd); }
    function toggle() { exec.connectSource(root.toggleCmd); }

    Component.onCompleted: refreshState()
    Connections {
        target: MobileShellState.ShellDBusClient
        function onIsActionDrawerOpenChanged() {
            if (MobileShellState.ShellDBusClient.isActionDrawerOpen) root.refreshState();
        }
    }

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            const out = (data["stdout"] || "").trim();
            disconnectSource(source);
            const lines = out.split("\n");
            for (let i = 0; i < lines.length; i++) {
                if (lines[i].indexOf("mic=") === 0) {
                    root.allowed = lines[i].substring(4).trim() !== "blocked";
                }
            }
        }
    }
}
