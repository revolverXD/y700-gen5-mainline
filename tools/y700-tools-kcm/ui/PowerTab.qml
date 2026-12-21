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

    property var plugDraft: ({})
    property bool syncingPlug: false

    function syncPlug() {
        syncingPlug = true
        try {
            plugDraft = JSON.parse(JSON.stringify(kcm.plugConfig || {}))
        } catch (e) {
            plugDraft = {}
        }
        if (plugDraft.enabled === undefined) plugDraft.enabled = false
        if (plugDraft.auto_bypass === undefined) plugDraft.auto_bypass = false
        if (plugDraft.auto_bypass_min_pct === undefined) plugDraft.auto_bypass_min_pct = 80
        if (plugDraft.auto_bypass_min_mv === undefined) plugDraft.auto_bypass_min_mv = 0
        if (plugDraft.caffeine === undefined) plugDraft.caffeine = false
        if (plugDraft.refresh_rate === undefined) plugDraft.refresh_rate = ""
        if (plugDraft.perf_mode === undefined) plugDraft.perf_mode = ""
        if (plugDraft.sound_mode === undefined) plugDraft.sound_mode = ""
        if (plugDraft.on_plug_cmd === undefined) plugDraft.on_plug_cmd = ""
        if (plugDraft.on_unplug_cmd === undefined) plugDraft.on_unplug_cmd = ""
        syncingPlug = false
    }

    function updatePlug(key, val) {
        if (syncingPlug) return
        const next = JSON.parse(JSON.stringify(plugDraft))
        next[key] = val
        plugDraft = next
        kcm.savePlugConfig(plugDraft)
    }

    Component.onCompleted: syncPlug()

    Connections {
        target: kcm
        function onPlugConfigChanged() { root.syncPlug() }
    }

    Timer {
        interval: 2500
        repeat: true
        running: root.visible
        onTriggered: {
            kcm.refreshBattery()
            if (root.subTab === 1) kcm.refreshPerf()
        }
    }

    Timer {
        interval: 10000
        repeat: true
        running: root.visible && root.subTab === 2
        onTriggered: kcm.refreshBattMon()
    }

    QQC2.TabBar {
        id: subBar
        Layout.fillWidth: true
        currentIndex: root.subTab
        onCurrentIndexChanged: {
            root.subTab = currentIndex
            if (currentIndex === 0) kcm.refreshBattery()
            else if (currentIndex === 1) kcm.refreshPerf()
            else if (currentIndex === 2) kcm.refreshBattMon()
        }
        QQC2.TabButton { text: i18n("Charge & Auto") }
        QQC2.TabButton { text: i18n("Perf & Thermals") }
        QQC2.TabButton { text: i18n("Battery Monitor") }
    }

    StackLayout {
        Layout.fillWidth: true
        currentIndex: root.subTab
        readonly property Item activeItem: currentIndex >= 0 && currentIndex < children.length ? children[currentIndex] : null
        implicitHeight: activeItem ? activeItem.implicitHeight : 0

        // Sub-tab 0: Charge Bypass, Charge Limit & Plug-In Automation
        ColumnLayout {
            spacing: 0

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing
                type: Kirigami.MessageType.Error
                text: kcm.bypassError || kcm.plugError
                visible: (kcm.bypassError && kcm.bypassError.length > 0) || (kcm.plugError && kcm.plugError.length > 0)
            }

            FormCard.FormHeader { title: i18n("Hardware Charge Bypass") }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: i18n("Charge Bypass")
                    description: kcm.bypassOn
                        ? i18n("USB powers the tablet directly; battery charging inhibited")
                        : i18n("Normal charging active")
                    checked: kcm.bypassOn
                    onToggled: kcm.setBypass(checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate { text: i18n("Battery"); description: kcm.batteryText }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate { text: i18n("USB Power"); description: kcm.usbText }
            }

            FormCard.FormHeader { title: i18n("Battery Charge Limit") }
            FormCard.FormCard {
                FormCard.FormComboBoxDelegate {
                    id: limitCombo
                    text: i18n("Stop Charging At")
                    description: i18n("ADSP hardware SoC threshold (100% disables cap)")
                    textRole: "label"
                    valueRole: "val"
                    model: [
                        { val: 100, label: i18n("100% (No Limit)") },
                        { val: 90,  label: i18n("90%") },
                        { val: 85,  label: i18n("85%") },
                        { val: 80,  label: i18n("80% (Recommended)") }
                    ]
                    currentIndex: {
                        for (let i = 0; i < model.length; i++) {
                            if (model[i].val === kcm.chargeLimit) return i
                        }
                        return 0
                    }
                    onActivated: function(idx) { kcm.setChargeLimit(model[idx].val) }
                }
            }

            FormCard.FormHeader { title: i18n("Plug-In Automation (y700-plug-watch)") }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: i18n("Enable Plug-In Automation")
                    description: i18n("Automatically apply settings when plugged in and restore on unplug")
                    checked: !!root.plugDraft.enabled
                    onToggled: root.updatePlug("enabled", checked)
                }

                FormCard.FormDelegateSeparator { visible: !!root.plugDraft.enabled }

                FormCard.FormSwitchDelegate {
                    visible: !!root.plugDraft.enabled
                    text: i18n("Auto Charge Bypass on Plug")
                    description: i18n("Charge normally until thresholds are met, then switch to Charge Bypass")
                    checked: !!root.plugDraft.auto_bypass
                    onToggled: root.updatePlug("auto_bypass", checked)
                }

                FormCard.FormDelegateSeparator { visible: !!root.plugDraft.enabled && !!root.plugDraft.auto_bypass }

                FormCard.FormComboBoxDelegate {
                    visible: !!root.plugDraft.enabled && !!root.plugDraft.auto_bypass
                    text: i18n("Start Bypass At Battery Level")
                    description: i18n("5% hysteresis prevents toggling at the threshold")
                    textRole: "label"
                    valueRole: "val"
                    model: [
                        { val: 0,  label: i18n("0% (Immediately)") },
                        { val: 60, label: i18n("60%") },
                        { val: 70, label: i18n("70%") },
                        { val: 75, label: i18n("75%") },
                        { val: 80, label: i18n("80% (Recommended)") },
                        { val: 85, label: i18n("85%") },
                        { val: 90, label: i18n("90%") },
                        { val: 95, label: i18n("95%") }
                    ]
                    currentIndex: {
                        const v = Number(root.plugDraft.auto_bypass_min_pct ?? 80)
                        for (let i = 0; i < model.length; i++) {
                            if (model[i].val === v) return i
                        }
                        return 4
                    }
                    onActivated: function(idx) { root.updatePlug("auto_bypass_min_pct", model[idx].val) }
                }

                FormCard.FormDelegateSeparator { visible: !!root.plugDraft.enabled && !!root.plugDraft.auto_bypass }

                FormCard.FormComboBoxDelegate {
                    visible: !!root.plugDraft.enabled && !!root.plugDraft.auto_bypass
                    text: i18n("Minimum Battery Voltage")
                    description: i18n("Optional voltage gate (80 mV hysteresis); both % and voltage must be met")
                    textRole: "label"
                    valueRole: "val"
                    model: [
                        { val: 0,    label: i18n("Any voltage (use % only)") },
                        { val: 3900, label: i18n("3.90 V") },
                        { val: 4000, label: i18n("4.00 V") },
                        { val: 4050, label: i18n("4.05 V") },
                        { val: 4100, label: i18n("4.10 V (~80%)") },
                        { val: 4150, label: i18n("4.15 V (~85%)") },
                        { val: 4200, label: i18n("4.20 V (~90%)") },
                        { val: 4250, label: i18n("4.25 V") }
                    ]
                    currentIndex: {
                        const v = Number(root.plugDraft.auto_bypass_min_mv ?? 0)
                        for (let i = 0; i < model.length; i++) {
                            if (model[i].val === v) return i
                        }
                        return 0
                    }
                    onActivated: function(idx) { root.updatePlug("auto_bypass_min_mv", model[idx].val) }
                }

                FormCard.FormDelegateSeparator { visible: !!root.plugDraft.enabled }

                FormCard.FormSwitchDelegate {
                    visible: !!root.plugDraft.enabled
                    text: i18n("Enable Caffeine While Plugged In")
                    description: i18n("Prevent screen blanking and suspend while connected to USB power")
                    checked: !!root.plugDraft.caffeine
                    onToggled: root.updatePlug("caffeine", checked)
                }

                FormCard.FormDelegateSeparator { visible: !!root.plugDraft.enabled }

                FormCard.FormComboBoxDelegate {
                    visible: !!root.plugDraft.enabled
                    text: i18n("Plugged-In Refresh Rate")
                    textRole: "label"
                    valueRole: "val"
                    model: [
                        { val: "",    label: i18n("Unchanged") },
                        { val: "60",  label: i18n("60 Hz") },
                        { val: "90",  label: i18n("90 Hz") },
                        { val: "120", label: i18n("120 Hz") },
                        { val: "144", label: i18n("144 Hz") }
                    ]
                    currentIndex: {
                        for (let i = 0; i < model.length; i++) {
                            if (model[i].val === root.plugDraft.refresh_rate) return i
                        }
                        return 0
                    }
                    onActivated: function(idx) { root.updatePlug("refresh_rate", model[idx].val) }
                }

                FormCard.FormDelegateSeparator { visible: !!root.plugDraft.enabled }

                FormCard.FormComboBoxDelegate {
                    visible: !!root.plugDraft.enabled
                    text: i18n("Plugged-In Performance Mode")
                    textRole: "label"
                    valueRole: "val"
                    model: [
                        { val: "",            label: i18n("Unchanged") },
                        { val: "power-saver", label: i18n("Power Saving") },
                        { val: "balanced",    label: i18n("Balanced") },
                        { val: "performance", label: i18n("Performance") }
                    ]
                    currentIndex: {
                        for (let i = 0; i < model.length; i++) {
                            if (model[i].val === root.plugDraft.perf_mode) return i
                        }
                        return 0
                    }
                    onActivated: function(idx) { root.updatePlug("perf_mode", model[idx].val) }
                }

                FormCard.FormDelegateSeparator { visible: !!root.plugDraft.enabled }

                FormCard.FormComboBoxDelegate {
                    visible: !!root.plugDraft.enabled
                    text: i18n("Plugged-In Sound Mode")
                    model: {
                        const list = [i18n("(Unchanged)")]
                        const presets = kcm.dspPresets || []
                        for (let i = 0; i < presets.length; i++) list.push(presets[i])
                        return list
                    }
                    currentIndex: {
                        if (!root.plugDraft.sound_mode) return 0
                        const idx = model.indexOf(root.plugDraft.sound_mode)
                        return idx >= 0 ? idx : 0
                    }
                    onActivated: function(idx) {
                        root.updatePlug("sound_mode", idx === 0 ? "" : model[idx])
                    }
                }

                FormCard.FormDelegateSeparator { visible: !!root.plugDraft.enabled }

                FormCard.FormTextFieldDelegate {
                    id: plugCmdField
                    visible: !!root.plugDraft.enabled
                    label: i18n("On-Plug Custom Command (Optional)")
                    placeholderText: i18n("e.g. notify-send 'Docked'")
                    text: root.plugDraft.on_plug_cmd || ""
                    onEditingFinished: root.updatePlug("on_plug_cmd", text)
                }

                FormCard.FormDelegateSeparator { visible: !!root.plugDraft.enabled }

                FormCard.FormTextFieldDelegate {
                    id: unplugCmdField
                    visible: !!root.plugDraft.enabled
                    label: i18n("On-Unplug Custom Command (Optional)")
                    placeholderText: i18n("e.g. notify-send 'On Battery'")
                    text: root.plugDraft.on_unplug_cmd || ""
                    onEditingFinished: root.updatePlug("on_unplug_cmd", text)
                }
            }
        }

        // Sub-tab 1: Performance & Thermals
        ColumnLayout {
            spacing: 0

            FormCard.FormHeader { title: i18n("Performance Profile") }
            FormCard.FormCard {
                FormCard.FormComboBoxDelegate {
                    text: i18n("Power Profile")
                    description: i18n("Synced with the Performance Quick Setting")
                    textRole: "label"
                    valueRole: "val"
                    model: [
                        { val: "power-saver", label: i18n("Power Saving (CPU ≤ 1.48 GHz, GPU ≤ 500 MHz)") },
                        { val: "balanced",    label: i18n("Balanced (Everyday use)") },
                        { val: "performance", label: i18n("Performance (Raised CPU/GPU floors)") }
                    ]
                    currentIndex: {
                        for (let i = 0; i < model.length; i++) {
                            if (model[i].val === kcm.perfMode) return i
                        }
                        return 1
                    }
                    onActivated: function(idx) { kcm.setPerfMode(model[idx].val) }
                }
            }

            FormCard.FormHeader { title: i18n("Live Telemetry") }
            FormCard.FormCard {
                FormCard.FormTextDelegate { text: i18n("Temperatures"); description: kcm.thermalText }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate { text: i18n("Adreno 840 GPU"); description: kcm.gpuText }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate { text: i18n("ZRAM Swap"); description: kcm.zramText }
                FormCard.FormDelegateSeparator {}
                FormCard.FormComboBoxDelegate {
                    text: i18n("ZRAM Size")
                    description: i18n("Compressed RAM swap (managed via tb323fu-ctl memory zram)")
                    textRole: "label"
                    valueRole: "val"
                    model: [
                        { val: "ram", label: i18n("Auto (100% RAM)") },
                        { val: "2G",  label: i18n("2 GB") },
                        { val: "4G",  label: i18n("4 GB") },
                        { val: "6G",  label: i18n("6 GB") },
                        { val: "8G",  label: i18n("8 GB") },
                        { val: "10G", label: i18n("10 GB") },
                        { val: "12G", label: i18n("12 GB") },
                        { val: "16G", label: i18n("16 GB") }
                    ]
                    currentIndex: {
                        for (let i = 0; i < model.length; i++) {
                            if (model[i].val === kcm.zramSize) return i
                        }
                        return 0
                    }
                    onActivated: function(idx) { kcm.setZramSize(model[idx].val) }
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: i18n("Refresh Telemetry")
                    icon.name: "view-refresh"
                    trailingLogo.visible: false
                    onClicked: kcm.refreshPerf()
                }
            }
        }

        // Sub-tab 2: Battery & Drain Monitor (y700-battmon)
        ColumnLayout {
            id: battMonCol
            spacing: 0

            readonly property var bm: kcm.battMon || ({})
            readonly property var bmLive: bm.live || ({})
            readonly property var bmAvg: bm.averages || ({})
            readonly property var bmPd: bm.powerdevil || ({})
            readonly property var bmWarnings: bm.warnings || []
            readonly property var bmTopCum: bm.top_cumulative || []
            readonly property var bmHourly: bm.hourly || []

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing
                type: Kirigami.MessageType.Error
                text: kcm.battMonError
                visible: kcm.battMonError && kcm.battMonError.length > 0
            }

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing
                type: Kirigami.MessageType.Warning
                text: battMonCol.bmWarnings.join("\n")
                visible: battMonCol.bmWarnings.length > 0
            }

            FormCard.FormHeader { title: i18n("Live Draw & Sleep Health") }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    text: i18n("Live Power")
                    description: {
                        const lv = battMonCol.bmLive
                        if (lv.pct === undefined) return i18n("Loading…")
                        const w = Number(lv.w || 0).toFixed(2)
                        const ma = Math.round(Number(lv.ma || 0))
                        const v = (Number(lv.mv || 0) / 1000).toFixed(2)
                        const t = Number(lv.temp_c || 0).toFixed(1)
                        const sign = ma > 0 ? "+" : ""
                        return `${lv.pct}% (${lv.status}) · ${sign}${w} W (${sign}${ma} mA @ ${v} V) · ${t} °C`
                    }
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate {
                    text: i18n("Estimated Remaining")
                    description: battMonCol.bm.est_hours !== undefined && battMonCol.bm.est_hours !== null
                        ? i18n("~%1 hours at current draw", Number(battMonCol.bm.est_hours).toFixed(1))
                        : (battMonCol.bmLive.status === "Charging" ? i18n("Charging") : i18n("—"))
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate {
                    text: i18n("s2idle Deep Standby")
                    description: {
                        const lv = battMonCol.bmLive
                        const pd = battMonCol.bmPd
                        if (lv.s2idle_ok === undefined) return i18n("—")
                        const hrs = (Number(lv.uptime_sec || 0) / 3600).toFixed(1)
                        const pdOk = !pd.exists
                            ? i18n("PowerDevil: defaults (no powerdevilrc)")
                            : (pd.battery_auto_suspend
                                ? i18n("Auto-suspend ON (%1s)", pd.timeout_sec || 0)
                                : i18n("Auto-suspend OFF in powerdevilrc"))
                        return `${lv.s2idle_ok} sleeps (${lv.s2idle_fail} fail) in ${hrs} h · ${pdOk}`
                    }
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate {
                    text: i18n("Drain Averages")
                    description: {
                        const avg = battMonCol.bmAvg
                        const onMa = avg.screen_on_ma !== undefined && avg.screen_on_ma !== null ? `${Math.round(avg.screen_on_ma)} mA` : "—"
                        const offMa = avg.screen_off_ma !== undefined && avg.screen_off_ma !== null ? `${Math.round(avg.screen_off_ma)} mA` : "—"
                        const slpMa = avg.s2idle_ma !== undefined && avg.s2idle_ma !== null ? `${Math.round(avg.s2idle_ma)} mA` : "—"
                        return i18n("Screen On: %1 · Screen Off Awake: %2 · s2idle: %3 (%4 samples)", onMa, offMa, slpMa, avg.samples || 0)
                    }
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate {
                    text: i18n("Background State")
                    description: i18n("Droidloom: %1 · Double-Tap Wake: %2",
                        battMonCol.bm.droidloom ? i18n("Running") : i18n("Stopped"),
                        battMonCol.bmLive.dt2w || "unknown")
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: kcm.battMonBusy ? i18n("Refreshing…") : i18n("Refresh Battery Monitor")
                    icon.name: "view-refresh"
                    trailingLogo.visible: false
                    enabled: !kcm.battMonBusy
                    onClicked: kcm.refreshBattMon()
                }
            }

            FormCard.FormHeader { title: i18n("Top CPU Consumers (Since Boot)") }
            FormCard.FormCard {
                Repeater {
                    model: battMonCol.bmTopCum.slice(0, 6)
                    delegate: ColumnLayout {
                        spacing: 0
                        Layout.fillWidth: true
                        FormCard.FormDelegateSeparator { visible: index > 0 }
                        FormCard.FormTextDelegate {
                            text: modelData.android ? `${modelData.comm} [Android]` : modelData.comm
                            description: i18n("%1 s CPU time", Number(modelData.cpu_sec || 0).toFixed(1))
                        }
                    }
                }
            }

            FormCard.FormHeader {
                title: battMonCol.bm.history_source === "powerlog"
                    ? i18n("Hourly Drain History (from powerlog)")
                    : i18n("Hourly Drain History (last 12 h)")
            }
            FormCard.FormCard {
                Repeater {
                    model: battMonCol.bmHourly.slice().reverse()
                    delegate: ColumnLayout {
                        spacing: 0
                        Layout.fillWidth: true
                        FormCard.FormDelegateSeparator { visible: index > 0 }
                        FormCard.FormTextDelegate {
                            text: {
                                const d = Number(modelData.delta_pct || 0)
                                const ds = d > 0 ? `+${d}%` : `${d}%`
                                return `${modelData.hour}  ·  ${modelData.start_pct}% → ${modelData.end_pct}% (${ds})`
                            }
                            description: {
                                const ma = Math.round(Number(modelData.avg_ma || 0))
                                const w = Number(modelData.avg_w || 0).toFixed(2)
                                const s = ma > 0 ? "+" : ""
                                return `${s}${ma} mA (${s}${w} W) · s2idle: ${modelData.s2idle || 0} · ${modelData.status || ""}`
                            }
                        }
                    }
                }
            }
        }
    }
}
