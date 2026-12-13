// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard

ColumnLayout {
    id: root
    required property var kcm
    property int subTab: 0
    spacing: 0

    onVisibleChanged: {
        if (!visible) {
            kcm.clearHardwareStatus()
        }
    }

    QQC2.TabBar {
        Layout.fillWidth: true
        currentIndex: root.subTab
        onCurrentIndexChanged: {
            root.subTab = currentIndex
            if (currentIndex !== 1) {
                kcm.clearHardwareStatus()
            }
            if (currentIndex === 2) {
                kcm.refreshLedRing()
            } else {
                kcm.refreshHardware()
            }
        }
        QQC2.TabButton { text: i18n("Torch & Haptics") }
        QQC2.TabButton { text: i18n("USB-C & System") }
        QQC2.TabButton { text: i18n("RGB Ring") }
    }

    StackLayout {
        Layout.fillWidth: true
        currentIndex: root.subTab
        readonly property Item activeItem: currentIndex >= 0 && currentIndex < children.length ? children[currentIndex] : null
        implicitHeight: activeItem ? activeItem.implicitHeight : 0

        // Sub-tab 0: Rear Flashlight LED & Haptics
        ColumnLayout {
            spacing: 0

            FormCard.FormHeader { title: i18n("Rear Flashlight Torch") }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: i18n("Flashlight LED")
                    description: kcm.flashBrightness > 0
                        ? i18n("On (%1% · %2 / %3)", Math.round(kcm.flashBrightness * 100 / kcm.flashMaxBrightness), kcm.flashBrightness, kcm.flashMaxBrightness)
                        : i18n("Off (remembers %1% · synced with Flashlight Quick Tile)", Math.round(kcm.flashSavedBrightness * 100 / kcm.flashMaxBrightness))
                    checked: kcm.flashBrightness > 0
                    onToggled: kcm.toggleFlash(checked)
                }

                FormCard.FormDelegateSeparator {}

                FormCard.AbstractFormDelegate {
                    background: null
                    contentItem: RowLayout {
                        Layout.fillWidth: true
                        QQC2.Label {
                            text: i18n("Brightness (%1%)", Math.round(kcm.flashBrightness * 100 / kcm.flashMaxBrightness))
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 7
                        }
                        QQC2.Slider {
                            Layout.fillWidth: true
                            from: 0
                            to: kcm.flashMaxBrightness
                            stepSize: 5
                            value: kcm.flashBrightness
                            onMoved: kcm.setFlashBrightness(Math.round(value))
                        }
                    }
                }
            }

            FormCard.FormHeader { title: i18n("Dual 170 Hz LRA Haptics") }
            FormCard.FormCard {
                FormCard.FormComboBoxDelegate {
                    text: i18n("Feedbackd Haptic Profile")
                    description: kcm.hapticMotorsText
                    textRole: "label"
                    valueRole: "val"
                    model: [
                        { val: "full",   label: i18n("Full (OSK & notifications)") },
                        { val: "quiet",  label: i18n("Quiet (haptics only, no sounds)") },
                        { val: "silent", label: i18n("Silent (vibration off)") }
                    ]
                    currentIndex: {
                        for (let i = 0; i < model.length; i++) {
                            if (model[i].val === kcm.hapticProfile) return i
                        }
                        return 0
                    }
                    onActivated: function(idx) { kcm.setHapticProfile(model[idx].val) }
                }

                FormCard.FormDelegateSeparator {}

                FormCard.AbstractFormDelegate {
                    background: null
                    contentItem: RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing
                        QQC2.Label {
                            text: i18n("Strength (%1%)", kcm.hapticStrength)
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 7
                        }
                        QQC2.Slider {
                            Layout.fillWidth: true
                            from: 0
                            to: 100
                            stepSize: 5
                            value: kcm.hapticStrength
                            onMoved: kcm.setHapticStrength(Math.round(value))
                        }
                    }
                }

                FormCard.FormDelegateSeparator {}

                FormCard.AbstractFormDelegate {
                    background: null
                    contentItem: ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        QQC2.Label {
                            text: i18n("Test Motors & Feedbackd Theme")
                            font: Kirigami.Theme.smallFont
                            opacity: 0.75
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing

                            QQC2.Button {
                                text: i18n("Test Left")
                                icon.name: "arrow-left"
                                onClicked: kcm.testHapticMotor("left")
                            }
                            QQC2.Button {
                                text: i18n("Test Right")
                                icon.name: "arrow-right"
                                onClicked: kcm.testHapticMotor("right")
                            }
                            QQC2.Button {
                                text: i18n("Test Both")
                                icon.name: "notifications"
                                onClicked: kcm.testHapticMotor("both")
                            }
                            QQC2.Button {
                                text: i18n("Test Notification")
                                icon.name: "dialog-information"
                                onClicked: kcm.testFeedbackEvent("notification-new-generic")
                            }
                        }
                    }
                }
            }
        }

        // Sub-tab 1: USB-C / DP & System DSP / A-B Slot Health
        ColumnLayout {
            spacing: 0

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing
                type: Kirigami.MessageType.Information
                text: kcm.hardwareStatusText
                visible: kcm.hardwareStatusText.length > 0
                showCloseButton: true
                onVisibleChanged: if (!visible) kcm.clearHardwareStatus()
            }

            FormCard.FormHeader { title: i18n("USB-C & DisplayPort Alt-Mode") }
            FormCard.FormCard {
                FormCard.FormTextDelegate { text: i18n("USB-C Role"); description: kcm.usbcRoleText }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate { text: i18n("DisplayPort (card1-DP-1)"); description: kcm.dpStatusText }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate { text: i18n("USB-PD Power"); description: kcm.usbText }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: i18n("Retrain USB-C SuperSpeed Link")
                    description: i18n("Runs y700-usb-ss-retrain if USB3/DP dock orientation stalls")
                    icon.name: "view-refresh"
                    trailingLogo.visible: false
                    onClicked: kcm.retrainUsbC()
                }
            }

            FormCard.FormHeader { title: i18n("microSD High-Speed Retimer (BH201)") }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: i18n("202 MHz SDR104 Mode (~91 MB/s)")
                    description: kcm.sdRetimerText
                    checked: kcm.sdRetimerOn
                    onToggled: kcm.setSdRetimer(checked)
                }
            }

            FormCard.FormHeader { title: i18n("Qualcomm DSPs & A/B Boot Slot") }
            FormCard.FormCard {
                FormCard.FormTextDelegate { text: i18n("Remoteprocs (ADSP / CDSP / WPSS)"); description: kcm.remoteprocText }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate { text: i18n("Kernel & Boot Slot"); description: kcm.systemInfoText }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: i18n("Refresh Hardware Info")
                    icon.name: "view-refresh"
                    trailingLogo.visible: false
                    onClicked: {
                        kcm.refreshHardware()
                        kcm.refreshBattery()
                    }
                }
            }
        }

        // Sub-tab 2: AW22127 RGB Ring Light
        ColumnLayout {
            id: ledRingTab
            spacing: 0

            readonly property var ring: kcm.ledRingState || ({})
            readonly property string curPreset: ring.preset || "charge"
            readonly property string effPreset: ring.effective_preset || curPreset
            readonly property string effReason: ring.reason || "manual"
            readonly property string curColor: ring.color || "#3c78ff"
            readonly property int curBrightness: ring.brightness !== undefined ? Number(ring.brightness) : 140
            readonly property int curSpeed: ring.speed !== undefined ? Number(ring.speed) : 4000
            readonly property bool autoRules: ring.auto_rules !== undefined ? Boolean(ring.auto_rules) : true
            readonly property bool ruleMedia: ring.rule_media_audio !== undefined ? Boolean(ring.rule_media_audio) : true
            readonly property string ruleMediaPreset: ring.rule_media_preset || "audio"
            readonly property bool ruleGaming: ring.rule_gaming_rgb !== undefined ? Boolean(ring.rule_gaming_rgb) : true
            readonly property string ruleGamingPreset: ring.rule_gaming_preset || "gaming"
            readonly property bool chargeOverride: ring.charge_override !== undefined ? Boolean(ring.charge_override) : true
            readonly property bool offWithScreen: ring.off_with_screen !== undefined ? Boolean(ring.off_with_screen) : true
            readonly property bool daemonRunning: ring.daemon_running !== undefined ? Boolean(ring.daemon_running) : false

            readonly property var rulePresetChoices: [
                { val: "audio",    label: i18n("Audio Visualizer") },
                { val: "gaming",   label: i18n("Gaming RGB") },
                { val: "pulsing",  label: i18n("Pulsing") },
                { val: "wave",     label: i18n("Wave") },
                { val: "constant", label: i18n("Constant") },
                { val: "charge",   label: i18n("Charge Halo") },
                { val: "off",      label: i18n("Off") }
            ]

            function ruleChoiceIndex(val) {
                for (let i = 0; i < rulePresetChoices.length; i++) {
                    if (rulePresetChoices[i].val === val) return i
                }
                return 0
            }

            readonly property var colorSwatches: [
                { name: "Legion Blue", hex: "#3c78ff" },
                { name: "Cyan", hex: "#00d4ff" },
                { name: "Emerald", hex: "#00e676" },
                { name: "Crimson", hex: "#ff2a55" },
                { name: "Amber", hex: "#ffab00" },
                { name: "Violet", hex: "#9d4edd" },
                { name: "White", hex: "#ffffff" }
            ]

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing
                type: kcm.ledRingStatusText.indexOf("failed") >= 0
                    ? Kirigami.MessageType.Error
                    : Kirigami.MessageType.Information
                text: kcm.ledRingStatusText
                visible: kcm.ledRingStatusText.length > 0
                showCloseButton: true
                onVisibleChanged: if (!visible) kcm.clearLedRingStatus()
            }

            FormCard.FormHeader { title: i18n("RGB Ring Status") }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    text: i18n("Active Mode")
                    description: {
                        const modeStr = ledRingTab.effPreset.toUpperCase()
                        const triggerStr = ledRingTab.effReason === "manual"
                            ? i18n("Manual preset")
                            : i18n("Auto-rule triggered by %1", ledRingTab.effReason)
                        const daemonStr = ledRingTab.daemonRunning ? i18n("Daemon active") : i18n("Daemon stopped")
                        return modeStr + " · " + triggerStr + " · " + daemonStr
                    }
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: i18n("Test Pulse")
                    description: i18n("Blink the rear RGB ring twice in %1", ledRingTab.curColor)
                    icon.name: "preferences-desktop-color"
                    trailingLogo.visible: false
                    onClicked: kcm.pulseLedRing(ledRingTab.curColor, 2)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: i18n("Refresh Status")
                    description: i18n("Reload live ring mode and daemon state")
                    icon.name: "view-refresh"
                    trailingLogo.visible: false
                    onClicked: kcm.refreshLedRing()
                }
            }

            FormCard.FormHeader { title: i18n("Presets") }
            FormCard.FormCard {
                FormCard.FormRadioDelegate {
                    text: i18n("Off")
                    description: i18n("Completely dark · overrides auto-rules and charging halo")
                    checked: ledRingTab.curPreset === "off"
                    onClicked: kcm.setLedRingPreset("off")
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormRadioDelegate {
                    text: i18n("Constant")
                    description: i18n("Solid static glow in your selected color")
                    checked: ledRingTab.curPreset === "constant"
                    onClicked: kcm.setLedRingPreset("constant")
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormRadioDelegate {
                    text: i18n("Pulsing")
                    description: i18n("Smooth breathing pulse animation")
                    checked: ledRingTab.curPreset === "pulsing"
                    onClicked: kcm.setLedRingPreset("pulsing")
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormRadioDelegate {
                    text: i18n("Wave")
                    description: i18n("Rotating chase wave around the rear ring")
                    checked: ledRingTab.curPreset === "wave"
                    onClicked: kcm.setLedRingPreset("wave")
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormRadioDelegate {
                    text: i18n("Gaming RGB")
                    description: i18n("Fast RGB rainbow cycle for gaming")
                    checked: ledRingTab.curPreset === "gaming"
                    onClicked: kcm.setLedRingPreset("gaming")
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormRadioDelegate {
                    text: i18n("Audio Visualizer")
                    description: i18n("PipeWire audio-reactive colors & brightness")
                    checked: ledRingTab.curPreset === "audio"
                    onClicked: kcm.setLedRingPreset("audio")
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormRadioDelegate {
                    text: i18n("Charge Halo")
                    description: i18n("Battery level color: 0–15% Red · 16–50% Orange · 51–80% Green · 81%+ Blue")
                    checked: ledRingTab.curPreset === "charge"
                    onClicked: kcm.setLedRingPreset("charge")
                }
            }

            FormCard.FormHeader { title: i18n("Color, Brightness & Speed") }
            FormCard.FormCard {
                FormCard.AbstractFormDelegate {
                    background: null
                    contentItem: ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        QQC2.Label {
                            text: i18n("Accent Color (%1)", ledRingTab.curColor)
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing

                            Repeater {
                                model: ledRingTab.colorSwatches
                                delegate: QQC2.Button {
                                    required property var modelData
                                    implicitWidth: Kirigami.Units.gridUnit * 2.4
                                    implicitHeight: Kirigami.Units.gridUnit * 2.0
                                    checkable: true
                                    checked: ledRingTab.curColor.toLowerCase() === modelData.hex.toLowerCase()
                                    onClicked: kcm.setLedRingColor(modelData.hex)
                                    contentItem: Rectangle {
                                        radius: Kirigami.Units.smallSpacing
                                        color: modelData.hex
                                        border.width: parent.checked ? 2 : 1
                                        border.color: parent.checked ? Kirigami.Theme.highlightColor : Kirigami.Theme.disabledTextColor
                                    }
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.text: modelData.name
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing
                            QQC2.TextField {
                                id: hexColorInput
                                Layout.fillWidth: true
                                placeholderText: "#3c78ff"
                                text: ledRingTab.curColor
                                maximumLength: 7
                            }
                            QQC2.Button {
                                text: i18n("Apply")
                                onClicked: kcm.setLedRingColor(hexColorInput.text.trim())
                            }
                        }
                    }
                }

                FormCard.FormDelegateSeparator {}

                FormCard.AbstractFormDelegate {
                    background: null
                    contentItem: RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing
                        QQC2.Label {
                            text: i18n("Brightness")
                            Layout.minimumWidth: Kirigami.Units.gridUnit * 5
                        }
                        QQC2.Slider {
                            id: ringBrightSlider
                            Layout.fillWidth: true
                            from: 10
                            to: 255
                            stepSize: 5
                            value: ledRingTab.curBrightness
                            onMoved: kcm.setLedRingBrightness(Math.round(value))
                        }
                        QQC2.Label {
                            text: Math.round((ringBrightSlider.value / 255.0) * 100) + "%"
                            Layout.minimumWidth: Kirigami.Units.gridUnit * 3
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                }

                FormCard.FormDelegateSeparator {}

                FormCard.AbstractFormDelegate {
                    background: null
                    contentItem: RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing
                        QQC2.Label {
                            text: i18n("Speed")
                            Layout.minimumWidth: Kirigami.Units.gridUnit * 5
                        }
                        QQC2.Slider {
                            id: ringSpeedSlider
                            Layout.fillWidth: true
                            from: 1000
                            to: 12000
                            stepSize: 250
                            value: Math.min(12000, Math.max(1000, ledRingTab.curSpeed))
                            onMoved: kcm.setLedRingSpeed(Math.round(value))
                        }
                        QQC2.Label {
                            text: (ringSpeedSlider.value / 1000.0).toFixed(1) + "s"
                            Layout.minimumWidth: Kirigami.Units.gridUnit * 3
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                }
            }

            FormCard.FormHeader { title: i18n("Automatic Rules & Hardware") }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: i18n("Enable Automatic Rules")
                    description: i18n("Dynamically switch ring mode based on running apps (never overrides manual Off)")
                    checked: ledRingTab.autoRules
                    onToggled: kcm.setLedRingRule("auto", checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: i18n("Media & Audio Rule")
                    description: i18n("Trigger when mpv, VLC, or active audio playback is detected")
                    enabled: ledRingTab.autoRules
                    checked: ledRingTab.ruleMedia
                    onToggled: kcm.setLedRingRule("media", checked)
                }
                FormCard.FormComboBoxDelegate {
                    text: i18n("Media & Audio Preset")
                    enabled: ledRingTab.autoRules && ledRingTab.ruleMedia
                    textRole: "label"
                    valueRole: "val"
                    model: ledRingTab.rulePresetChoices
                    currentIndex: ledRingTab.ruleChoiceIndex(ledRingTab.ruleMediaPreset)
                    onActivated: function(idx) {
                        kcm.setLedRingRulePreset("media", ledRingTab.rulePresetChoices[idx].val)
                    }
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: i18n("Gaming Rule")
                    description: i18n("Trigger when Steam games or gamescope are running")
                    enabled: ledRingTab.autoRules
                    checked: ledRingTab.ruleGaming
                    onToggled: kcm.setLedRingRule("gaming", checked)
                }
                FormCard.FormComboBoxDelegate {
                    text: i18n("Gaming Preset")
                    enabled: ledRingTab.autoRules && ledRingTab.ruleGaming
                    textRole: "label"
                    valueRole: "val"
                    model: ledRingTab.rulePresetChoices
                    currentIndex: ledRingTab.ruleChoiceIndex(ledRingTab.ruleGamingPreset)
                    onActivated: function(idx) {
                        kcm.setLedRingRulePreset("gaming", ledRingTab.rulePresetChoices[idx].val)
                    }
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: i18n("Charging Status Override")
                    description: i18n("Show charging color while plugged in (disabled automatically in Off and Audio modes)")
                    checked: ledRingTab.chargeOverride
                    onToggled: kcm.setLedRingRule("charge-override", checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: i18n("Turn Off With Screen")
                    description: i18n("Turn off the LED ring while the display is asleep")
                    checked: ledRingTab.offWithScreen
                    onToggled: kcm.setLedRingRule("off-with-screen", checked)
                }
            }
        }
    }
}
