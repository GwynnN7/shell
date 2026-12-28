pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Multimedia
import Caelestia.State
import qs.services
import qs.utils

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

    // NOTE(fork): every executable in here is run with "on" when game mode is turned on and "off" when it
    // is turned off, in order of name. Not when the shell starts with it already on
    readonly property string hooksDir: `${Paths.config}/game-mode.d`
    // How long one of them gets (s), so that one that hangs does not hold up the rest
    readonly property int hookTimeout: 30
    readonly property string hookRunner: `
        failed=0
        for hook in "$1"/*; do
            [ -f "$hook" ] && [ -x "$hook" ] || continue
            timeout -k 5 "$3" "$hook" "$2" >/dev/null || { echo "$hook $2: exit code $?" >&2; failed=1; }
        done
        exit $failed`
    // What to run them with once they are done with what they are running with now
    property string nextHookState

    // One run at a time: an "off" overtaken by a slow "on" would leave things as they are in game mode
    function runHooks(state: string): void {
        if (hookProc.running) {
            root.nextHookState = state;
            return;
        }
        hookProc.command = ["sh", "-c", root.hookRunner, "game-mode-hooks", root.hooksDir, state, root.hookTimeout.toString()];
        hookProc.running = true;
    }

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

    // Updates the profile to restore when leaving game mode, so a plug/unplug
    // event while gaming does not restore a stale pre-plug profile
    function updateSavedPowerProfile(profile: int): void {
        if (!root.enabled)
            return;
        PersistentState.savedPowerProfile = profile;
    }

    onEnabledChanged: {
        PersistentState.gameMode = root.enabled;
        startupTimer.stop();
        reclaimTimer.stop();
        hyprReapplyTimer.stop();
        reloadRateTimer.stop();

        if (!root.initialised)
            return;

        root.runHooks(root.enabled ? "on" : "off");

        if (root.enabled) {
            root.applyPowerProfile();
            Monitors.applyRefreshRate(root.cfg.setRefreshRate);
            root.setDynamicConfs();
            reclaimTimer.restart();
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
            reclaimTimer.start();
        }
        root.initialised = true;
    }

    // Reclaim cached pixmaps, snapshots, and window scene graph resources after Game mode settles
    Timer {
        id: reclaimTimer

        interval: 500
        onTriggered: {
            if (!root.enabled)
                return;
            Hypr.clearSnapshots();
            gc();
            MediaUtils.purgePixmapCache();
            CUtils.releaseAllWindowResources(true);
        }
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

    Process {
        id: hookProc

        stderr: SplitParser {
            onRead: line => console.warn(`Game mode script: ${line}`)
        }
        onExited: code => {
            if (code !== 0)
                Toaster.toast(Tr.tr("Game mode script failed"), Tr.tr("One of the scripts in %1 ended with an error").arg(root.hooksDir), "error", Toast.Error);

            const next = root.nextHookState;
            root.nextHookState = "";
            if (next)
                Qt.callLater(root.runHooks, next);
        }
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

        // Runs the scripts without touching game mode, to try them out
        function runHooks(state: string): string {
            if (state !== "on" && state !== "off")
                return "The state has to be on or off";
            root.runHooks(state);
            return `Running the scripts in ${root.hooksDir} with "${state}"`;
        }

        target: "gameMode"
    }
}
