// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.private.mobileshell.quicksettingsplugin as QS
import org.kde.plasma.private.mobileshell.state as MobileShellState

QS.QuickSetting {
    id: root

    property bool wakeOn: false
    property bool busy: false

    readonly property string statusCmd: "cat /sys/bus/spi/devices/spi0.0/power/wakeup 2>/dev/null || echo disabled"

    text: "Double-Tap"
    icon: "input-touchscreen"
    status: root.busy ? "Updating…" : (root.wakeOn ? "On" : "Off")
    enabled: root.wakeOn
    settingsCommand: "sh -c 'printf display > \"${XDG_RUNTIME_DIR:-/tmp}/y700-tools-tab\" && exec plasma-open-settings kcm_y700tools'"

    function refreshState() {
        exec.connectSource(root.statusCmd);
    }

    function toggle() {
        if (root.busy) {
            return;
        }
        const target = !root.wakeOn;
        root.busy = true;
        root.wakeOn = target;
        const verb = target ? "start" : "stop";
        exec.connectSource("systemctl " + verb + " y700-double-tap-wake.service && " + root.statusCmd);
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

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            const out = (data["stdout"] || "").trim();
            disconnectSource(source);
            root.busy = false;
            if (out === "enabled") {
                root.wakeOn = true;
            } else if (out === "disabled") {
                root.wakeOn = false;
            }
        }
    }
}
