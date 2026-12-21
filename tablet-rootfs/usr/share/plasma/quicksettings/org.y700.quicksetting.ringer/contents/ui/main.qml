// SPDX-License-Identifier: GPL-2.0-or-later
// 3-way Android-style Ringer Mode quick setting: Sound -> Vibrate -> Silent.
// Tap main tile to cycle; tap bottom-right chevron for inline 3-way picker.

import QtQuick

import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.private.mobileshell.quicksettingsplugin as QS
import org.kde.plasma.private.mobileshell.state as MobileShellState

QS.QuickSetting {
    id: root

    property string mode: "sound"

    readonly property string getCmd: "/usr/local/bin/y700-ringer get"
    readonly property string cycleCmd: "/usr/local/bin/y700-ringer cycle"

    text: i18n("Ringer")
    status: {
        if (root.mode === "vibrate") return i18n("Vibrate");
        if (root.mode === "silent") return i18n("Silent");
        return i18n("Sound");
    }
    icon: {
        if (root.mode === "vibrate") return "notifications";
        if (root.mode === "silent") return "audio-volume-muted";
        return "audio-volume-high";
    }
    enabled: root.mode !== "silent"
    settingsCommand: "y700-picker:ringer"

    function refreshState() {
        exec.connectSource(root.getCmd);
    }

    function toggle() {
        exec.connectSource(root.cycleCmd);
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
            if (out === "sound" || out === "vibrate" || out === "silent") {
                root.mode = out;
            }
        }
    }
}
