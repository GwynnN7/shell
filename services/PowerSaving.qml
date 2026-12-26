pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.Services
import Caelestia.State
import qs.services

// Shell features to pause while the machine should be left alone, so saving power and gaming get
// more than a slower CPU governor. Controlled from Power & battery > Profile behaviours; all four
// presets (Power Saver, Balanced, Performance and Game mode) share the same controls.
Singleton {
    id: root

    readonly property var pm: GlobalConfig.general.battery.powerManagement
    readonly property var gm: root.pm.profileBehaviors.gameMode
    // Unplugged. One place for the whole shell to ask, so the decorative-motion rules all agree.
    readonly property bool onBattery: UPower.onBattery
    readonly property bool powerSaver: PowerProfiles.profile === PowerProfile.PowerSaver
    // Game mode is the shell's own switch rather than a power profile, so it gets the same savings
    // whether the machine is charging or not
    readonly property bool gameMode: GameMode.enabled

    // The active preset: Game mode while enabled, otherwise the active OS power profile
    readonly property var activeBehaviour: {
        const b = root.pm.profileBehaviors;
        if (root.gameMode)
            return b.gameMode;
        if (PowerProfiles.profile === PowerProfile.PowerSaver)
            return b.powerSaver;
        if (PowerProfiles.profile === PowerProfile.Performance)
            return b.performance;
        return b.balanced;
    }

    // Stops the performance graph's background recording; the dashboard shows the original cards
    readonly property bool pauseGraph: root.activeBehaviour.reducePolling
    // Stops audio capture for the notch, dashboard and wallpaper visualisers
    readonly property bool pauseVisualisers: root.activeBehaviour.pauseVisualisers
    // Stops synced lyrics rendering, D-Bus position polling and network lookups
    readonly property bool pauseLyrics: root.activeBehaviour.pauseLyrics
    // A live wallpaper is a full-screen video loop, so it goes with the visualisers; also pauses
    // timed wallpaper rotation so a swap never triggers an Hyprland reload while gaming
    readonly property bool pauseWallpaper: root.activeBehaviour.pauseWallpaper
    // Pauses background repo update checks while polling reduction is on
    readonly property bool pausePolling: root.activeBehaviour.reducePolling

    // Held while PowerSaving changes DND itself to avoid showing the toast
    property bool switchingDnd: false

    // The visual effects the current power settings (Power & battery > plug state, profile, thresholds) have
    // switched off. BatteryMonitor sets these along with the matching Hyprland options, and the shell's own
    // animations, blur and shadows follow them, so a "no blur / no animations" battery setting also applies to the
    // shell and not just to windows. Rounding is deliberately not among them: it only ever affects windows. Game
    // mode overrides any effect it explicitly sets ("disable" / "enable") and leaves "Keep" ("") untouched.
    // Everything defaults to on.
    property bool batteryAnimations: true
    property bool batteryBlur: true
    property bool batteryShadows: true

    readonly property bool animations: root.gameMode && root.gm.disableAnimations !== "" ? root.gm.disableAnimations === "enable" : root.batteryAnimations
    readonly property bool blur: root.gameMode && root.gm.disableBlur !== "" ? root.gm.disableBlur === "enable" : root.batteryBlur
    readonly property bool shadows: root.gameMode && root.gm.disableShadows !== "" ? root.gm.disableShadows === "enable" : root.batteryShadows
    // Pauses animated desktop/overlay plugins whenever animations are off
    readonly property bool pausePlugins: !root.animations
    // Forces all windows (via BlurController's Hyprland opaque rule), shell panels and desktop widgets opaque
    readonly property bool disableTransparency: root.activeBehaviour.disableTransparency === "disable"
    readonly property bool transparency: root.blur && !root.disableTransparency

    // Triple actions ("enable" | "disable" | "" Keep), shared across all four presets
    readonly property string desiredInhibitIdle: root.activeBehaviour.inhibitIdle
    readonly property string desiredEnableDnd: root.activeBehaviour.enableDnd
    readonly property string desiredNightLight: root.activeBehaviour.nightLight

    // How often decorative motion (spinning covers, drifting shapes, the visualiser ring) is redrawn. These are slow
    // movements, so nothing is lost at 30 a second, and each redraw of a layered shape is what it costs; on battery
    // or in Power Saver it drops to 15, and when animations are off it drops further still
    readonly property int fps: !root.animations ? 10 : (root.onBattery || root.powerSaver ? 15 : 30)
    readonly property int frameMs: Math.round(1000 / root.fps)

    // How many times slower the system readings (CPU, memory, disk, GPU, network) are polled on battery or with
    // polling reduction on. Game mode slows them furthest: each poll is a /proc read or an nvidia-smi run, and
    // neither belongs in the frame budget of a game
    readonly property int pollSlowdown: root.pausePolling ? (root.gameMode ? 6 : 3) : (root.onBattery ? 3 : 1)

    function applyEffects(settings: var): void {
        root.batteryAnimations = settings.disableAnimations !== "disable";
        root.batteryBlur = settings.disableBlur !== "disable";
        root.batteryShadows = settings.disableShadows !== "disable";
    }

    function syncInhibitIdle(): void {
        const want = root.desiredInhibitIdle;
        if (want === "enable") {
            if (RuntimeState.savedIdleMode < 0)
                RuntimeState.savedIdleMode = IdleInhibitor.mode;
            if (IdleInhibitor.mode < IdleInhibitor.preventLockAndSleepMode)
                IdleInhibitor.mode = IdleInhibitor.preventLockAndSleepMode;
            RuntimeState.appliedIdleMode = IdleInhibitor.mode;
        } else if (want === "disable") {
            if (RuntimeState.savedIdleMode < 0)
                RuntimeState.savedIdleMode = IdleInhibitor.mode;
            if (IdleInhibitor.mode !== IdleInhibitor.off)
                IdleInhibitor.mode = IdleInhibitor.off;
            RuntimeState.appliedIdleMode = IdleInhibitor.mode;
        } else if (RuntimeState.savedIdleMode >= 0) {
            if (IdleInhibitor.mode === RuntimeState.appliedIdleMode)
                IdleInhibitor.mode = RuntimeState.savedIdleMode;
            RuntimeState.savedIdleMode = -1;
            RuntimeState.appliedIdleMode = -1;
        }
    }

    function syncEnableDnd(): void {
        const want = root.desiredEnableDnd;
        if (want === "enable") {
            if (PersistentState.savedDnd < 0)
                PersistentState.savedDnd = PersistentState.doNotDisturb ? 1 : 0;
            if (!PersistentState.doNotDisturb) {
                root.switchingDnd = true;
                PersistentState.doNotDisturb = true;
                root.switchingDnd = false;
            }
            PersistentState.appliedDnd = 1;
        } else if (want === "disable") {
            if (PersistentState.savedDnd < 0)
                PersistentState.savedDnd = PersistentState.doNotDisturb ? 1 : 0;
            if (PersistentState.doNotDisturb) {
                root.switchingDnd = true;
                PersistentState.doNotDisturb = false;
                root.switchingDnd = false;
            }
            PersistentState.appliedDnd = 0;
        } else if (PersistentState.savedDnd >= 0) {
            if ((PersistentState.doNotDisturb ? 1 : 0) === PersistentState.appliedDnd) {
                root.switchingDnd = true;
                PersistentState.doNotDisturb = PersistentState.savedDnd === 1;
                root.switchingDnd = false;
            }
            PersistentState.savedDnd = -1;
            PersistentState.appliedDnd = -1;
        }
    }

    function syncNightLight(): void {
        if (!HyprSunset.loaded)
            return;

        const want = root.desiredNightLight;
        if (want === "enable") {
            if (!HyprSunset.available)
                return;
            if (RuntimeState.savedNightLight < 0)
                RuntimeState.savedNightLight = HyprSunset.active ? 1 : 0;
            HyprSunset.setTransientEnabled(true);
            RuntimeState.appliedNightLight = 1;
        } else if (want === "disable") {
            if (RuntimeState.savedNightLight < 0)
                RuntimeState.savedNightLight = HyprSunset.active ? 1 : 0;
            HyprSunset.setTransientEnabled(false);
            RuntimeState.appliedNightLight = 0;
        } else if (RuntimeState.savedNightLight >= 0) {
            if ((HyprSunset.active ? 1 : 0) === RuntimeState.appliedNightLight)
                HyprSunset.setTransientEnabled(RuntimeState.savedNightLight === 1);
            RuntimeState.savedNightLight = -1;
            RuntimeState.appliedNightLight = -1;
        }
    }

    onDesiredInhibitIdleChanged: root.syncInhibitIdle()
    onDesiredEnableDndChanged: root.syncEnableDnd()
    onDesiredNightLightChanged: root.syncNightLight()

    Component.onCompleted: {
        if (root.desiredInhibitIdle !== "")
            root.syncInhibitIdle();
        if (root.desiredEnableDnd !== "")
            root.syncEnableDnd();
        if (root.desiredNightLight !== "")
            root.syncNightLight();
    }

    Connections {
        function onAvailableChanged(): void {
            if (HyprSunset.available && root.desiredNightLight !== "")
                root.syncNightLight();
        }

        function onLoadedChanged(): void {
            if (HyprSunset.loaded && root.desiredNightLight !== "")
                root.syncNightLight();
        }

        target: HyprSunset
    }

    Binding { target: Cpu; property: "slowdown"; value: root.pollSlowdown }
    Binding { target: Memory; property: "slowdown"; value: root.pollSlowdown }
    Binding { target: Storage; property: "slowdown"; value: root.pollSlowdown }
    Binding { target: Gpu; property: "slowdown"; value: root.pollSlowdown }
    Binding { target: NetworkUsage; property: "slowdown"; value: root.pollSlowdown }
}
