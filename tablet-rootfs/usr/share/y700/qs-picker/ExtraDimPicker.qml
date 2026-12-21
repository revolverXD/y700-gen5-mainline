// SPDX-License-Identifier: GPL-2.0-or-later
// Android-style inline Extra Dim intensity picker overlay.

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

    readonly property var initArgs: {
        const args = Qt.application.arguments || [];
        const sep = args.indexOf("--");
        if (sep >= 0 && sep + 2 < args.length) {
            return {
                enabled: args[sep + 1] === "1",
                level: Math.max(15, Math.min(90, parseInt(args[sep + 2], 10) || 50))
            };
        }
        return { enabled: false, level: 50 };
    }

    property bool dimOn: initArgs.enabled
    property int dimLevel: initArgs.level

    function applyDim(on, level) {
        dimOn = on;
        dimLevel = Math.max(15, Math.min(90, Math.round(level)));
        if (on) {
            MobileShell.ShellUtil.executeCommand("/usr/local/bin/y700-extra-dim set " + dimLevel);
        } else {
            MobileShell.ShellUtil.executeCommand("/usr/local/bin/y700-extra-dim set off");
        }
    }

    // Dimmed backdrop — tap outside to dismiss
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.50)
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
                spacing: Kirigami.Units.mediumSpacing

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    Kirigami.Icon {
                        source: "brightness-low"
                        Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                    }
                    PlasmaComponents.Label {
                        text: "Extra Dim"
                        font.bold: true
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                        Layout.fillWidth: true
                    }
                    PlasmaComponents.Switch {
                        checked: win.dimOn
                        onToggled: win.applyDim(checked, win.dimLevel)
                    }
                }

                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: win.dimOn
                        ? "Dimming display to " + win.dimLevel + "% (below hardware backlight)"
                        : "Off — normal hardware backlight"
                    font: Kirigami.Theme.smallFont
                    opacity: 0.75
                }

                PlasmaComponents.Slider {
                    id: dimSlider
                    Layout.fillWidth: true
                    from: 15
                    to: 90
                    stepSize: 5
                    value: win.dimLevel
                    onMoved: win.applyDim(true, value)
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    PlasmaComponents.Button {
                        Layout.fillWidth: true
                        text: "Pitch Black (25%)"
                        highlighted: win.dimOn && win.dimLevel === 25
                        onClicked: { dimSlider.value = 25; win.applyDim(true, 25); }
                    }
                    PlasmaComponents.Button {
                        Layout.fillWidth: true
                        text: "Reading (50%)"
                        highlighted: win.dimOn && win.dimLevel === 50
                        onClicked: { dimSlider.value = 50; win.applyDim(true, 50); }
                    }
                    PlasmaComponents.Button {
                        Layout.fillWidth: true
                        text: "Subtle (75%)"
                        highlighted: win.dimOn && win.dimLevel === 75
                        onClicked: { dimSlider.value = 75; win.applyDim(true, 75); }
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
