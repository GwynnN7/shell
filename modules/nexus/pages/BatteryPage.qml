pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.nexus.common
import qs.modules.nexus.pages.battery

PageBase {
    id: root

    // NOTE(fork): thresholds are a QVariantList in config, mirrored into a local
    // JS model for editing and written back on every change
    property list<var> thresholds: [...GlobalConfig.general.battery.powerManagement.thresholds]
    readonly property var pm: GlobalConfig.general.battery.powerManagement
    // No battery (a desktop PC): everything plug/unplug/threshold-driven is meaningless, since
    // those events never happen - only a plain profile picker and what each profile does apply
    readonly property bool hasBattery: UPower.displayDevice.isLaptopBattery
    // Which preset the tabbed card is editing: "powerSaver", "balanced", "performance", or "gameMode"
    property string behaviourTab: "powerSaver"
    readonly property var activePreset: root.pm.profileBehaviors[root.behaviourTab]
    readonly property var activeOpts: root.activePreset.options ?? ({})
    readonly property list<string> customPresetKeys: Object.keys(root.activeOpts).filter(k => !root.isManagedOption(k, root.activeOpts[k])).sort()

    function isManagedOption(key: string, val: var): bool {
        if (key === "general:gaps_in" || key === "general:gaps_out")
            return val === 0;
        if (key === "general:border_size")
            return val === 1 && (root.activeOpts["general:gaps_in"] === 0 || root.activeOpts["general:gaps_out"] === 0);
        if (key === "general:allow_tearing")
            return val === 0 || val === 1;
        if (key === "input:accel_profile")
            return val === "flat" || val === "adaptive";
        return false;
    }

    function presetTriState(key: string, offVal: var, onVal: var): string {
        if (!(key in root.activeOpts))
            return "";
        if (root.activeOpts[key] === offVal)
            return "disable";
        if (root.activeOpts[key] === onVal)
            return "enable";
        return "";
    }

    function setPresetTriState(key: string, state: string, offVal: var, onVal: var): void {
        if (state === "disable")
            root.setPresetOption(key, offVal);
        else if (state === "enable")
            root.setPresetOption(key, onVal);
        else
            root.removePresetOption(key);
    }

    function parseHyprValue(raw: string): var {
        const s = raw.trim();
        if (s === "true")
            return true;
        if (s === "false")
            return false;
        if (/^-?\d+(?:\.\d+)?$/.test(s))
            return Number(s);
        return s;
    }

    function setPresetOption(key: string, value: var): void {
        const k = key.trim();
        if (!k)
            return;
        const next = Object.assign({}, root.activeOpts);
        next[k] = value;
        root.activePreset.options = next;
    }

    function removePresetOption(key: string): void {
        if (!(key in root.activeOpts))
            return;
        const next = Object.assign({}, root.activeOpts);
        delete next[key];
        root.activePreset.options = next;
    }

    function togglePresetGaps(enabled: bool): void {
        const next = Object.assign({}, root.activeOpts);
        if (enabled) {
            next["general:gaps_in"] = 0;
            next["general:gaps_out"] = 0;
            if (!("general:border_size" in next))
                next["general:border_size"] = 1;
        } else {
            delete next["general:gaps_in"];
            delete next["general:gaps_out"];
            if (next["general:border_size"] === 1)
                delete next["general:border_size"];
        }
        root.activePreset.options = next;
    }

    function addCustomPresetOption(): void {
        const key = keyInput.text.trim();
        const raw = valueInput.text.trim();
        if (!key || !raw)
            return;
        root.setPresetOption(key, root.parseHyprValue(raw));
        keyInput.clear();
        valueInput.clear();
    }

    function idleKind(entry: var): string {
        const action = entry.idleAction;
        if (action === "lock")
            return "lock";
        if (action === "dpms off")
            return "display";
        if (String(action).toLowerCase().includes("suspend") || String(action).toLowerCase().includes("hibernate"))
            return "sleep";
        return "";
    }

    function idleTimeout(kind: string): int {
        const entry = GlobalConfig.general.idle.timeouts.find(e => root.idleKind(e) === kind);
        return !entry || entry.enabled === false ? 0 : entry.timeout;
    }

    function setIdleTimeout(kind: string, seconds: int): void {
        const list = GlobalConfig.general.idle.timeouts.map(e => Object.assign({}, e));
        const entry = list.find(e => root.idleKind(e) === kind);
        if (entry) {
            entry.enabled = seconds > 0;
            if (seconds > 0)
                entry.timeout = seconds;
        } else if (seconds > 0) {
            const defaults = {
                lock: {
                    idleAction: "lock"
                },
                display: {
                    idleAction: "dpms off",
                    returnAction: "dpms on"
                },
                sleep: {
                    idleAction: ["suspendThenHibernate"]
                }
            };
            list.push(Object.assign({
                timeout: seconds
            }, defaults[kind]));
        }
        GlobalConfig.general.idle.timeouts = list;
    }

    function saveThresholds(): void {
        GlobalConfig.general.battery.powerManagement.thresholds = root.thresholds;
    }

    title: Tr.tr("Power & battery")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        PowerStatusCard {}

        BatteryHistory {
            Layout.topMargin: Tokens.spacing.small
            visible: root.hasBattery
        }

        // NOTE(fork): charge limit. Only laptops whose firmware exposes a threshold file get this
        // section; nothing else can stop the charge (services/ChargeLimit.qml)
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.hasBattery && ChargeLimit.supported
            spacing: Tokens.spacing.extraSmall / 2

            SectionHeader {
                text: Tr.tr("Charging")
            }

            ToggleRow {
                first: true
                text: Tr.tr("Limit the charge level")
                subtext: Tr.tr("Stop charging at the level below, to keep the battery healthy. The laptop's firmware must allow it")
                checked: ChargeLimit.enabled
                onToggled: ChargeLimit.setEnabled(checked)
            }

            StepperRow {
                last: true
                label: Tr.tr("Charge limit")
                // TRANSLATORS: % is the percent unit, leave it untranslated
                subtext: Tr.tr("Charging stops at this percentage (%)")
                value: ChargeLimit.limit
                from: 50
                to: 100
                stepSize: 5
                enabled: ChargeLimit.enabled
                onMoved: v => ChargeLimit.setLimit(Math.round(v))
            }
        }

        // General
        SectionHeader {
            text: Tr.tr("Power management")
        }

        NavRow {
            first: true
            last: !root.hasBattery
            icon: "notifications"
            text: Tr.tr("Notify when settings change")
            subtext: Tr.tr("Toast events, in Notifications settings")
            onClicked: root.nState.currentPageIdx = PageRegistry.indexOfKey("services")
        }

        // Plug/unplug/threshold-driven automation needs a battery to ever trigger at all
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.hasBattery
            spacing: Tokens.spacing.extraSmall / 2

            ToggleRow {
                last: true
                // SEARCH: profile performance balanced saver
                text: Tr.tr("Automatic power management")
                subtext: Tr.tr("Switch profile when plugging in, unplugging or running low")
                checked: root.pm.enabled
                onToggled: root.pm.enabled = checked
            }

            // Independent of automatic power management: warns, then unloads the whole shell to save what is left
            SectionHeader {
                text: Tr.tr("Critical battery")
            }

            ToggleRow {
                first: true
                text: Tr.tr("Unload the shell at a critical level")
                subtext: Tr.tr("Warn, then shut the shell down (caelestia shell stop) to stop it using power. Plugging in cancels it")
                checked: GlobalConfig.general.battery.powerManagement.shellShutdown.enabled
                onToggled: GlobalConfig.general.battery.powerManagement.shellShutdown.enabled = checked
            }

            StepperRow {
                // SEARCH: low battery percentage shutdown
                label: Tr.tr("Critical level")
                // TRANSLATORS: % is the percent unit, leave it untranslated
                subtext: Tr.tr("Battery percentage at or below which the countdown starts (%)")
                value: GlobalConfig.general.battery.powerManagement.shellShutdown.level
                from: 1
                to: 30
                stepSize: 1
                onMoved: v => GlobalConfig.general.battery.powerManagement.shellShutdown.level = Math.round(v)
            }

            StepperRow {
                last: true
                label: Tr.tr("Warning time")
                // TRANSLATORS: s is the seconds unit, leave it untranslated
                subtext: Tr.tr("Seconds between the warning and the shell unloading (s)")
                value: GlobalConfig.general.battery.powerManagement.shellShutdown.delay
                from: 10
                to: 300
                stepSize: 10
                onMoved: v => GlobalConfig.general.battery.powerManagement.shellShutdown.delay = Math.round(v)
            }
        }

        // Everything in this block needs a battery, and only runs with automatic power
        // management on - the profile behaviours further down apply regardless of either
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.hasBattery
            spacing: Tokens.spacing.extraSmall / 2
            enabled: root.pm.enabled
            opacity: enabled ? 1 : 0.5

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            // Which profile plugging in and unplugging switch to: just the profile, what it does is
            // in Profile behaviours below
            SectionHeader {
                text: Tr.tr("Plugging in and out")
            }

            PowerProfileSelector {
                first: true
                label: Tr.tr("Profile when plugged in")
                subtext: Tr.tr("Previous goes back to the profile from before unplugging")
                showRestore: true
                showUnchanged: true
                value: root.pm.onCharging.setPowerProfile
                onProfileChanged: v => root.pm.onCharging.setPowerProfile = v
            }

            PowerProfileSelector {
                label: Tr.tr("Profile on battery")
                subtext: Tr.tr("Keep current leaves whatever profile is already active alone, rather than switching it")
                showUnchanged: true
                value: root.pm.onUnplugged.setPowerProfile === "restore" ? "" : root.pm.onUnplugged.setPowerProfile
                onProfileChanged: v => root.pm.onUnplugged.setPowerProfile = v
            }

            ToggleRow {
                last: true
                text: Tr.tr("Use battery level thresholds")
                subtext: Tr.tr("Also apply the threshold actions below as the battery drains")
                checked: root.pm.onUnplugged.evaluateThresholds
                onToggled: root.pm.onUnplugged.evaluateThresholds = checked
            }

            // Thresholds
            SectionHeader {
                text: Tr.tr("Battery level thresholds")
            }

            StyledText {
                Layout.fillWidth: true
                Layout.bottomMargin: Tokens.spacing.small
                text: Tr.tr("Actions applied automatically when the battery falls below a level, while on battery power")
                color: Colours.palette.outline
                font: Tokens.font.label.small
                wrapMode: Text.WordWrap
            }

            Repeater {
                model: root.thresholds

                ThresholdCard {
                    first: index === 0

                    onThresholdChanged: newData => {
                        const thresholds = [...root.thresholds];
                        thresholds[index] = newData;
                        root.thresholds = thresholds;
                        root.saveThresholds();
                    }
                    onRemoveRequested: {
                        const thresholds = [...root.thresholds];
                        thresholds.splice(index, 1);
                        root.thresholds = thresholds;
                        root.saveThresholds();
                    }
                }
            }

            AddThresholdButton {
                first: root.thresholds.length === 0
                last: true

                onClicked: {
                    const thresholds = [...root.thresholds,
                        {
                            level: 50,
                            setPowerProfile: "",
                            setRefreshRate: "auto",
                            disableAnimations: "",
                            disableBlur: "",
                            disableRounding: "",
                            disableShadows: ""
                        }
                    ];
                    root.thresholds = thresholds;
                    root.saveThresholds();
                }
            }
        }

        // Battery-only notch visualiser option (per-profile shell savings live in Profile behaviours below)
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.hasBattery
            spacing: Tokens.spacing.extraSmall / 2

            SectionHeader {
                text: Tr.tr("On battery")
            }

            ToggleRow {
                first: true
                last: true
                text: Tr.tr("Keep the notch visualiser moving on battery")
                subtext: Tr.tr("Off, the bars beside the track only move for a moment after it changes, then rest as dots")
                checked: root.pm.notchVisualiserOnBattery
                onToggled: root.pm.notchVisualiserOnBattery = checked
            }
        }

        // Power profile & game mode behaviours: always available, battery or not, automatic
        // management on or off
        SectionHeader {
            text: Tr.tr("Profile behaviours")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            text: root.hasBattery ? Tr.tr("Applied whenever a profile or game mode is active. Plugged in, battery and threshold settings take priority over power profiles; game mode switches to Performance and overrides visual effects while active") : Tr.tr("Applied whenever a profile or game mode is active. Game mode switches to Performance and overrides visual effects while active")
            color: Colours.palette.outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            visible: GameMode.enabled && root.behaviourTab !== "gameMode"
            text: Tr.tr("Game mode is currently active and takes priority over settings it overrides.")
            color: Colours.palette.primary
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        SegmentedButtons {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            fillWidth: true
            value: root.behaviourTab
            options: [
                {
                    text: Tr.tr("Power Saver"),
                    icon: "energy_savings_leaf",
                    value: "powerSaver"
                },
                {
                    text: Tr.tr("Balanced"),
                    icon: "balance",
                    value: "balanced"
                },
                {
                    text: Tr.tr("Performance"),
                    icon: "speed",
                    value: "performance"
                },
                {
                    text: Tr.tr("Game mode"),
                    icon: "gamepad",
                    value: "gameMode"
                }
            ]
            onPicked: v => root.behaviourTab = v
        }

        // Identical layout across all four presets so switching tabs never shifts the UI.
        // Rows without a subtext come first, followed by rows with a subtext.
        RefreshRateSelector {
            first: true
            // SEARCH: game mode gaming refresh rate hz
            label: Tr.tr("Refresh rate")
            showRestore: root.behaviourTab !== "gameMode"
            showUnchanged: true
            value: root.activePreset.setRefreshRate
            onRateChanged: v => root.activePreset.setRefreshRate = v
        }

        TriStateRow {
            // SEARCH: game mode gaming animations widgets transitions fps motion
            label: Tr.tr("Animations")
            value: root.activePreset.disableAnimations
            onTriStateValueChanged: v => root.activePreset.disableAnimations = v
        }

        TriStateRow {
            // SEARCH: blur plugins effects overlay
            label: Tr.tr("Blur")
            value: root.activePreset.disableBlur
            onTriStateValueChanged: v => root.activePreset.disableBlur = v
        }

        TriStateRow {
            // SEARCH: rounding corners border radius
            label: Tr.tr("Rounding")
            value: root.activePreset.disableRounding
            onTriStateValueChanged: v => root.activePreset.disableRounding = v
        }

        TriStateRow {
            // SEARCH: shadows drop shadow
            label: Tr.tr("Shadows")
            value: root.activePreset.disableShadows
            onTriStateValueChanged: v => root.activePreset.disableShadows = v
        }

        TriStateRow {
            // SEARCH: game mode opaque opacity transparency windows widgets
            label: Tr.tr("Transparency")
            value: root.activePreset.disableTransparency
            onTriStateValueChanged: v => root.activePreset.disableTransparency = v
        }

        TriStateRow {
            // SEARCH: game mode idle inhibitor keep awake caffeine sleep lock
            label: Tr.tr("Keep awake")
            value: root.activePreset.inhibitIdle
            onTriStateValueChanged: v => root.activePreset.inhibitIdle = v
        }

        TriStateRow {
            // SEARCH: game mode dnd do not disturb notifications silence
            label: Tr.tr("Do not disturb")
            value: root.activePreset.enableDnd
            onTriStateValueChanged: v => root.activePreset.enableDnd = v
        }

        TriStateRow {
            // SEARCH: game mode night light mode hyprsunset blue filter warm colour temperature
            label: Tr.tr("Night light")
            subtext: HyprSunset.available ? "" : Tr.tr("Needs hyprsunset installed")
            value: root.activePreset.nightLight
            onTriStateValueChanged: v => root.activePreset.nightLight = v
        }

        ToggleRow {
            // SEARCH: game mode hyprland gaps border size
            text: Tr.tr("Remove window gaps")
            checked: root.activeOpts["general:gaps_in"] === 0 || root.activeOpts["general:gaps_out"] === 0
            onToggled: {
                root.togglePresetGaps(checked);
                checked = Qt.binding(() => root.activeOpts["general:gaps_in"] === 0 || root.activeOpts["general:gaps_out"] === 0);
            }
        }

        TriStateRow {
            // SEARCH: game mode gaming tearing vsync latency immediate hyprland
            label: Tr.tr("Screen tearing")
            subtext: Tr.tr("On enables Hyprland tearing to reduce input latency")
            value: root.presetTriState("general:allow_tearing", 0, 1)
            onTriStateValueChanged: v => root.setPresetTriState("general:allow_tearing", v, 0, 1)
        }

        TriStateRow {
            // SEARCH: game mode gaming mouse acceleration flat raw input adaptive
            label: Tr.tr("Mouse acceleration")
            subtext: Tr.tr("Off uses the flat profile for raw input; On uses adaptive")
            value: root.presetTriState("input:accel_profile", "flat", "adaptive")
            onTriStateValueChanged: v => root.setPresetTriState("input:accel_profile", v, "flat", "adaptive")
        }

        ToggleRow {
            // SEARCH: game mode visualizer cava spectrum audio beat
            text: Tr.tr("Pause audio visualisers")
            subtext: Tr.tr("Stop audio capture for the notch, wallpaper, floor and widget visualisers")
            checked: root.activePreset.pauseVisualisers
            onToggled: {
                root.activePreset.pauseVisualisers = checked;
                checked = Qt.binding(() => root.activePreset.pauseVisualisers);
            }
        }

        ToggleRow {
            // SEARCH: game mode lyrics desktop synced clock
            text: Tr.tr("Pause lyrics")
            subtext: Tr.tr("Unload desktop lyrics and pause lyrics widgets, timing and lookups")
            checked: root.activePreset.pauseLyrics
            onToggled: {
                root.activePreset.pauseLyrics = checked;
                checked = Qt.binding(() => root.activePreset.pauseLyrics);
            }
        }

        ToggleRow {
            // SEARCH: game mode live video wallpaper rotation cycle
            text: Tr.tr("Pause live wallpaper & rotation")
            subtext: Tr.tr("Freeze animated wallpapers and pause timed wallpaper rotation")
            checked: root.activePreset.pauseWallpaper
            onToggled: {
                root.activePreset.pauseWallpaper = checked;
                checked = Qt.binding(() => root.activePreset.pauseWallpaper);
            }
        }

        ToggleRow {
            last: true
            // SEARCH: game mode polling stats cpu gpu graph update check
            text: Tr.tr("Reduce background polling")
            subtext: Tr.tr("Pause the performance graph, slow system stats polling and pause update checks")
            checked: root.activePreset.reducePolling
            onToggled: {
                root.activePreset.reducePolling = checked;
                checked = Qt.binding(() => root.activePreset.reducePolling);
            }
        }

        SectionHeader {
            text: Tr.tr("Custom Hyprland options")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.largeIncreased
            Layout.rightMargin: Tokens.padding.largeIncreased
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("Extra Hyprland options applied while this profile is active (colon-separated key, e.g. misc:vrr = 1).")
            color: Colours.palette.outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        ConnectedRect {
            first: true
            last: root.customPresetKeys.length === 0

            Layout.fillWidth: true
            implicitHeight: addOptRow.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: addOptRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.medium
                spacing: Tokens.spacing.small

                StyledTextField {
                    id: keyInput

                    Layout.fillWidth: true
                    placeholderText: "misc:vrr"
                    verticalPadding: Tokens.padding.small
                    onAccepted: valueInput.forceActiveFocus()
                }

                StyledTextField {
                    id: valueInput

                    Layout.preferredWidth: Tokens.sizes.nexus.smallTextFieldWidth
                    placeholderText: "1"
                    verticalPadding: Tokens.padding.small
                    onAccepted: root.addCustomPresetOption()
                }

                IconButton {
                    icon: "add"
                    type: IconButton.Filled
                    disabled: !keyInput.text.trim() || !valueInput.text.trim()
                    onClicked: root.addCustomPresetOption()
                }
            }
        }

        Repeater {
            model: root.customPresetKeys

            ConnectedRect {
                id: optRow

                required property string modelData
                required property int index

                Layout.fillWidth: true
                first: false
                last: optRow.index === root.customPresetKeys.length - 1
                implicitHeight: optLayout.implicitHeight + Tokens.padding.medium * 2

                RowLayout {
                    id: optLayout

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.medium
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        text: optRow.modelData
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    StyledTextField {
                        id: optField

                        Layout.preferredWidth: Tokens.sizes.nexus.smallTextFieldWidth
                        verticalPadding: Tokens.padding.small
                        text: String(root.activeOpts[optRow.modelData] ?? "")

                        onEditingFinished: {
                            const raw = optField.text.trim();
                            if (!raw) {
                                optField.text = String(root.activeOpts[optRow.modelData] ?? "");
                                return;
                            }
                            const parsed = root.parseHyprValue(raw);
                            if (parsed !== root.activeOpts[optRow.modelData])
                                root.setPresetOption(optRow.modelData, parsed);
                        }
                    }

                    IconButton {
                        icon: "delete"
                        type: IconButton.Text
                        isRound: true
                        inactiveOnColour: Colours.palette.error
                        font: Tokens.font.icon.medium
                        onClicked: root.removePresetOption(optRow.modelData)
                    }
                }
            }
        }

        // Screen & lock
        SectionHeader {
            text: Tr.tr("Screen & lock")
        }

        IdleTimeline {
            first: true
            lockMins: Math.round(root.idleTimeout("lock") / 60)
            displayMins: Math.round(root.idleTimeout("display") / 60)
            sleepMins: Math.round(root.idleTimeout("sleep") / 60)
            onChanged: (kind, minutes) => root.setIdleTimeout(kind, minutes * 60)
        }

        ToggleRow {
            last: true
            // SEARCH: caffeine idle inhibit stay awake
            text: Tr.tr("Keep awake")
            subtext: Tr.tr("Hold off all three for now, the same as the toggle in the utilities panel")
            checked: IdleInhibitor.enabled
            onToggled: IdleInhibitor.setMode(checked ? IdleInhibitor.preventLockAndSleepMode : IdleInhibitor.off)
        }

        Item {
            Layout.fillHeight: true
            Layout.fillWidth: true
        }
    }
}
