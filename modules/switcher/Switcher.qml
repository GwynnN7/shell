import QtQuick
import Quickshell
import Caelestia.Config
import qs.components.misc
import qs.services

// NOTE(fork): Alt+Tab. A row of windows with a live picture of each; Tab (or Shift+Tab) moves the
// pick for as long as Alt is held, and letting go of Alt switches to it. Enter or a click does too,
// and Escape leaves the focus alone.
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
    // The monitor the switcher is on, empty while it is closed
    property string monitorName
    // Where the pick is, as a place in `windows`
    property int index: 0

    // Every window there is, the last used first. Hyprland's own history orders the ones not used since
    // the shell started, as nothing is noted before the focus first moves
    readonly property var windows: {
        const all = Hypr.toplevels.values.filter(t => !Hypr.isToplevelIgnored(t, GlobalConfig.bar.workspaces.ignoredTags));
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
        root.monitorName = Hypr.focusedMonitor?.name ?? "";
        root.open = true;
        root.index = 0;
        root.step(delta);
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
    }

    function pick(place: int): void {
        root.index = place;
        root.commit();
    }

    function commit(): void {
        if (!root.open)
            return;

        const client = root.chosen;
        root.close();
        if (client?.address)
            Hypr.focusWindow(client.address);
    }

    function cancel(): void {
        root.close();
    }

    function close(): void {
        root.open = false;
        root.monitorName = "";
    }

    Component.onCompleted: root.noteActive()

    Connections {
        function onActiveToplevelChanged(): void {
            if (!root.open)
                root.noteActive();
        }

        target: Hypr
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

        SwitcherWindow {
            required property ShellScreen modelData

            screen: modelData
            switcher: root
        }
    }
}
