// SPDX-License-Identifier: LGPL-2.0-or-later
import QtQuick

import org.kde.plasma.private.mobileshell as MobileShell
import org.kde.plasma.private.mobileshell.state as MobileShellState
import org.kde.plasma.private.mobileshell.quicksettingsplugin as QS

QS.QuickSetting {
    text: i18n("Sound")
    icon: MobileShell.AudioInfo.icon
    status: {
        if (!MobileShell.AudioInfo.isVisible) {
            return i18n("No audio devices");
        }
        return i18n("%1%", MobileShell.AudioInfo.volumeValue);
    }
    enabled: false
    settingsCommand: "y700-picker:audio"

    function toggle() {
        MobileShellState.ShellDBusClient.closeActionDrawer();
        MobileShellState.ShellDBusClient.showVolumeOSD();
    }
}
