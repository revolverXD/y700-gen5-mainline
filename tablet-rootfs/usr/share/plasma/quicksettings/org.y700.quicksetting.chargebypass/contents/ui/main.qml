// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.private.mobileshell.quicksettingsplugin as QS
import org.kde.plasma.private.mobileshell.state as MobileShellState

QS.QuickSetting {
    id: root

    property bool active: false
    property bool busy: false
    readonly property string statusCmd: "/usr/local/bin/y700-charge-bypass status | grep -q '^bypass=ON$'"
    readonly property string startCmd: "/usr/local/bin/y700-charge-bypass on"
    readonly property string stopCmd: "/usr/local/bin/y700-charge-bypass off"

    text: "Charge Bypass"
    icon: "battery-good-charging"
    enabled: root.active
    status: root.busy ? (root.active ? "Disabling…" : "Enabling…") : (root.active ? "On" : "Off")
    settingsCommand: "/usr/local/bin/y700-tools --tab bypass"

    function checkState() {
        exec.connectSource(root.statusCmd);
    }

    function toggle() {
        if (root.busy) {
            return;
        }
        root.busy = true;
        exec.connectSource(root.active ? root.stopCmd : root.startCmd);
    }

    Component.onCompleted: checkState()

    Connections {
        target: MobileShellState.ShellDBusClient
        function onIsActionDrawerOpenChanged() {
            if (MobileShellState.ShellDBusClient.isActionDrawerOpen && !root.busy) {
                root.checkState();
            }
        }
    }

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            const exitCode = data["exit code"];
            disconnectSource(source);
            if (source === root.statusCmd) {
                root.active = (exitCode === 0);
                root.busy = false;
            } else {
                root.checkState();
            }
        }
    }
}
