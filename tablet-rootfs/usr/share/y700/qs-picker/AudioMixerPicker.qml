// SPDX-License-Identifier: GPL-2.0-or-later
// Android/Samsung-style Per-App Volume Mixer & Output Switcher overlay.

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window

import org.kde.kirigami as Kirigami
import org.kde.layershell 1.0 as LayerShell
import org.kde.plasma.components 3.0 as PlasmaComponents
import org.kde.plasma.private.mobileshell as MobileShell
import org.kde.plasma.private.volume as PulseAudio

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

    PulseAudio.SinkModel {
        id: sinkModel
    }

    PulseAudio.SinkInputModel {
        id: sinkInputModel
    }

    function pctFromVol(v) {
        return Math.round((v / PulseAudio.PulseAudio.NormalVolume) * 100);
    }

    function volFromPct(pct) {
        return Math.round((pct / 100.0) * PulseAudio.PulseAudio.NormalVolume);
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
            width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 25)
            height: Math.min(parent.height - Kirigami.Units.gridUnit * 4, contentCol.implicitHeight + Kirigami.Units.largeSpacing * 2)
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
                        source: "audio-speakers"
                        Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                    }
                    PlasmaComponents.Label {
                        text: "Sound & App Mixer"
                        font.bold: true
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                        Layout.fillWidth: true
                    }
                }

                Kirigami.Separator { Layout.fillWidth: true }

                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(Kirigami.Units.gridUnit * 22, Math.max(Kirigami.Units.gridUnit * 8, mixerCol.implicitHeight))
                    contentWidth: availableWidth
                    clip: true

                    ColumnLayout {
                        id: mixerCol
                        width: parent.width
                        spacing: Kirigami.Units.smallSpacing

                        // Output Device Switcher
                        PlasmaComponents.Label {
                            text: "Output Device"
                            font.bold: true
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                            opacity: 0.75
                        }

                        Repeater {
                            model: sinkModel
                            delegate: Rectangle {
                                id: sinkCard
                                required property var model
                                readonly property var po: model.PulseObject
                                readonly property bool isDefault: po ? po.default : false
                                readonly property int volPct: po ? win.pctFromVol(po.volume) : 0

                                Layout.fillWidth: true
                                implicitHeight: sinkInner.implicitHeight + Kirigami.Units.smallSpacing * 2
                                radius: Kirigami.Units.cornerRadius
                                color: isDefault
                                    ? Kirigami.ColorUtils.tintWithAlpha(Kirigami.Theme.highlightColor, Kirigami.Theme.backgroundColor, 0.78)
                                    : Kirigami.Theme.alternateBackgroundColor

                                ColumnLayout {
                                    id: sinkInner
                                    anchors.fill: parent
                                    anchors.margins: Kirigami.Units.smallSpacing
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Kirigami.Units.smallSpacing

                                        MouseArea {
                                            Layout.fillWidth: true
                                            implicitHeight: sinkHeaderRow.implicitHeight
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (sinkCard.po) sinkCard.po.default = true;
                                            }
                                            RowLayout {
                                                id: sinkHeaderRow
                                                anchors.fill: parent
                                                spacing: Kirigami.Units.smallSpacing
                                                Kirigami.Icon {
                                                    source: sinkCard.isDefault ? "checkmark" : "audio-speakers"
                                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                                }
                                                PlasmaComponents.Label {
                                                    Layout.fillWidth: true
                                                    text: (sinkCard.po && (sinkCard.po.description || sinkCard.po.name)) || "Audio Output"
                                                    font.bold: sinkCard.isDefault
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }

                                        PlasmaComponents.Label {
                                            text: (sinkCard.po && sinkCard.po.muted) ? "Muted" : (sinkCard.volPct + "%")
                                            font: Kirigami.Theme.smallFont
                                            opacity: 0.8
                                        }

                                        PlasmaComponents.ToolButton {
                                            icon.name: (sinkCard.po && sinkCard.po.muted) ? "audio-volume-muted" : "audio-volume-high"
                                            onClicked: {
                                                if (sinkCard.po) sinkCard.po.muted = !sinkCard.po.muted;
                                            }
                                        }
                                    }

                                    PlasmaComponents.Slider {
                                        Layout.fillWidth: true
                                        from: 0
                                        to: 100
                                        stepSize: 2
                                        value: sinkCard.volPct
                                        onMoved: {
                                            if (sinkCard.po) {
                                                sinkCard.po.muted = false;
                                                sinkCard.po.volume = win.volFromPct(value);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Kirigami.Separator { Layout.fillWidth: true; Layout.topMargin: 4 }

                        // Per-App Volume Sliders
                        PlasmaComponents.Label {
                            text: "App Volumes"
                            font.bold: true
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                            opacity: 0.75
                        }

                        PlasmaComponents.Label {
                            visible: appRepeater.count === 0
                            text: "No apps currently playing audio"
                            opacity: 0.6
                            font: Kirigami.Theme.smallFont
                            Layout.leftMargin: Kirigami.Units.smallSpacing
                        }

                        Repeater {
                            id: appRepeater
                            model: sinkInputModel
                            delegate: Rectangle {
                                id: appCard
                                required property var model
                                readonly property var po: model.PulseObject
                                readonly property int volPct: po ? win.pctFromVol(po.volume) : 0

                                Layout.fillWidth: true
                                implicitHeight: appInner.implicitHeight + Kirigami.Units.smallSpacing * 2
                                radius: Kirigami.Units.cornerRadius
                                color: Kirigami.Theme.alternateBackgroundColor

                                ColumnLayout {
                                    id: appInner
                                    anchors.fill: parent
                                    anchors.margins: Kirigami.Units.smallSpacing
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Kirigami.Units.smallSpacing
                                        Kirigami.Icon {
                                            source: (appCard.po && appCard.po.iconName) || "audio-x-generic"
                                            Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                            Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                        }
                                        PlasmaComponents.Label {
                                            Layout.fillWidth: true
                                            text: (appCard.po && (appCard.po.name || appCard.po.description)) || "App"
                                            font.bold: true
                                            elide: Text.ElideRight
                                        }
                                        PlasmaComponents.Label {
                                            text: (appCard.po && appCard.po.muted) ? "Muted" : (appCard.volPct + "%")
                                            font: Kirigami.Theme.smallFont
                                            opacity: 0.8
                                        }
                                        PlasmaComponents.ToolButton {
                                            icon.name: (appCard.po && appCard.po.muted) ? "audio-volume-muted" : "audio-volume-high"
                                            onClicked: {
                                                if (appCard.po) appCard.po.muted = !appCard.po.muted;
                                            }
                                        }
                                    }

                                    PlasmaComponents.Slider {
                                        Layout.fillWidth: true
                                        from: 0
                                        to: 150
                                        stepSize: 2
                                        value: appCard.volPct
                                        onMoved: {
                                            if (appCard.po) {
                                                appCard.po.muted = false;
                                                appCard.po.volume = win.volFromPct(value);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Kirigami.Separator { Layout.fillWidth: true }

                RowLayout {
                    Layout.fillWidth: true
                    PlasmaComponents.ToolButton {
                        icon.name: "settings-configure"
                        text: "All Audio Settings"
                        onClicked: {
                            MobileShell.ShellUtil.executeCommand("plasma-open-settings kcm_pulseaudio");
                            Qt.quit();
                        }
                    }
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
