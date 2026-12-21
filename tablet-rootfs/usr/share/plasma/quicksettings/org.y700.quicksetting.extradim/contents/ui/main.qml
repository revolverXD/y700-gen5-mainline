// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.private.mobileshell.quicksettingsplugin as QS
import org.kde.plasma.private.mobileshell.state as MobileShellState

QS.QuickSetting {
    id: root

    property bool active: false
    property int dimmingPct: 100

    readonly property string statusCmd: "/usr/local/bin/y700-extra-dim status"
    readonly property string toggleCmd: "/usr/local/bin/y700-extra-dim toggle"

    text: i18n("Extra Dim")
    status: root.active ? i18n("%1% brightness", root.dimmingPct) : i18n("Off")
    icon: "brightness-low"
    enabled: root.active
    settingsCommand: "y700-picker:extradim"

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
                const l = lines[i];
                if (l.indexOf("enabled=") === 0) root.active = l.substring(8).trim() === "1";
                else if (l.indexOf("dimming=") === 0) root.dimmingPct = parseInt(l.substring(8).trim(), 10) || 100;
            }
        }
    }
}
