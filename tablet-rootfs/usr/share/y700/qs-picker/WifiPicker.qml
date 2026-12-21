// SPDX-License-Identifier: GPL-2.0-or-later
// Android-style inline Wi-Fi network picker overlay using native PlasmaNM.

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window

import org.kde.kirigami as Kirigami
import org.kde.layershell 1.0 as LayerShell
import org.kde.plasma.components 3.0 as PlasmaComponents
import org.kde.plasma.networkmanagement as PlasmaNM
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

    property bool scanning: false
    property string statusMsg: ""
    property string promptSsid: ""
    property string promptDevicePath: ""
    property string promptSpecificPath: ""

    PlasmaNM.Handler {
        id: handler
    }

    PlasmaNM.EnabledConnections {
        id: enabledConnections
    }

    PlasmaNM.NetworkModel {
        id: networkModel
    }

    PlasmaNM.AppletProxyModel {
        id: appletProxyModel
        sourceModel: networkModel
    }

    Timer {
        id: scanTimer
        interval: 4000
        repeat: false
        onTriggered: {
            win.scanning = false;
            if (win.statusMsg === "Scanning for networks…") {
                win.statusMsg = "";
            }
        }
    }

    function requestRescan() {
        if (!enabledConnections.wirelessEnabled) return;
        scanning = true;
        statusMsg = "Scanning for networks…";
        handler.requestScan();
        scanTimer.restart();
    }

    function handleNetworkClick(item) {
        if (item.ConnectionState === PlasmaNM.Enums.Activated || item.ConnectionState === PlasmaNM.Enums.Activating) {
            statusMsg = "Disconnecting " + item.Name + "…";
            handler.deactivateConnection(item.ConnectionPath, item.DevicePath);
            return;
        }
        if (item.ConnectionPath && item.ConnectionPath.length > 0) {
            statusMsg = "Connecting to " + item.Name + "…";
            handler.activateConnection(item.ConnectionPath, item.DevicePath, item.SpecificPath);
            return;
        }
        if (item.SecurityType === PlasmaNM.Enums.NoneSecurity) {
            statusMsg = "Connecting to " + item.Name + "…";
            handler.addAndActivateConnection(item.DevicePath, item.SpecificPath);
        } else {
            promptSsid = item.Name;
            promptDevicePath = item.DevicePath;
            promptSpecificPath = item.SpecificPath;
            passField.text = "";
            passField.forceActiveFocus();
        }
    }

    function submitPassword() {
        if (!promptSsid) return;
        const ssid = promptSsid;
        const devPath = promptDevicePath;
        const specPath = promptSpecificPath;
        const pw = passField.text;
        promptSsid = "";
        statusMsg = "Connecting to " + ssid + "…";
        handler.addAndActivateConnection(devPath, specPath, pw);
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
            id: card
            anchors.centerIn: parent
            width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 24)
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

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    Kirigami.Icon {
                        source: enabledConnections.wirelessEnabled ? "network-wireless" : "network-wireless-disconnected"
                        Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                    }
                    PlasmaComponents.Label {
                        text: "Wi-Fi"
                        font.bold: true
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                        Layout.fillWidth: true
                    }
                    PlasmaComponents.ToolButton {
                        icon.name: "view-refresh"
                        enabled: enabledConnections.wirelessEnabled && !win.scanning
                        onClicked: win.requestRescan()
                    }
                    PlasmaComponents.Switch {
                        checked: enabledConnections.wirelessEnabled
                        onToggled: handler.enableWireless(checked)
                    }
                }

                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    visible: win.statusMsg.length > 0
                    text: win.statusMsg
                    opacity: 0.75
                    font: Kirigami.Theme.smallFont
                    wrapMode: Text.Wrap
                }

                // Inline password prompt for new secured network
                Rectangle {
                    Layout.fillWidth: true
                    visible: win.promptSsid.length > 0
                    implicitHeight: pwCol.implicitHeight + Kirigami.Units.largeSpacing
                    radius: Kirigami.Units.cornerRadius
                    color: Kirigami.Theme.alternateBackgroundColor

                    ColumnLayout {
                        id: pwCol
                        anchors.fill: parent
                        anchors.margins: Kirigami.Units.smallSpacing
                        spacing: Kirigami.Units.smallSpacing

                        PlasmaComponents.Label {
                            text: "Password for " + win.promptSsid
                            font.bold: true
                            Layout.fillWidth: true
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            PlasmaComponents.TextField {
                                id: passField
                                Layout.fillWidth: true
                                echoMode: TextInput.Password
                                placeholderText: "Wi-Fi password"
                                onAccepted: win.submitPassword()
                            }
                            PlasmaComponents.Button {
                                text: "Connect"
                                onClicked: win.submitPassword()
                            }
                            PlasmaComponents.ToolButton {
                                icon.name: "dialog-cancel"
                                onClicked: win.promptSsid = ""
                            }
                        }
                    }
                }

                Kirigami.Separator { Layout.fillWidth: true }

                // Network list
                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(Kirigami.Units.gridUnit * 18, Math.max(Kirigami.Units.gridUnit * 5, netList.contentHeight))
                    clip: true

                    ListView {
                        id: netList
                        width: parent.width
                        model: enabledConnections.wirelessEnabled ? appletProxyModel : null
                        spacing: 2

                        delegate: PlasmaComponents.ItemDelegate {
                            id: netItem
                            readonly property bool isWifi: model.Type === PlasmaNM.Enums.Wireless
                            readonly property bool isConnected: model.ConnectionState === PlasmaNM.Enums.Activated
                            readonly property bool isConnecting: model.ConnectionState === PlasmaNM.Enums.Activating
                            readonly property bool isSaved: model.ConnectionPath && model.ConnectionPath.length > 0

                            visible: isWifi
                            width: ListView.view.width
                            height: isWifi ? implicitHeight : 0
                            highlighted: isConnected

                            contentItem: RowLayout {
                                spacing: Kirigami.Units.mediumSpacing
                                Kirigami.Icon {
                                    source: model.ConnectionIcon || "network-wireless"
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    PlasmaComponents.Label {
                                        Layout.fillWidth: true
                                        text: model.Name || ""
                                        font.bold: netItem.isConnected
                                        elide: Text.ElideRight
                                    }
                                    PlasmaComponents.Label {
                                        Layout.fillWidth: true
                                        font: Kirigami.Theme.smallFont
                                        opacity: 0.7
                                        text: {
                                            const parts = [];
                                            if (netItem.isConnected) parts.push("Connected");
                                            else if (netItem.isConnecting) parts.push("Connecting…");
                                            else if (netItem.isSaved) parts.push("Saved");
                                            if (model.SecurityType === PlasmaNM.Enums.NoneSecurity) parts.push("Open");
                                            else parts.push("Secured");
                                            if (model.Signal > 0) parts.push(model.Signal + "%");
                                            return parts.join(" · ");
                                        }
                                    }
                                }
                                Kirigami.Icon {
                                    visible: netItem.isConnected
                                    source: "checkmark"
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                }
                            }

                            onClicked: win.handleNetworkClick(model)
                        }

                        PlasmaComponents.Label {
                            anchors.centerIn: parent
                            visible: !enabledConnections.wirelessEnabled || netList.count === 0
                            opacity: 0.65
                            text: enabledConnections.wirelessEnabled ? (win.scanning ? "Scanning…" : "No Wi-Fi networks found") : "Wi-Fi is off"
                        }
                    }
                }

                Kirigami.Separator { Layout.fillWidth: true }

                // Footer
                RowLayout {
                    Layout.fillWidth: true
                    PlasmaComponents.ToolButton {
                        icon.name: "settings-configure"
                        text: "All Wi-Fi Settings"
                        onClicked: {
                            MobileShell.ShellUtil.executeCommand("plasma-open-settings kcm_mobile_wifi");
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
