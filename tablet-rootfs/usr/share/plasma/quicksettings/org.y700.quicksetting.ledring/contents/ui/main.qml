// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import QtQuick.Window

import org.kde.kirigami as Kirigami
import org.kde.layershell 1.0 as LayerShell
import org.kde.plasma.components 3.0 as PlasmaComponents
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.private.mobileshell as MobileShell
import org.kde.plasma.private.mobileshell.quicksettingsplugin as QS
import org.kde.plasma.private.mobileshell.state as MobileShellState

QS.QuickSetting {
    id: root

    readonly property var presetIds: ["off", "constant", "pulsing", "wave", "gaming", "audio", "charge"]
    readonly property var presetLabels: ["Off", "Constant", "Pulsing", "Wave", "Gaming RGB", "Audio", "Charge"]

    property string preset: "charge"
    property string effectivePreset: "charge"
    property string reason: "manual"
    property int brightness: 140
    property bool autoRules: true

    function labelFor(id) {
        const idx = presetIds.indexOf(id);
        return idx >= 0 ? presetLabels[idx] : id;
    }

    function statusSummary() {
        const base = labelFor(root.effectivePreset);
        if (root.reason && root.reason !== "manual") {
            return base + " (" + root.reason + ")";
        }
        return base;
    }

    text: "RGB Ring"
    icon: root.effectivePreset === "off" ? "flashlight-off" : "preferences-desktop-color"
    status: root.statusSummary()
    enabled: root.effectivePreset !== "off"
    settingsCommand: "sh -c 'printf ledring > \"${XDG_RUNTIME_DIR:-/tmp}/y700-tools-tab\" && exec plasma-open-settings kcm_y700tools'"

    function refreshState() {
        exec.connectSource("/usr/local/bin/y700-ledring status --json");
    }

    function setPreset(id) {
        root.preset = id;
        if (id === "off" || !root.autoRules) {
            root.effectivePreset = id;
            root.reason = "manual";
        }
        exec.connectSource("/usr/local/bin/y700-ledring set-preset " + id);
    }

    function setBrightness(val) {
        const clamped = Math.max(10, Math.min(255, Math.round(val)));
        root.brightness = clamped;
        exec.connectSource("/usr/local/bin/y700-ledring set-brightness " + clamped);
    }

    function setAutoRules(on) {
        root.autoRules = on;
        exec.connectSource("/usr/local/bin/y700-ledring set-rule auto " + (on ? "on" : "off"));
    }

    function toggle() {
        MobileShellState.ShellDBusClient.closeActionDrawer();
        root.refreshState();
        osd.open();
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
            const exitCode = data["exit code"];
            disconnectSource(source);
            if (exitCode === 0 && out.startsWith("{")) {
                try {
                    const obj = JSON.parse(out);
                    if (obj.preset !== undefined) {
                        root.preset = String(obj.preset);
                    }
                    if (obj.effective_preset !== undefined) {
                        root.effectivePreset = String(obj.effective_preset);
                    }
                    if (obj.reason !== undefined) {
                        root.reason = String(obj.reason);
                    }
                    if (obj.brightness !== undefined) {
                        root.brightness = Number(obj.brightness);
                    }
                    if (obj.auto_rules !== undefined) {
                        root.autoRules = Boolean(obj.auto_rules);
                    }
                } catch (e) {
                    // ignore malformed JSON
                }
            }
        }
    }

    property var osd: Window {
        id: overlayWindow

        width: Screen.width
        height: Screen.height
        visible: false

        LayerShell.Window.scope: "overlay"
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityOnDemand

        readonly property color backgroundColor: Qt.darker(
            Qt.rgba(Kirigami.Theme.backgroundColor.r, Kirigami.Theme.backgroundColor.g, Kirigami.Theme.backgroundColor.b, 0.92),
            1.05
        )

        Kirigami.Theme.colorSet: Kirigami.Theme.Complementary
        Kirigami.Theme.inherit: false

        color: backgroundColor

        function open() {
            visible = true;
            container.state = "open";
            brightnessSlider.value = root.brightness;
            MobileShell.ShellUtil.setInputTransparent(overlayWindow, false);
            focusScope.forceActiveFocus();
        }

        function close() {
            container.state = "closed";
            if (visible) {
                MobileShell.ShellUtil.setInputTransparent(overlayWindow, true);
            }
        }

        Component.onCompleted: {
            container.state = "closed";
            visible = false;
        }

        FocusScope {
            id: focusScope
            anchors.fill: parent
            Keys.onEscapePressed: overlayWindow.close()

            Item {
                id: container
                anchors.fill: parent

                property real offset: -Kirigami.Units.gridUnit * 2
                property real cardScale: 0.95

                state: "closed"
                states: [
                    State {
                        name: "open"
                        PropertyChanges { target: container; offset: 0; cardScale: 1.0; opacity: 1.0 }
                        PropertyChanges { target: overlayWindow; color: overlayWindow.backgroundColor }
                    },
                    State {
                        name: "closed"
                        PropertyChanges { target: container; offset: -Kirigami.Units.gridUnit * 2; cardScale: 0.95; opacity: 0.0 }
                        PropertyChanges { target: overlayWindow; color: "transparent" }
                    }
                ]

                transitions: Transition {
                    SequentialAnimation {
                        ParallelAnimation {
                            PropertyAnimation { properties: "offset,cardScale,opacity,color"; easing.type: Easing.OutQuint; duration: Kirigami.Units.veryLongDuration }
                        }
                        ScriptAction {
                            script: {
                                if (container.state === "closed") {
                                    overlayWindow.visible = false;
                                }
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: overlayWindow.close()
                }

                ColumnLayout {
                    id: cards
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: Kirigami.Units.gridUnit * 2
                    width: Math.min(Kirigami.Units.gridUnit * 24, parent.width - Kirigami.Units.gridUnit * 2)
                    spacing: Kirigami.Units.largeSpacing

                    transform: [
                        Translate { y: container.offset },
                        Scale {
                            origin.x: Math.round(cards.width / 2)
                            origin.y: Math.round(cards.height / 2)
                            xScale: container.cardScale
                            yScale: container.cardScale
                        }
                    ]

                    MobileShell.PopupCard {
                        Layout.fillWidth: true
                        implicitWidth: cards.width

                        contentItem: Item {
                            implicitWidth: mainCol.implicitWidth
                            implicitHeight: mainCol.implicitHeight

                            MouseArea {
                                anchors.fill: parent
                            }

                            ColumnLayout {
                                id: mainCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: Kirigami.Units.largeSpacing

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Kirigami.Units.largeSpacing

                                    Kirigami.Icon {
                                        source: root.icon
                                        Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                                        Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                                    }

                                    Kirigami.Heading {
                                        level: 3
                                        text: "RGB Ring Light"
                                        Layout.fillWidth: true
                                    }

                                    PlasmaComponents.Label {
                                        text: root.statusSummary()
                                        font.bold: true
                                        color: Kirigami.Theme.highlightColor
                                    }
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    columnSpacing: Kirigami.Units.smallSpacing
                                    rowSpacing: Kirigami.Units.smallSpacing

                                    Repeater {
                                        model: root.presetIds
                                        delegate: PlasmaComponents.Button {
                                            required property int index
                                            required property string modelData
                                            Layout.fillWidth: true
                                            text: root.presetLabels[index]
                                            checkable: true
                                            checked: root.preset === modelData
                                            onClicked: root.setPreset(modelData)
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Kirigami.Units.smallSpacing

                                    PlasmaComponents.Label {
                                        text: "Brightness"
                                    }

                                    PlasmaComponents.Slider {
                                        id: brightnessSlider
                                        Layout.fillWidth: true
                                        from: 10
                                        to: 255
                                        stepSize: 5
                                        onMoved: root.setBrightness(value)

                                        Connections {
                                            target: root
                                            function onBrightnessChanged() {
                                                if (!brightnessSlider.pressed) {
                                                    brightnessSlider.value = root.brightness;
                                                }
                                            }
                                        }
                                    }

                                    PlasmaComponents.Label {
                                        text: Math.round((root.brightness / 255.0) * 100) + "%"
                                        Layout.minimumWidth: Kirigami.Units.gridUnit * 2.5
                                        horizontalAlignment: Text.AlignRight
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Kirigami.Units.smallSpacing

                                    PlasmaComponents.Label {
                                        Layout.fillWidth: true
                                        text: "Auto-Rules (mpv / Audio / Gaming)"
                                    }

                                    PlasmaComponents.Switch {
                                        checked: root.autoRules
                                        onToggled: root.setAutoRules(checked)
                                    }
                                }
                            }
                        }
                    }

                    MobileShell.PopupCard {
                        Layout.alignment: Qt.AlignHCenter

                        contentItem: PlasmaComponents.ToolButton {
                            contentItem: RowLayout {
                                spacing: Kirigami.Units.largeSpacing
                                Kirigami.Icon {
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                                    source: "settings-configure"
                                }
                                PlasmaComponents.Label {
                                    text: "Open RGB Ring settings"
                                }
                            }

                            onClicked: {
                                MobileShell.ShellUtil.executeCommand(root.settingsCommand);
                                overlayWindow.close();
                            }
                        }
                    }
                }
            }
        }
    }
}
