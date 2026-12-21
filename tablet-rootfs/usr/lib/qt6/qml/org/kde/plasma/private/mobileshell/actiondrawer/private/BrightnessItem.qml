/*
 *   SPDX-FileCopyrightText: 2012-2013 Daniel Nicoletti <dantti12@gmail.com>
 *   SPDX-FileCopyrightText: 2013, 2015 Kai Uwe Broulik <kde@privat.broulik.de>
 *   SPDX-FileCopyrightText: 2021 Devin Lin <devin@kde.org>
 *
 *   SPDX-License-Identifier: LGPL-2.0-or-later
 */

import QtQuick 2.15
import QtQuick.Layouts 1.1
import org.kde.kirigami as Kirigami

import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components 3.0 as PC3
import org.kde.plasma.private.mobileshell.screenbrightnessplugin as ScreenBrightness
import org.kde.plasma.private.mobileshell as MobileShell

Item {
    id: root
    implicitHeight: brightnessRow.implicitHeight
    visible: screenBrightness.brightnessAvailable

    property double brightnessPressedValue: 1
    // Unified Extra Dim zone: left 22% of slider maps 0..-dimSpan -> KWin dimming 95%..15%
    readonly property int dimSpan: Math.max(100, Math.round(screenBrightness.maxBrightness * 0.22))
    property int extraDimPct: 100
    property int pendingDimPct: -1

    Behavior on brightnessPressedValue {
        NumberAnimation {
            duration: Kirigami.Units.longDuration * 2
            easing.type: Easing.InOutQuad
        }
    }

    ScreenBrightness.ScreenBrightnessUtil {
        id: screenBrightness
    }

    Timer {
        id: dimApplyTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (root.pendingDimPct >= 15 && root.pendingDimPct <= 100) {
                const target = root.pendingDimPct;
                root.pendingDimPct = -1;
                if (target !== root.extraDimPct) {
                    root.extraDimPct = target;
                    if (target >= 100) {
                        MobileShell.ShellUtil.executeCommand("/usr/local/bin/y700-extra-dim set off");
                    } else {
                        MobileShell.ShellUtil.executeCommand("/usr/local/bin/y700-extra-dim set " + target);
                    }
                }
            }
        }
    }

    function scheduleExtraDim(pct) {
        root.pendingDimPct = Math.max(15, Math.min(100, Math.round(pct)));
        if (!dimApplyTimer.running) {
            dimApplyTimer.start();
        }
    }

    MobileShell.PanelBackground {
        anchors.fill: parent
        anchors.leftMargin: -Kirigami.Units.smallSpacing
        anchors.rightMargin: -Kirigami.Units.smallSpacing
        anchors.topMargin: -Kirigami.Units.smallSpacing * 2
        anchors.bottomMargin: -Kirigami.Units.smallSpacing * 2

        panelType: MobileShell.PanelBackground.PanelType.Base
        flatten:  root.brightnessPressedValue

        Kirigami.Theme.inherit: false
        Kirigami.Theme.colorSet: Kirigami.Theme.Window
    }

    RowLayout {
        id: brightnessRow
        spacing: Kirigami.Units.smallSpacing * 2

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top

        Kirigami.Icon {
            Layout.alignment: Qt.AlignVCenter
            Layout.leftMargin: Kirigami.Units.smallSpacing
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: width
            source: root.extraDimPct < 100 ? "brightness-low" : "low-brightness"
            color: root.extraDimPct < 100 ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
        }

        PC3.Slider {
            id: brightnessSlider
            Layout.fillWidth: true
            from: -root.dimSpan
            to: screenBrightness.maxBrightness
            value: screenBrightness.brightness

            onMoved: {
                if (value >= 1) {
                    screenBrightness.brightness = Math.round(value);
                    if (root.extraDimPct < 100) {
                        root.scheduleExtraDim(100);
                    }
                } else {
                    if (screenBrightness.brightness !== 1) {
                        screenBrightness.brightness = 1;
                    }
                    // value in [0 .. -dimSpan] -> dimming in [95 .. 15]
                    const ratio = Math.min(1.0, Math.max(0.0, -value / root.dimSpan));
                    const dim = Math.round(95 - ratio * 80);
                    root.scheduleExtraDim(dim);
                }
            }

            onPressedChanged: {
                if (pressed) {
                    brightnessPressedTimer.restart();
                } else {
                    brightnessPressedTimer.stop();
                    brightnessPressedValue = 1;
                    if (dimApplyTimer.running) {
                        dimApplyTimer.stop();
                        dimApplyTimer.triggered();
                    }
                }
            }

            Timer {
                id: brightnessPressedTimer
                interval: 100
                repeat: false
                onTriggered: {
                    if (brightnessSlider.pressed) {
                        brightnessPressedValue = 0;
                    }
                }
            }

            // Sync from external brightness changes only when not in Extra Dim zone
            Connections {
                target: screenBrightness
                function onBrightnessChanged() {
                    if (!brightnessSlider.pressed && root.extraDimPct >= 100) {
                        brightnessSlider.value = screenBrightness.brightness;
                    }
                }
            }

            Timer {
                interval: 0
                running: true
                repeat: false
                onTriggered: brightnessSlider.value = screenBrightness.brightness
            }
        }

        Kirigami.Icon {
            Layout.alignment: Qt.AlignVCenter
            Layout.rightMargin: Kirigami.Units.smallSpacing
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: width
            source: "high-brightness"
        }
    }
}
