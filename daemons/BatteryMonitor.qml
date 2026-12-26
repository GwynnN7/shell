import QtQuick
import Quickshell
import Quickshell.Services.UPower
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.services

Scope {
    id: root

    readonly property list<var> warnLevels: [...GlobalConfig.general.battery.warnLevels].sort((a, b) => a.level - b.level)
    // NOTE(fork): power management config, sorted from most severe to least
    readonly property list<var> powerThresholds: [...GlobalConfig.general.battery.powerManagement.thresholds].sort((a, b) => b.level - a.level)
    readonly property bool powerManagementEnabled: GlobalConfig.general.battery.powerManagement.enabled

    property real lastPercentage: 100
    property int currentThresholdIndex: -1
    property bool settingsModified: false
    // Profile active before the shell first changed it, for "restore" (-1 = nothing saved)
    property int originalProfile: -1
    // Profile the shell just switched to itself, so onProfileChanged doesn't re-apply that
    // profile's behaviour over the settings that asked for it (-1 = none pending)
    property int expectedProfile: -1
    // Whether the current plug state has been applied since the shell started
    property bool initialised: false
    // Hyprland option keys currently overridden by the active power profile; when a
    // switch drops any of these back to "Keep", Hyprland reloads to restore the user's config defaults
    property list<string> appliedHyprKeys: []
    // Last plug/threshold actions applied (without setPowerProfile), so a Hyprland reload triggered
    // by a dropped key still re-applies onUnplugged / onCharging / threshold overrides on top of
    // the active profile behaviour. Cleared on manual profile switches or when automation is disabled.
    property var lastActions: null

    readonly property list<string> effectKeys: ["disableAnimations", "disableBlur", "disableRounding", "disableShadows"]

    // NOTE(fork): a desktop PC (no battery) never gets a charging/unplugged event to pick a
    // profile for, so it starts on Performance once rather than whatever powerprofilesd happened
    // to come up with - PersistentProperties means this only ever fires once, so a later manual
    // choice is never overridden on a future restart
    PersistentProperties {
        id: desktopDefault

        property bool applied: false

        reloadableId: "batteryMonitorDesktopDefault"
    }

    function applyDesktopDefault(): void {
        if (desktopDefault.applied || UPower.displayDevice.isLaptopBattery)
            return;

        desktopDefault.applied = true;
        if (PowerProfiles.hasPerformanceProfile)
            PowerProfiles.profile = PowerProfile.Performance;
    }

    // NOTE(fork): critical-battery shell shutdown. Seconds left on the countdown (0 = not counting down), and
    // whether the shell has already been told to unload (so it is only asked once)
    property int shutdownRemaining: 0
    property bool shutdownFired: false
    readonly property var shutdownConfig: GlobalConfig.general.battery.powerManagement.shellShutdown

    function shutdownText(secs: int): string {
        return secs >= 60 && secs % 60 === 0 ? Tr.tr("%1 min").arg(secs / 60) : Tr.tr("%1 s").arg(secs);
    }

    function warnShutdown(secs: int): void {
        // The first toast stays up for the whole countdown; later reminders are shorter
        Toaster.toast(Tr.tr("Critical battery"), Tr.tr("Shell shuts down in %1. Plug in to cancel.").arg(root.shutdownText(secs)), "battery_android_alert", Toast.Error, Math.max(5000, secs * 1000));
    }

    function startShellShutdown(): void {
        root.shutdownRemaining = Math.max(1, root.shutdownConfig.delay);
        root.warnShutdown(root.shutdownRemaining);
        shutdownTimer.start();
    }

    function cancelShellShutdown(): void {
        if (!shutdownTimer.running)
            return;

        shutdownTimer.stop();
        root.shutdownRemaining = 0;
        Toaster.toast(Tr.tr("Shell shutdown cancelled"), Tr.tr("The battery is no longer critical"), "battery_charging_full", Toast.Success);
    }

    // Starts the countdown once the battery is at or below the level while unplugged, and cancels it if a charger
    // goes in or the level comes back up
    function checkShellShutdown(p: real): void {
        const critical = root.shutdownConfig.enabled && UPower.onBattery && p <= root.shutdownConfig.level;
        if (critical && !shutdownTimer.running && !root.shutdownFired)
            root.startShellShutdown();
        else if (!critical && shutdownTimer.running)
            root.cancelShellShutdown();

        if (!critical)
            root.shutdownFired = false;
    }

    function handleBatteryWarnings(): void {
        const p = UPower.displayDevice.percentage * 100;
        root.checkShellShutdown(p);

        if (!UPower.onBattery) {
            root.lastPercentage = p;
            return;
        }

        if (root.lastPercentage >= 0) {
            for (const level of root.warnLevels) {
                if (p <= level.level && root.lastPercentage > level.level) {
                    Toaster.toast(Tr.trMarked(level.title ?? Tr.tr("Battery warning")), Tr.trMarked(level.message ?? Tr.tr("Battery level is low")), level.icon ?? "battery_android_alert", level.critical ? Toast.Error : Toast.Warning);
                    SoundEffects.play("lowBattery");
                    break;
                }
            }
        }

        if (!criticalPowerOffTimer.running && p <= GlobalConfig.general.battery.criticalLevel) {
            Toaster.toast(Tr.tr("Shutting down in 5 seconds"), Tr.tr("Powering off to prevent data loss"), "battery_android_alert", Toast.Error);
            criticalPowerOffTimer.start();
        }

        if (root.powerManagementEnabled)
            root.evaluateThresholds();

        root.lastPercentage = p;
    }

    // NOTE(fork): apply hyprland visual effect and profile options based on a power action schema
    function applyVisualEffects(settings, behaviour): void {
        // The shell's own effects follow the same switches as Hyprland's
        PowerSaving.applyEffects(settings);

        // Game mode owns Hyprland options while active; PowerSaving above still tracks the
        // profile/threshold state so it takes over cleanly once game mode turns off
        if (GameMode.enabled)
            return;

        const options = Object.assign({}, behaviour?.options ?? ({}));
        if (settings.disableAnimations === "disable")
            options["animations:enabled"] = 0;
        else if (settings.disableAnimations === "enable")
            options["animations:enabled"] = 1;

        if (settings.disableBlur === "disable")
            options["decoration:blur:enabled"] = 0;
        else if (settings.disableBlur === "enable")
            options["decoration:blur:enabled"] = 1;

        if (settings.disableRounding === "disable")
            options["decoration:rounding"] = 0;
        else if (settings.disableRounding === "enable")
            options["decoration:rounding"] = WindowSettings.rounding;

        if (settings.disableShadows === "disable")
            options["decoration:shadow:enabled"] = 0;
        else if (settings.disableShadows === "enable")
            options["decoration:shadow:enabled"] = 1;

        const keys = Object.keys(options);
        // If a previously overridden key is now "Keep" (omitted), reload Hyprland so the user's
        // config default takes back over; onConfigReloaded then re-applies any remaining keys
        if (root.appliedHyprKeys.some(k => !(k in options))) {
            root.appliedHyprKeys = [];
            Monitors.rememberForReload();
            Hypr.extras.message("reload");
            return;
        }

        if (keys.length > 0) {
            Hypr.extras.applyOptions(options);
            root.appliedHyprKeys = keys;
        }
    }

    function profileFromName(name: string): int {
        if (name === "power-saver")
            return PowerProfile.PowerSaver;
        if (name === "balanced")
            return PowerProfile.Balanced;
        if (name === "performance")
            return PowerProfile.Performance;
        return -1;
    }

    function behaviourFor(profile: int): var {
        const behaviours = GlobalConfig.general.battery.powerManagement.profileBehaviors;
        if (profile === PowerProfile.PowerSaver)
            return behaviours.powerSaver;
        if (profile === PowerProfile.Performance)
            return behaviours.performance;
        if (profile === PowerProfile.Balanced)
            return behaviours.balanced;
        return null;
    }

    function hasValue(value: var): bool {
        return value !== undefined && value !== null && value !== "" && value !== "unchanged";
    }

    function stripProfile(actions: var): var {
        return {
            setPowerProfile: "",
            setRefreshRate: actions.setRefreshRate ?? "",
            disableAnimations: actions.disableAnimations ?? "",
            disableBlur: actions.disableBlur ?? "",
            disableRounding: actions.disableRounding ?? "",
            disableShadows: actions.disableShadows ?? ""
        };
    }

    // NOTE(fork): applies a set of power actions (plug state, threshold or profile behaviour).
    // A profile switch also brings in that profile's behaviour, with the actions' own settings
    // taking precedence, so switching profile never undoes what the actions asked for.
    // Returns a short description of what was applied, for toasts.
    function applyActions(actions: var, restoreFallback: int): list<string> {
        let profile = -1;
        if (actions.setPowerProfile === "restore")
            profile = root.originalProfile >= 0 ? root.originalProfile : restoreFallback;
        else
            profile = root.profileFromName(actions.setPowerProfile ?? "");

        const behaviour = root.behaviourFor(profile >= 0 ? profile : PowerProfiles.profile);
        const effects = {};
        for (const key of root.effectKeys)
            effects[key] = root.hasValue(actions[key]) ? actions[key] : (behaviour && root.hasValue(behaviour[key]) ? behaviour[key] : "");

        let rate = "";
        if (root.hasValue(actions.setRefreshRate))
            rate = actions.setRefreshRate;
        else if (behaviour && root.hasValue(behaviour.setRefreshRate))
            rate = behaviour.setRefreshRate;

        if (GameMode.enabled) {
            if (profile >= 0)
                GameMode.updateSavedPowerProfile(profile);
        } else if (profile >= 0 && PowerProfiles.profile !== profile) {
            root.expectedProfile = profile;
            PowerProfiles.profile = profile;
        }

        root.applyVisualEffects(effects, behaviour);
        if (!GameMode.enabled)
            Monitors.applyRefreshRate(rate);

        return root.describe(GameMode.enabled ? -1 : profile, GameMode.enabled ? "" : rate, GameMode.enabled ? {} : effects);
    }

    function describe(profile: int, rate: string, effects: var): list<string> {
        const applied = [];
        if (profile === PowerProfile.PowerSaver)
            applied.push(Tr.tr("Power Saver"));
        else if (profile === PowerProfile.Balanced)
            applied.push(Tr.tr("Balanced"));
        else if (profile === PowerProfile.Performance)
            applied.push(Tr.tr("Performance"));

        if (rate === "auto")
            applied.push(Tr.tr("lowest Hz"));
        else if (rate === "restore")
            applied.push(Tr.tr("original Hz"));
        else if (rate)
            applied.push(`${rate}Hz`);

        const names = {
            disableAnimations: Tr.tr("animations"),
            disableBlur: Tr.tr("blur"),
            disableRounding: Tr.tr("rounding"),
            disableShadows: Tr.tr("shadows")
        };
        for (const key of root.effectKeys) {
            if (effects[key] === "disable")
                // TRANSLATORS: %1 = a visual effect, e.g. "blur"
                applied.push(Tr.tr("no %1").arg(names[key]));
            else if (effects[key] === "enable")
                // TRANSLATORS: %1 = a visual effect, e.g. "blur"
                applied.push(Tr.tr("%1 on").arg(names[key]));
        }
        return applied;
    }

    function toastApplied(title: string, applied: list<string>): void {
        if (GlobalConfig.utilities.toasts.lowPowerModeChanged && applied.length > 0)
            Toaster.toast(title, Tr.tr("Applied: %1").arg(applied.join(", ")), "battery_saver");
    }

    function saveOriginalSettings(): void {
        root.originalProfile = GameMode.enabled && GameMode.savedPowerProfile >= 0 ? GameMode.savedPowerProfile : PowerProfiles.profile;
    }

    function handleUnpluggedState(silent: bool): void {
        const config = GlobalConfig.general.battery.powerManagement.onUnplugged;

        if (!root.settingsModified)
            root.saveOriginalSettings();

        root.lastActions = root.stripProfile(config);
        const applied = root.applyActions(config, -1);
        root.settingsModified = true;
        if (!silent)
            root.toastApplied(Tr.tr("On battery"), applied);

        root.currentThresholdIndex = -1;
        if (config.evaluateThresholds)
            root.evaluateThresholds();
    }

    function evaluateThresholds(): void {
        if (!UPower.onBattery || !root.powerManagementEnabled)
            return;

        const p = UPower.displayDevice.percentage * 100;

        let targetThresholdIndex = -1;
        for (let i = 0; i < root.powerThresholds.length; i++) {
            if (p <= root.powerThresholds[i].level) {
                targetThresholdIndex = i;
                break;
            }
        }

        if (targetThresholdIndex !== root.currentThresholdIndex) {
            root.currentThresholdIndex = targetThresholdIndex;

            if (targetThresholdIndex >= 0)
                root.applyThreshold(root.powerThresholds[targetThresholdIndex]);
        }
    }

    function applyThreshold(threshold): void {
        if (!root.settingsModified)
            root.saveOriginalSettings();

        root.lastActions = root.stripProfile(threshold);
        const applied = root.applyActions(threshold, -1);
        root.settingsModified = true;
        root.toastApplied(Tr.tr("Battery saving active"), applied);
    }

    // NOTE(fork): runs on every plug-in, not only after the shell changed something on unplug,
    // so plugging in always gives the "When plugged in" settings
    function handleChargingState(silent: bool): void {
        const config = GlobalConfig.general.battery.powerManagement.onCharging;
        if (GameMode.enabled)
            GameMode.updateSavedPowerProfile(-1);

        root.lastActions = root.stripProfile(config);
        const applied = root.applyActions(config, PowerProfile.Balanced);

        root.settingsModified = false;
        root.originalProfile = -1;
        root.currentThresholdIndex = -1;
        if (!silent)
            root.toastApplied(Tr.tr("Plugged in"), applied);
    }

    // NOTE(fork): applies the settings for the current plug state once the battery is known,
    // so they hold after a shell restart instead of waiting for the next plug or unplug
    // NOTE(fork): puts back what is already in force (the active threshold, last plug actions, or
    // the current profile's behaviour) after Hyprland resets it. It never changes the power profile
    // and shows no toasts.
    function reapplyCurrent(): void {
        if (root.powerManagementEnabled && UPower.onBattery && root.currentThresholdIndex >= 0) {
            root.applyActions(root.stripProfile(root.powerThresholds[root.currentThresholdIndex]), -1);
            return;
        }

        if (root.powerManagementEnabled && root.lastActions) {
            root.applyActions(root.lastActions, -1);
            return;
        }

        const behaviour = root.behaviourFor(PowerProfiles.profile);
        if (behaviour)
            root.applyActions(root.stripProfile(behaviour), -1);
    }

    function applyCurrentState(): void {
        if (root.initialised)
            return;

        if (!root.powerManagementEnabled) {
            root.initialised = true;
            root.reapplyCurrent();
            return;
        }

        if (!UPower.displayDevice.ready)
            return;

        root.initialised = true;

        // NOTE(fork): a restart must not override the profile the user picked, so the plug-state actions (which
        // switch profile) only run on a real plug or unplug. Here the current profile's settings are put back.
        if (UPower.onBattery) {
            if (!root.settingsModified)
                root.saveOriginalSettings();
            root.settingsModified = true;
            root.currentThresholdIndex = -1;
        }
        root.reapplyCurrent();
        root.evaluateThresholds();
    }

    onPowerManagementEnabledChanged: {
        if (!root.powerManagementEnabled)
            root.lastActions = null;
        root.initialised = false;
        startupTimer.restart();
    }

    Component.onCompleted: startupTimer.start()

    Connections {
        function onOnBatteryChanged(): void {
            if (!UPower.displayDevice.ready)
                return;

            if (UPower.onBattery) {
                if (GlobalConfig.utilities.toasts.chargingChanged)
                    Toaster.toast(Tr.tr("Charger unplugged"), Tr.tr("Battery is discharging"), "power_off");
                root.handleBatteryWarnings();

                // NOTE(fork): apply power saving settings on unplug
                if (root.powerManagementEnabled)
                    root.handleUnpluggedState(false);
            } else {
                if (GlobalConfig.utilities.toasts.chargingChanged)
                    Toaster.toast(Tr.tr("Charger plugged in"), Tr.tr("Battery is charging"), "power");
                SoundEffects.play("chargingStarted");
                root.lastPercentage = 100;
                root.cancelShellShutdown();
                root.shutdownFired = false;

                // NOTE(fork): apply the plugged-in settings
                if (root.powerManagementEnabled)
                    root.handleChargingState(false);
            }
        }

        target: UPower
    }

    Connections {
        function onReadyChanged(): void {
            if (!UPower.displayDevice.ready)
                return;
            root.handleBatteryWarnings();
            root.applyDesktopDefault();
            startupTimer.restart();
        }

        target: UPower.displayDevice
    }

    Connections {
        function onPercentageChanged(): void {
            if (!UPower.displayDevice.ready)
                return;
            root.handleBatteryWarnings();
        }

        target: UPower.displayDevice
    }

    // NOTE(fork): react to power profile changes made outside the shell (e.g. the bar's battery
    // popout, or a manual pick on the Power & battery page) by applying that profile's
    // behaviour. Deliberately independent of powerManagementEnabled, which is only about the
    // plug/unplug/threshold automation - a manually picked profile applies its own behaviour
    // either way, battery or not. Changes the shell made itself already included it, merged
    // under the settings that asked for them, so they are skipped here.
    Connections {
        function onProfileChanged(): void {
            const expected = root.expectedProfile;
            root.expectedProfile = -1;
            if (PowerProfiles.profile === expected)
                return;

            const behaviour = root.behaviourFor(PowerProfiles.profile);
            if (!behaviour)
                return;

            if (!GameMode.switchingProfile)
                root.lastActions = null;

            const applied = root.applyActions(root.stripProfile(behaviour), -1);
            if (!GameMode.switchingProfile)
                root.toastApplied(root.describe(PowerProfiles.profile, "", {})[0] ?? "", applied);
        }

        target: PowerProfiles
    }

    // NOTE(fork): counts the critical-battery warning down and then unloads the shell (`caelestia shell stop`)
    Timer {
        id: shutdownTimer

        interval: 1000
        repeat: true
        onTriggered: {
            root.shutdownRemaining--;
            if (root.shutdownRemaining === 30 || root.shutdownRemaining === 10)
                root.warnShutdown(root.shutdownRemaining);

            if (root.shutdownRemaining <= 0) {
                shutdownTimer.stop();
                root.shutdownFired = true;
                root.runShutdown();
            }
        }
    }

    // Split out so the command is in one place
    function runShutdown(): void {
        Quickshell.execDetached(["caelestia", "shell", "stop"]);
    }

    // Gives Hyprland's monitor list a moment to load before the startup state is applied,
    // since refresh rates are set per monitor
    Timer {
        id: startupTimer

        interval: 1500
        onTriggered: root.applyCurrentState()
    }

    // NOTE(fork): a Hyprland config reload (changing the wallpaper rewrites the colour files it sources) puts the
    // monitor mode and the effect options back to what the config file says, e.g. 120Hz, so apply them again
    Connections {
        function onConfigReloaded(): void {
            root.appliedHyprKeys = [];
            reapplyTimer.restart();
        }

        target: Hypr
    }

    // If game mode turns on while a power profile had Hyprland overrides active,
    // reload Hyprland so none of those overrides leak into game mode; GameMode's onConfigReloaded
    // then puts game mode's own options back.
    Connections {
        function onEnabledChanged(): void {
            if (GameMode.enabled && root.appliedHyprKeys.length > 0) {
                root.appliedHyprKeys = [];
                Monitors.rememberForReload();
                Hypr.extras.message("reload");
            }
        }

        target: GameMode
    }

    // Re-applies the active profile's visual/Hyprland options when edited in Power & battery
    Connections {
        function onSetRefreshRateChanged(): void {
            profileOptionsTimer.restart();
        }

        function onDisableAnimationsChanged(): void {
            profileOptionsTimer.restart();
        }

        function onDisableBlurChanged(): void {
            profileOptionsTimer.restart();
        }

        function onDisableRoundingChanged(): void {
            profileOptionsTimer.restart();
        }

        function onDisableShadowsChanged(): void {
            profileOptionsTimer.restart();
        }

        function onOptionsChanged(): void {
            profileOptionsTimer.restart();
        }

        target: root.behaviourFor(PowerProfiles.profile)
    }

    Timer {
        id: profileOptionsTimer

        interval: 300
        onTriggered: {
            if (!GameMode.enabled)
                root.reapplyCurrent();
        }
    }

    Timer {
        id: reapplyTimer

        interval: 1000
        onTriggered: root.reapplyCurrent()
    }

    Timer {
        id: criticalPowerOffTimer

        interval: 5000
        onTriggered: SessionManager.poweroff()
    }
}
