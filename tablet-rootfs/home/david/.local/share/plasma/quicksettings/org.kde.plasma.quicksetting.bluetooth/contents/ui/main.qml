// SPDX-License-Identifier: LGPL-2.0-or-later
import QtQuick 2.15

import org.kde.bluezqt 1.0 as BluezQt
import org.kde.plasma.private.mobileshell as MobileShell
import org.kde.plasma.private.mobileshell.quicksettingsplugin as QS

QS.QuickSetting {
    id: root
    property QtObject btManager: BluezQt.Manager
    property var connectedDevices: []

    text: i18n("Bluetooth")
    icon: MobileShell.BluetoothInfo.icon
    settingsCommand: "y700-picker:bluetooth"
    enabled: btManager && btManager.bluetoothOperational

    function toggle() {
        if (!btManager) {
            return;
        }
        const enable = !btManager.bluetoothOperational;
        btManager.bluetoothBlocked = !enable;
        for (let i = 0; i < btManager.adapters.length; ++i) {
            btManager.adapters[i].powered = enable;
        }
    }

    Connections {
        target: btManager
        function onDeviceAdded() { updateConnectedDevices(); }
        function onDeviceRemoved() { updateConnectedDevices(); }
        function onDeviceChanged() { updateConnectedDevices(); }
        function onBluetoothBlockedChanged() { updateConnectedDevices(); }
        function onBluetoothOperationalChanged() { updateConnectedDevices(); }
    }

    function updateConnectedDevices() {
        if (!btManager) {
            return;
        }
        let list = [];
        for (let i = 0; i < btManager.devices.length; ++i) {
            if (btManager.devices[i].connected) {
                list.push(btManager.devices[i]);
            }
        }
        connectedDevices = list;
        if (list.length === 0) {
            root.status = "";
        } else if (list.length === 1) {
            const d = list[0];
            root.status = (d.battery && d.battery.percentage > 0)
                ? `${d.name} (${d.battery.percentage}%)`
                : d.name;
        } else {
            root.status = list.map(d => d.name).join(", ");
        }
    }

    Component.onCompleted: updateConnectedDevices()
}
