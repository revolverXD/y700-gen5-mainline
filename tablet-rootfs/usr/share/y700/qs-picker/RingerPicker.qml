// SPDX-License-Identifier: GPL-2.0-or-later
// Android-style inline 3-way Ringer Mode picker (Sound / Vibrate / Silent).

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
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom
                             | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityOnDemand
    LayerShell.Window.scope: "y700-qs-picker"

    property string currentMode: {
        const args = Qt.application.arguments || [];
        for (let i = 0; i < args.length; i++) {
            if (args[i] === "sound" || args[i] === "vibrate" || args[i] === "silent") {
                return args[i];
            }
        }
        return "sound";
    }

    function selectMode(mode) {
        currentMode = mode;
        MobileShell.ShellUtil.executeCommand("/usr/local/bin/y700-ringer set " + mode);
        closeTimer.restart();
    }

    Timer {
        id: closeTimer
        interval: 220
        repeat: false
        onTriggered: Qt.quit()
    }

    // Dimmed backdrop — tap outside to dismiss
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.55)
        MouseArea {
            anchors.fill: parent
            onClicked: Qt.quit()
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: Qt.quit()

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 22)
            height: contentCol.implicitHeight + Kirigami.Units.largeSpacing * 2
            radius: Kirigami.Units.cornerRadius * 2
            color: Kirigami.Theme.backgroundColor
            border.width: 1
            border.color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.16)

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: contentCol
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    Kirigami.Icon {
                        source: "audio-volume-high"
                        Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                    }
                    PlasmaComponents.Label {
                        text: "Ringer Mode"
                        font.bold: true
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                        Layout.fillWidth: true
                    }
                }

                Kirigami.Separator { Layout.fillWidth: true }

                Repeater {
                    model: [
                        { id: "sound",   title: "Sound",   desc: "Notification sounds on · Haptics full",            icon: "audio-volume-high" },
                        { id: "vibrate", title: "Vibrate", desc: "Notification sounds off · Media plays · Haptics",  icon: "notifications" },
                        { id: "silent",  title: "Silent",  desc: "All audio & haptics muted",                        icon: "audio-volume-muted" }
                    ]
                    delegate: PlasmaComponents.ItemDelegate {
                        required property var modelData
                        Layout.fillWidth: true
                        highlighted: win.currentMode === modelData.id

                        contentItem: RowLayout {
                            spacing: Kirigami.Units.mediumSpacing
                            Kirigami.Icon {
                                source: modelData.icon
                                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                PlasmaComponents.Label {
                                    text: modelData.title
                                    font.bold: win.currentMode === modelData.id
                                    Layout.fillWidth: true
                                }
                                PlasmaComponents.Label {
                                    text: modelData.desc
                                    font: Kirigami.Theme.smallFont
                                    opacity: 0.7
                                    Layout.fillWidth: true
                                }
                            }
                            Kirigami.Icon {
                                visible: win.currentMode === modelData.id
                                source: "checkmark"
                                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                            }
                        }

                        onClicked: win.selectMode(modelData.id)
                    }
                }

                Kirigami.Separator { Layout.fillWidth: true }

                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    PlasmaComponents.Button {
                        text: "Done"
                        onClicked: Qt.quit()
                    }
                }
            }
        }
    }
}
