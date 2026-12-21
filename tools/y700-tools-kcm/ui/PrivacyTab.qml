// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard

ColumnLayout {
    id: privacyRoot
    required property var kcm
    spacing: 0

    readonly property var activeList: kcm.privacyActive || []
    readonly property var historyList: kcm.privacyHistory || []

    function sensorTitle(s) {
        if (s === "camera") return i18n("Camera")
        if (s === "location") return i18n("Location")
        return i18n("Microphone")
    }

    function sensorIcon(s) {
        if (s === "camera") return "camera-web"
        if (s === "location") return "mark-location"
        return "audio-input-microphone"
    }

    Timer {
        interval: 5000
        repeat: true
        running: privacyRoot.visible
        onTriggered: kcm.refreshPrivacy()
    }

    Kirigami.InlineMessage {
        Layout.fillWidth: true
        Layout.margins: Kirigami.Units.largeSpacing
        type: Kirigami.MessageType.Error
        text: kcm.privacyError
        visible: kcm.privacyError && kcm.privacyError.length > 0
    }

    FormCard.FormHeader { title: i18n("Privacy Kill Switches") }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: i18n("Microphone Access")
            description: kcm.privacyMicAllowed
                ? i18n("Allowed — apps can record audio (triggers on-screen alert)")
                : i18n("Blocked — all PipeWire/Pulse audio inputs muted")
            checked: kcm.privacyMicAllowed
            enabled: !kcm.privacyBusy
            onToggled: kcm.setPrivacySensor("mic", checked)
        }

        FormCard.FormDelegateSeparator {}

        FormCard.FormSwitchDelegate {
            text: i18n("Camera Access")
            description: kcm.privacyCamAllowed
                ? i18n("Allowed — front & rear cameras available")
                : i18n("Blocked — qcom-camss locked & camera monitor stopped (mpv & Bluetooth unaffected)")
            checked: kcm.privacyCamAllowed
            enabled: !kcm.privacyBusy
            onToggled: kcm.setPrivacySensor("camera", checked)
        }

        FormCard.FormDelegateSeparator {}

        FormCard.FormSwitchDelegate {
            text: i18n("Location Access (GeoClue)")
            description: kcm.privacyLocAllowed
                ? i18n("Allowed — GeoClue2 available on demand")
                : i18n("Blocked — geoclue.service masked and stopped")
            checked: kcm.privacyLocAllowed
            enabled: !kcm.privacyBusy
            onToggled: kcm.setPrivacySensor("location", checked)
        }
    }

    FormCard.FormHeader { title: i18n("Active Right Now") }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            visible: privacyRoot.activeList.length === 0
            text: i18n("All Quiet")
            description: i18n("No apps are currently accessing Microphone, Camera, or Location")
        }

        Repeater {
            model: privacyRoot.activeList
            delegate: ColumnLayout {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: 0
                FormCard.FormDelegateSeparator { visible: index > 0 }
                FormCard.FormTextDelegate {
                    text: `${modelData.app || "Unknown"} · ${privacyRoot.sensorTitle(modelData.sensor)}`
                    description: i18n("Active since %1 (PID %2)", modelData.since_iso || "—", modelData.pid || 0)
                }
            }
        }
    }

    FormCard.FormHeader { title: i18n("Access History (Last 7 Days)") }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            visible: privacyRoot.historyList.length === 0
            text: i18n("No Recent Accesses")
            description: i18n("Microphone, Camera, and Location accesses will appear here")
        }

        Repeater {
            model: privacyRoot.historyList
            delegate: ColumnLayout {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: 0
                FormCard.FormDelegateSeparator { visible: index > 0 }
                FormCard.FormTextDelegate {
                    text: `${modelData.app || "Unknown"} · ${privacyRoot.sensorTitle(modelData.sensor)}`
                    description: {
                        const dur = modelData.duration_sec !== undefined ? ` · ${modelData.duration_sec}s` : ""
                        return `${modelData.iso || ""} · ${modelData.event || ""}${dur}`
                    }
                }
            }
        }

        FormCard.FormDelegateSeparator {}

        FormCard.FormButtonDelegate {
            text: i18n("Refresh Privacy Dashboard")
            icon.name: "view-refresh"
            trailingLogo.visible: false
            onClicked: kcm.refreshPrivacy()
        }

        FormCard.FormDelegateSeparator {}

        FormCard.FormButtonDelegate {
            text: i18n("Clear Access History")
            icon.name: "edit-clear-history"
            trailingLogo.visible: false
            enabled: privacyRoot.historyList.length > 0
            onClicked: kcm.clearPrivacyHistory()
        }
    }
}
