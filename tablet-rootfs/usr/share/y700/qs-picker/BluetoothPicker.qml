// SPDX-License-Identifier: GPL-2.0-or-later
// Android-style inline Bluetooth device picker overlay for Plasma Mobile.

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window

import org.kde.bluezqt 1.0 as BluezQt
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

    property QtObject btManager: BluezQt.Manager
    property bool btOn: btManager && btManager.bluetoothOperational
    property bool discovering: false
    property string statusMsg: ""
    property var deviceList: []

    function rebuildDevices() {
        if (!btManager) {
            deviceList = [];
            return;
        }
        let arr = [];
        for (let i = 0; i < btManager.devices.length; i++) {
            const d = btManager.devices[i];
            if (!d || (!d.paired && !d.connected && (!d.name || d.name === d.address))) {
                continue;
            }
            arr.push(d);
        }
        arr.sort((a, b) => {
            if (a.connected !== b.connected) return a.connected ? -1 : 1;
            if (a.paired !== b.paired) return a.paired ? -1 : 1;
            return String(a.name || "").localeCompare(String(b.name || ""));
        });
        deviceList = arr;
    }

    function toggleBluetooth(enable) {
        if (!btManager) return;
        btManager.bluetoothBlocked = !enable;
        for (let i = 0; i < btManager.adapters.length; i++) {
            btManager.adapters[i].powered = enable;
        }
    }

    function toggleScan() {
        if (!btManager || !btManager.usableAdapter) return;
        if (discovering) {
            btManager.usableAdapter.stopDiscovery();
            discovering = false;
            statusMsg = "";
        } else {
            btManager.usableAdapter.startDiscovery();
            discovering = true;
            statusMsg = "Scanning for nearby Bluetooth devices…";
            scanStopTimer.restart();
        }
    }

    function toggleDevice(dev) {
        if (!dev) return;
        if (dev.connected) {
            statusMsg = "Disconnecting " + dev.name + "…";
            dev.disconnectFromDevice();
        } else {
            statusMsg = "Connecting to " + dev.name + "…";
            if (!dev.paired) {
                dev.pair();
            } else {
                dev.connectToDevice();
            }
        }
    }

    Timer {
        id: scanStopTimer
        interval: 15000
        repeat: false
        onTriggered: {
            if (btManager && btManager.usableAdapter && discovering) {
                btManager.usableAdapter.stopDiscovery();
            }
            discovering = false;
            statusMsg = "";
        }
    }

    Component.onCompleted: rebuildDevices()
    Component.onDestruction: {
        if (btManager && btManager.usableAdapter && discovering) {
            btManager.usableAdapter.stopDiscovery();
        }
    }

    Connections {
        target: btManager
        function onDeviceAdded() { rebuildDevices(); }
        function onDeviceRemoved() { rebuildDevices(); }
        function onDeviceChanged() { rebuildDevices(); statusMsg = ""; }
        function onBluetoothOperationalChanged() { rebuildDevices(); }
        function onBluetoothBlockedChanged() { rebuildDevices(); }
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
                        source: win.btOn ? "network-bluetooth-activated" : "network-bluetooth"
                        Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                    }
                    PlasmaComponents.Label {
                        text: "Bluetooth"
                        font.bold: true
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                        Layout.fillWidth: true
                    }
                    PlasmaComponents.ToolButton {
                        icon.name: win.discovering ? "process-stop" : "view-refresh"
                        enabled: win.btOn
                        onClicked: win.toggleScan()
                    }
                    PlasmaComponents.Switch {
                        checked: win.btOn
                        onToggled: win.toggleBluetooth(checked)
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

                Kirigami.Separator { Layout.fillWidth: true }

                // Device list
                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(Kirigami.Units.gridUnit * 18, Math.max(Kirigami.Units.gridUnit * 4, devList.contentHeight))
                    clip: true

                    ListView {
                        id: devList
                        width: parent.width
                        model: win.btOn ? win.deviceList : []
                        spacing: 2

                        delegate: PlasmaComponents.ItemDelegate {
                            required property var modelData
                            width: ListView.view.width
                            highlighted: modelData.connected

                            contentItem: RowLayout {
                                spacing: Kirigami.Units.mediumSpacing
                                Kirigami.Icon {
                                    source: modelData.icon || "preferences-system-bluetooth"
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    PlasmaComponents.Label {
                                        Layout.fillWidth: true
                                        text: modelData.name || modelData.address
                                        font.bold: modelData.connected
                                        elide: Text.ElideRight
                                    }
                                    PlasmaComponents.Label {
                                        Layout.fillWidth: true
                                        font: Kirigami.Theme.smallFont
                                        opacity: 0.7
                                        text: {
                                            const parts = [];
                                            if (modelData.connected) parts.push("Connected");
                                            else if (modelData.paired) parts.push("Paired · Tap to connect");
                                            else parts.push("Available · Tap to pair");
                                            if (modelData.battery && modelData.battery.percentage > 0) {
                                                parts.push(modelData.battery.percentage + "%");
                                            }
                                            return parts.join(" · ");
                                        }
                                    }
                                }
                                Kirigami.Icon {
                                    visible: modelData.connected
                                    source: "checkmark"
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                }
                            }

                            onClicked: win.toggleDevice(modelData)
                        }

                        PlasmaComponents.Label {
                            anchors.centerIn: parent
                            visible: devList.count === 0
                            opacity: 0.65
                            text: win.btOn ? "No Bluetooth devices found" : "Bluetooth is off"
                        }
                    }
                }

                Kirigami.Separator { Layout.fillWidth: true }

                // Footer
                RowLayout {
                    Layout.fillWidth: true
                    PlasmaComponents.ToolButton {
                        icon.name: "settings-configure"
                        text: "All Bluetooth Settings"
                        onClicked: {
                            MobileShell.ShellUtil.executeCommand("plasma-open-settings kcm_bluetooth");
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
