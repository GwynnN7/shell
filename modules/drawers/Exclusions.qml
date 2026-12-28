pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.services
import qs.modules.bar as Bar

// Reserve screen edges via Hyprland's per-monitor reserved_area instead of invisible 1x1 PanelWindows
Scope {
    id: root

    required property ShellScreen screen
    required property Bar.BarWrapper bar
    property var dock

    readonly property string screenName: root.screen?.name ?? ""
    readonly property int borderThickness: root.screenName ? GlobalConfig.forScreen(root.screenName).border.thickness : GlobalConfig.border.thickness
    readonly property int leftZone: Math.max(0, Math.round(root.bar.onLeft ? root.bar.exclusiveZone : root.borderThickness))
    readonly property int topZone: Math.max(0, Math.round(root.bar.onTop ? root.bar.exclusiveZone : root.borderThickness))
    readonly property int rightZone: Math.max(0, Math.round(root.bar.onRight ? root.bar.exclusiveZone : root.borderThickness))
    // NOTE(fork): with the dock set to keep windows off it, the space it takes is kept free as well
    readonly property int bottomZone: Math.max(0, Math.round((root.bar.onBottom ? root.bar.exclusiveZone : root.borderThickness) + (DockPrefs.enabled && DockPrefs.windows === "reserve" ? root.dock?.shownHeight ?? 0 : 0)))

    property string lastApplied: ""

    function sendReserved(top: int, bottom: int, left: int, right: int, force: bool): void {
        if (!root.screenName)
            return;

        const key = `${top},${bottom},${left},${right}`;
        if (!force && key === root.lastApplied)
            return;

        root.lastApplied = key;
        Hypr.extras.setReservedArea(root.screenName, top, bottom, left, right);
    }

    function apply(force = false): void {
        root.sendReserved(root.topZone, root.bottomZone, root.leftZone, root.rightZone, force);
    }

    onScreenNameChanged: {
        if (root.screenName)
            applyTimer.restart();
    }
    onLeftZoneChanged: applyTimer.restart()
    onTopZoneChanged: applyTimer.restart()
    onRightZoneChanged: applyTimer.restart()
    onBottomZoneChanged: applyTimer.restart()

    Component.onCompleted: {
        root.apply(true);
        startupReapply.start();
    }

    Component.onDestruction: {
        if (root.screenName)
            Hypr.extras.clearReservedArea(root.screenName);
    }

    Timer {
        id: applyTimer

        interval: 16
        onTriggered: root.apply(false)
    }

    // Re-apply once after startup in case an early config reload or a previous shell exit cleared reserved_area
    Timer {
        id: startupReapply

        interval: 350
        onTriggered: root.apply(true)
    }

    Connections {
        function onConfigReloaded(): void {
            root.apply(true);
        }

        target: Hypr
    }
}
