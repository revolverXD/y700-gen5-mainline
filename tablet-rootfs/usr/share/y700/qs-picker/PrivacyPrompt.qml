// SPDX-License-Identifier: GPL-2.0-or-later
// Android-style dismissible top privacy alert banner (Wayland LayerShell Overlay).
// Appears when Mic, Camera, or Location is accessed; stays on screen until
// user taps Dismiss or Block Now.

import QtQuick
import QtQuick.Layouts
import QtQuick.Window

import org.kde.kirigami as Kirigami
import org.kde.layershell 1.0 as LayerShell
import org.kde.plasma.components 3.0 as PlasmaComponents
import org.kde.plasma.private.mobileshell as MobileShell

Window {
    id: win
    visible: true
    color: "transparent"

    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.margins.top: Kirigami.Units.gridUnit * 1.5
    LayerShell.Window.margins.left: Kirigami.Units.largeSpacing
    LayerShell.Window.margins.right: Kirigami.Units.largeSpacing
    LayerShell.Window.exclusionZone: 0
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.scope: "y700-privacy-prompt"

    height: banner.implicitHeight + Kirigami.Units.smallSpacing * 2

    readonly property var parsedArgs: {
        const args = Qt.application.arguments || [];
        const sep = args.indexOf("--");
        if (sep >= 0 && sep + 2 < args.length) {
            return { sensor: args[sep + 1], app: args.slice(sep + 2).join(" ") };
        }
        return { sensor: "mic", app: "An app" };
    }

    readonly property string sensor: parsedArgs.sensor
    readonly property string appName: parsedArgs.app

    readonly property string sensorLabel: {
        if (sensor === "camera") return "Camera";
        if (sensor === "location") return "Location";
        return "Microphone";
    }

    readonly property string sensorIcon: {
        if (sensor === "camera") return "camera-web";
        if (sensor === "location") return "mark-location";
        return "audio-input-microphone";
    }

    Rectangle {
        id: banner
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: Math.min(parent.width, Kirigami.Units.gridUnit * 28)
        implicitHeight: row.implicitHeight + Kirigami.Units.largeSpacing * 2
        radius: height / 2
        color: "#1b2e1e"
        border.width: 2
        border.color: "#3ddc84"

        RowLayout {
            id: row
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.largeSpacing
            anchors.topMargin: Kirigami.Units.smallSpacing
            anchors.bottomMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.mediumSpacing

            // Android-style green privacy indicator pill
            Rectangle {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                radius: 16
                color: "#3ddc84"

                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: 18
                    height: 18
                    source: win.sensorIcon
                    color: "#0b1f0e"
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: win.sensorLabel + " in use"
                    font.bold: true
                    color: "#ffffff"
                    elide: Text.ElideRight
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: win.appName + " is accessing " + win.sensorLabel.toLowerCase()
                    font: Kirigami.Theme.smallFont
                    color: "#cce8d0"
                    elide: Text.ElideRight
                }
            }

            PlasmaComponents.Button {
                text: "Block"
                icon.name: "action-unavailable-symbolic"
                onClicked: {
                    MobileShell.ShellUtil.executeCommand("/usr/local/bin/y700-privacy-kill set " + win.sensor + " block");
                    Qt.quit();
                }
            }

            PlasmaComponents.Button {
                text: "Dismiss"
                onClicked: Qt.quit()
            }
        }
    }
}
