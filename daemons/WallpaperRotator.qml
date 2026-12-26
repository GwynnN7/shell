import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.services

// NOTE(fork): switches to a random wallpaper when the shell starts and, while cycling is on, on a
// timer. Both are off by default and are set from Nexus -> Wallpaper & style -> Wallpapers. This is
// the same random pick the Random button uses, so the colour scheme follows it when the smart scheme
// is on.
Scope {
    id: root

    // The pick at start-up waits for the wallpaper folder to have been read
    property bool startPending

    function rotate(): void {
        // The wallpaper is hidden, so a switch would recolour the shell with nothing to show for it
        if (!GlobalConfig.background.wallpaperEnabled)
            return;

        // With per-screen wallpapers on, a rotation is for the screen in view, so the other screens
        // keep what they have
        WallpaperSelection.setRandom(Hypr.focusedMonitor?.name ?? "");
    }

    function tryStart(): void {
        if (!root.startPending || Wallpapers.model.loading || Wallpapers.model.entries.length === 0)
            return;
        root.startPending = false;
        root.rotate();
    }

    Component.onCompleted: {
        root.startPending = GlobalConfig.background.randomWallpaperOnStart;
        root.tryStart();
    }

    Connections {
        function onLoadingChanged(): void {
            root.tryStart();
        }

        function onEntriesChanged(): void {
            root.tryStart();
        }

        target: Wallpapers.model
        enabled: root.startPending
    }

    Timer {
        // A zero interval would switch wallpapers as fast as they can load
        interval: Math.max(1000, GlobalConfig.background.wallpaperCycleInterval)
        running: GlobalConfig.background.wallpaperCycle && GlobalConfig.background.wallpaperEnabled && !PowerSaving.pauseWallpaper
        repeat: true

        // A new interval counts from where it was set, instead of keeping the old deadline
        onIntervalChanged: if (running) restart()
        onTriggered: root.rotate()
    }
}
