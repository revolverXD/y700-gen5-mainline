// SPDX-License-Identifier: GPL-2.0-or-later
// Android-style floating Rotate Suggestion Button (bottom-right corner, 6 s timeout).

import QtQuick
import QtQuick.Window

import org.kde.kirigami as Kirigami
import org.kde.layershell 1.0 as LayerShell
import org.kde.plasma.private.mobileshell as MobileShell

Window {
    id: win
    visible: true
    color: "transparent"
    width: 64
    height: 64

    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorRight
    LayerShell.Window.margins.bottom: Kirigami.Units.gridUnit * 1.5
    LayerShell.Window.margins.right: Kirigami.Units.gridUnit * 1.5
    LayerShell.Window.exclusionZone: 0
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.scope: "y700-rotate-suggest"

    readonly property string targetRotation: {
        const args = Qt.application.arguments || [];
        const sep = args.indexOf("--");
        if (sep >= 0 && sep + 1 < args.length) {
            return args[sep + 1];
        }
        return "normal";
    }

    MobileShell.HapticsEffect {
        id: haptics
    }

    Timer {
        interval: 6000
        running: true
        repeat: false
        onTriggered: Qt.quit()
    }

    Rectangle {
        id: pill
        anchors.centerIn: parent
        width: 54
        height: 54
        radius: 27
        color: ma.pressed
            ? Kirigami.Theme.highlightColor
            : Qt.rgba(Kirigami.Theme.backgroundColor.r, Kirigami.Theme.backgroundColor.g, Kirigami.Theme.backgroundColor.b, 0.92)
        border.width: 2
        border.color: Kirigami.Theme.highlightColor

        Kirigami.Icon {
            anchors.centerIn: parent
            width: 28
            height: 28
            source: "object-rotate-right"
            color: ma.pressed ? "#ffffff" : Kirigami.Theme.textColor
        }

        MouseArea {
            id: ma
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onPressed: haptics.buttonVibrate()
            onClicked: {
                MobileShell.ShellUtil.executeCommand("/usr/local/bin/y700-rotate-suggest apply " + win.targetRotation);
                Qt.quit();
            }
        }
    }
}
