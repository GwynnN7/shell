pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.misc
import qs.services

// NOTE(fork): Alt+Tab. Opens the workspace overview with the picked window lit up in it; Tab (or
// Shift+Tab) moves the pick for as long as Alt is held, and letting go of Alt switches to it. Enter
// or a click does too, and Escape leaves the focus alone. With the overview turned off, a row of
// windows with a live picture of each stands in for it (SwitcherWindow.qml). With the quick mode on
// nothing is shown at all: each Tab focuses the next window there and then.
//
// The keybinds themselves are made in services/Hypr.qml, so it works without editing the Hyprland
// config. The release of Alt is one of them rather than a key the window listens for: a quick tap
// is over before the window has the keyboard.
Scope {
    id: root

    // Addresses of the windows that were focused last, most recent first, so the first step of
    // the cycle lands on the window used before this one
    property var recent: []
    property bool open
    // Whether this round goes from window to window directly, with nothing shown
    property bool quick
    // The screen whose overview is showing the pick, or null while the row of windows is
    property ScreenState overviewState: null
    // The monitor the row of windows is on, empty while it is closed or the overview is used
    property string monitorName
    // Where the pick is, as a place in `windows`
    property int index: 0

    // Every window there is, the last used first. Hyprland's own history orders the ones not used since
    // the shell started, as nothing is noted before the focus first moves
    readonly property var windows: {
        // The overview has no tile for a special workspace, so there would be nothing to light up
        const all = Hypr.toplevels.values.filter(t => !Hypr.isToplevelIgnored(t, GlobalConfig.bar.workspaces.ignoredTags) && (!root.overviewState || (t.workspace?.id ?? -1) > 0));
        all.sort((a, b) => (a.lastIpcObject?.focusHistoryID ?? 999) - (b.lastIpcObject?.focusHistoryID ?? 999));
        const left = new Map(all.map(t => [t.address, t]));
        const ordered = [];

        for (const address of root.recent) {
            const client = left.get(address);
            if (client) {
                ordered.push(client);
                left.delete(address);
            }
        }

        for (const client of left.values())
            ordered.push(client);

        return ordered;
    }

    readonly property var chosen: root.windows[Math.max(0, Math.min(root.windows.length - 1, root.index))] ?? null

    function noteActive(): void {
        const address = Hypr.activeToplevel?.address ?? "";
        if (address === "")
            return;

        root.recent = [address, ...root.recent.filter(a => a !== address)].slice(0, 32);
    }

    // Opens the switcher on the focused monitor and takes the first step of the cycle at once, so
    // a single press and let go goes to the window used before this one
    function begin(delta: int): void {
        root.noteActive();
        const monitor = Hypr.focusedMonitor;
        root.quick = GlobalConfig.overview.quickSwitch;
        root.overviewState = !root.quick && GlobalConfig.forScreen(monitor?.name ?? "").overview.enabled ? ShellState.forActive() : null;
        root.monitorName = root.quick || root.overviewState ? "" : monitor?.name ?? "";
        root.open = true;
        // From the focused window, or from just before the first where that one is not listed or there
        // is none. Which one it is is not known until the focus first moves after the shell starts, so
        // until then the last used one counts if it is on the workspace in view
        const first = root.windows[0];
        const active = Hypr.activeToplevel?.address ?? "";
        const listed = active !== "" ? first?.address === active : first?.workspace?.id === monitor?.activeWorkspace?.id;
        root.index = listed || delta < 0 ? 0 : -1;
        // Every step moves the focus, and Hyprland's history with it, so the order is pinned first
        if (root.quick)
            root.recent = root.windows.map(t => t.address);
        root.step(delta);
        if (root.overviewState)
            showTimer.restart();
    }

    function step(delta: int): void {
        if (!root.open) {
            root.begin(delta);
            return;
        }

        const count = root.windows.length;
        if (count === 0)
            return;

        root.index = ((root.index + delta) % count + count) % count;
        if (root.quick)
            Hypr.focusWindow(root.chosen?.address ?? "");
    }

    function pick(place: int): void {
        root.index = place;
        root.commit();
    }

    function commit(): void {
        if (!root.open)
            return;

        const client = root.chosen;
        const quick = root.quick;
        root.close();
        if (!client?.address)
            return;

        // The quick mode has focused it already, and only has the order left to bring up to date
        if (quick)
            root.recent = [client.address, ...root.recent.filter(a => a !== client.address)].slice(0, 32);
        else
            Hypr.focusWindow(client.address);
    }

    function cancel(): void {
        root.close();
    }

    function close(): void {
        const state = root.overviewState;
        showTimer.stop();
        root.open = false;
        root.quick = false;
        root.monitorName = "";
        root.overviewState = null;
        if (state) {
            state.switchPick = "";
            state.overview = false;
        }
    }

    function showPick(): void {
        if (root.open && root.overviewState && !showTimer.running)
            root.overviewState.switchPick = root.chosen?.address ?? "";
    }

    onChosenChanged: root.showPick()

    Component.onCompleted: root.noteActive()

    Connections {
        function onActiveToplevelChanged(): void {
            if (!root.open)
                root.noteActive();
        }

        target: Hypr
    }

    // A quick tap only means the last window, so the overview is not opened just to be shut again
    Timer {
        id: showTimer

        interval: 120
        onTriggered: {
            root.showPick();
            if (root.overviewState)
                root.overviewState.overview = true;
        }
    }

    Connections {
        // Closed by anything else (Escape, a click, a swipe): that is the end of the switching too
        function onOverviewChanged(): void {
            if (!root.overviewState?.overview && !showTimer.running)
                root.close();
        }

        function onSwitchPointed(address: string): void {
            const place = root.windows.findIndex(t => t.address === address);
            if (place >= 0)
                root.index = place;
        }

        function onSwitchStepped(delta: int): void {
            root.step(delta);
        }

        function onSwitchAccepted(): void {
            root.commit();
        }

        target: root.overviewState
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "windowSwitcher"
        description: "Next window"
        onPressed: root.step(1)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "windowSwitcherPrev"
        description: "Previous window"
        onPressed: root.step(-1)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "windowSwitcherRelease"
        description: "Switch to the picked window"
        onPressed: root.commit()
        onReleased: root.commit()
    }

    Variants {
        model: Screens.screens

        Scope {
            id: scope

            required property ShellScreen modelData
            readonly property bool open: root.open && (Hypr.monitorFor(modelData)?.name ?? "") === root.monitorName
            property bool windowActive: open

            onOpenChanged: {
                if (open)
                    windowActive = true;
            }

            LazyLoader {
                active: scope.windowActive

                SwitcherWindow {
                    screen: scope.modelData
                    switcher: root
                    onCloseAnimationFinished: {
                        if (!scope.open)
                            scope.windowActive = false;
                    }
                }
            }
        }
    }
}
