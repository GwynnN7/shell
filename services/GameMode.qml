pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.State
import qs.services

Singleton {
    id: root

    readonly property var cfg: GlobalConfig.general.battery.powerManagement.profileBehaviors.gameMode

    // Kept in the shell's persistent state so game mode survives a restart or reboot, not just a
    // reload. Persistence is the state file's job; this is only a read of it until the user
    // switches game mode, which writes back below
    property bool enabled: PersistentState.gameMode
    // Whether the stored value has been picked up yet. Restoring game mode at startup should apply
    // its options without popping the "enabled" toast as if it had just been turned on
    property bool initialised: false
    // Held while game mode switches the power profile itself, so BatteryMonitor doesn't pop a
    // second toast on top of ours
    property bool switchingProfile: false
    readonly property int savedPowerProfile: PersistentState.savedPowerProfile

    function setDynamicConfs(): void {
        const effects = {};
        if (root.cfg.disableAnimations === "disable")
            effects["animations:enabled"] = 0;
        else if (root.cfg.disableAnimations === "enable")
            effects["animations:enabled"] = 1;

        if (root.cfg.disableBlur === "disable")
            effects["decoration:blur:enabled"] = 0;
        else if (root.cfg.disableBlur === "enable")
            effects["decoration:blur:enabled"] = 1;

        if (root.cfg.disableRounding === "disable")
            effects["decoration:rounding"] = 0;
        else if (root.cfg.disableRounding === "enable")
            effects["decoration:rounding"] = WindowSettings.rounding;

        if (root.cfg.disableShadows === "disable")
            effects["decoration:shadow:enabled"] = 0;
        else if (root.cfg.disableShadows === "enable")
            effects["decoration:shadow:enabled"] = 1;

        const merged = Object.assign({}, effects, root.cfg.options ?? ({}));
        Hypr.extras.applyOptions(merged);
    }

    function applyPowerProfile(): void {
        if (!PowerProfiles.hasPerformanceProfile)
            return;
        if (PersistentState.savedPowerProfile < 0)
            PersistentState.savedPowerProfile = PowerProfiles.profile;
        if (PowerProfiles.profile !== PowerProfile.Performance) {
            root.switchingProfile = true;
            PowerProfiles.profile = PowerProfile.Performance;
            root.switchingProfile = false;
        }
    }

    function restorePowerProfile(): void {
        if (PersistentState.savedPowerProfile < 0)
            return;
        if (PowerProfiles.profile === PowerProfile.Performance && PersistentState.savedPowerProfile !== PowerProfile.Performance) {
            root.switchingProfile = true;
            PowerProfiles.profile = PersistentState.savedPowerProfile;
            root.switchingProfile = false;
        }
        PersistentState.savedPowerProfile = -1;
    }

    // Updates or clears the profile to restore when leaving game mode, so a plug/unplug
    // event while gaming does not restore a stale pre-plug profile
    function updateSavedPowerProfile(profile: int): void {
        if (!root.enabled)
            return;
        PersistentState.savedPowerProfile = profile;
    }

    onEnabledChanged: {
        PersistentState.gameMode = root.enabled;
        startupTimer.stop();
        hyprReapplyTimer.stop();
        reloadRateTimer.stop();

        if (!root.initialised)
            return;

        if (root.enabled) {
            root.applyPowerProfile();
            Monitors.applyRefreshRate(root.cfg.setRefreshRate);
            root.setDynamicConfs();
            if (GlobalConfig.utilities.toasts.gameModeChanged)
                Toaster.toast(Tr.tr("Game mode enabled"), Tr.tr("Applied game mode optimizations"), "gamepad");
        } else {
            root.restorePowerProfile();
            // A reload drops every runtime `keyword monitor`; Monitors puts them back, and
            // BatteryMonitor.reapplyCurrent() restores or re-applies the active profile's rate
            Monitors.rememberForReload();
            Hypr.extras.message("reload");
            if (GlobalConfig.utilities.toasts.gameModeChanged)
                Toaster.toast(Tr.tr("Game mode disabled"), Tr.tr("Hyprland settings and shell effects restored"), "gamepad");
        }
    }

    Component.onCompleted: {
        if (root.enabled) {
            root.applyPowerProfile();
            root.setDynamicConfs();
            startupTimer.start();
        }
        root.initialised = true;
    }

    // Re-applies game mode's Hyprland options, power profile and refresh rate once Hyprland,
    // monitors and startup reloads have settled after a shell restart
    Timer {
        id: startupTimer

        interval: 1500
        onTriggered: {
            if (!root.enabled)
                return;
            root.applyPowerProfile();
            if (root.cfg.setRefreshRate)
                Monitors.reapplyRefreshRate(root.cfg.setRefreshRate);
            root.setDynamicConfs();
        }
    }

    // Re-applies Hyprland options when edited in settings while game mode is active. A reload
    // first clears any option that was just turned off; onConfigReloaded then puts the rest back
    Timer {
        id: hyprReapplyTimer

        interval: 300
        onTriggered: {
            if (!root.enabled)
                return;
            Monitors.rememberForReload();
            Hypr.extras.message("reload");
        }
    }

    Connections {
        function onSetRefreshRateChanged(): void {
            if (root.enabled && root.initialised)
                Monitors.applyRefreshRate(root.cfg.setRefreshRate);
        }

        function onDisableAnimationsChanged(): void {
            if (root.enabled && root.initialised)
                hyprReapplyTimer.restart();
        }

        function onDisableBlurChanged(): void {
            if (root.enabled && root.initialised)
                hyprReapplyTimer.restart();
        }

        function onDisableRoundingChanged(): void {
            if (root.enabled && root.initialised)
                hyprReapplyTimer.restart();
        }

        function onDisableShadowsChanged(): void {
            if (root.enabled && root.initialised)
                hyprReapplyTimer.restart();
        }

        function onOptionsChanged(): void {
            if (root.enabled && root.initialised)
                hyprReapplyTimer.restart();
        }

        target: root.cfg
    }

    // Re-applies game mode's refresh rate shortly after a Hyprland reload so it lands after
    // Monitors' own post-reload layout restoration
    Timer {
        id: reloadRateTimer

        interval: 250
        onTriggered: {
            if (root.enabled)
                Monitors.reapplyRefreshRate(root.cfg.setRefreshRate);
        }
    }

    Connections {
        function onConfigReloaded(): void {
            if (!root.enabled)
                return;
            root.setDynamicConfs();
            if (root.cfg.setRefreshRate)
                reloadRateTimer.restart();
        }

        target: Hypr
    }

    IpcHandler {
        function isEnabled(): bool {
            return root.enabled;
        }

        function toggle(): void {
            root.enabled = !root.enabled;
        }

        function enable(): void {
            root.enabled = true;
        }

        function disable(): void {
            root.enabled = false;
        }

        target: "gameMode"
    }
}
