pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services
import qs.utils
import qs.modules.launcher.services

// NOTE(fork): the dock (issue #66): the launcher's favourite apps, then whatever else has a window
// open, along the bottom edge. Off until turned on in Nexus (see services/DockPrefs.qml).
//
// It steps aside for the launcher, which opens from the same edge, and for a fullscreen window.
// Otherwise it gets out of the way of any window over the space it takes - every window when
// windows are not kept off it, only floating ones when they are - and comes back up while the
// pointer is at the bottom edge below it, or on it.
//
// The window list is the notch's (modules/notch/Wrapper.qml): live geometry read straight off
// Hyprland's socket, which Quickshell's own toplevels can't give on Hyprland 0.57. The notch keeps
// polling it while the dock is on, whether or not the notch itself is
Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property var bar
    required property var notch

    readonly property bool enabled: DockPrefs.enabled
    readonly property bool floating: DockPrefs.style === "floating"
    // Pointer at the edge below the dock, from modules/drawers/Interactions.qml
    property bool edgeHovered
    readonly property bool hovered: root.edgeHovered || hover.hovered

    readonly property real iconSize: 40
    readonly property real gap: root.floating ? Tokens.padding.large : 0
    // The height it has when it is up, which is what windows are checked against and what is kept
    // free in "reserve"
    readonly property real shownHeight: content.implicitHeight + root.gap

    readonly property var hyprMon: root.notch?.hyprMon ?? null
    readonly property int monitorId: root.hyprMon?.id ?? -1
    readonly property string wsAddr: root.hyprMon?.activeWorkspace?.address ?? ""
    readonly property string specialAddr: root.hyprMon?.specialWorkspace?.address ?? ""
    readonly property var clients: root.notch?.clientsKnown ? root.notch.clients : []
    readonly property var wsClients: {
        const ws = root.wsAddr;
        const special = root.specialAddr;
        if (!ws && !special)
            return [];
        return root.clients.filter(c => {
            const addr = c.workspace?.address;
            const onCurrentWs = (ws && addr === ws) || (special && addr === special);
            return onCurrentWs && c.mapped && !c.hidden;
        });
    }
    readonly property bool fullscreen: root.wsClients.some(c => (c.fullscreen ?? 0) > 1)

    // Where the dock is when it is up, in the monitor's own coordinates
    readonly property real coverLeft: (root.bar?.insetLeft ?? 0) + (root.parent ? (root.parent.width - root.width) / 2 : 0)
    // The panel area's bottom edge: the frame's window covers the whole monitor
    readonly property real coverBottom: (root.bar?.insetTop ?? 0) + (root.parent?.height ?? 0)
    readonly property bool covered: {
        const mon = root.hyprMon;
        if (!mon || root.width <= 0)
            return false;
        const left = root.coverLeft;
        const right = left + root.width;
        const top = root.coverBottom - root.shownHeight;
        return root.wsClients.some(o => {
            if (!o.at || !o.size)
                return false;
            const x = o.at[0] - mon.x;
            const y = o.at[1] - mon.y;
            return x < right && x + o.size[0] > left && y < root.coverBottom && y + o.size[1] > top;
        });
    }

    readonly property bool shouldBeActive: root.enabled && root.items.length > 0 && !root.screenState.launcher && !root.fullscreen && (!root.covered || root.hovered)

    // Installed Terminal=true apps keyed by lowercase id, name, and executable name, used to
    // recognize TUI apps running inside a terminal emulator
    readonly property var terminalEntries: {
        if (!root.enabled)
            return null;

        const map = {};
        const add = (key, entry) => {
            const lower = (key ?? "").toLowerCase();
            if (lower && !(lower in map))
                map[lower] = entry;
        };

        const all = [...DesktopEntries.applications.values].sort((a, b) => (a.noDisplay ? 1 : 0) - (b.noDisplay ? 1 : 0));
        for (const entry of all) {
            if (!entry.runInTerminal)
                continue;
            const program = entry.command?.[0] ?? "";
            const base = program.slice(program.lastIndexOf("/") + 1);
            add(entry.id, entry);
            add(entry.name, entry);
            add(base, entry);
        }
        return map;
    }

    // The launcher's favourites, in the order of the patterns that pick them out
    readonly property var pinnedApps: {
        const favourites = GlobalConfig.launcher.favouriteApps;
        if (!root.enabled || favourites.length === 0)
            return [];
        return DesktopEntries.applications.values.filter(a => !a.noDisplay && Strings.testRegexList(favourites, a.id)).map(a => ({
                    app: a,
                    rank: favourites.findIndex(f => Strings.testRegexList([f], a.id))
                })).sort((a, b) => a.rank - b.rank || a.app.name.localeCompare(b.app.name)).map(p => p.app);
    }

    // { key, entry, className, pinned, windows }, pinned apps first, then unpinned apps open only
    // in special workspaces (when DockPrefs.showSpecial is on), then other open apps
    readonly property var items: {
        if (!root.enabled)
            return [];

        const pinned = [];
        const unpinned = [];
        const byKey = {};
        for (const app of root.pinnedApps) {
            const item = {
                key: app.id,
                entry: app,
                className: "",
                pinned: true,
                windows: []
            };
            pinned.push(item);
            byKey[item.key] = item;
        }

        const perMonitor = DockPrefs.perMonitor;
        const showSpecial = DockPrefs.showSpecial;
        const monId = root.monitorId;
        const windows = root.clients.filter(c => {
            if (!c.mapped || c.hidden || !c.class)
                return false;
            const special = root.isSpecialWindow(c);
            if (!special && (c.workspace?.id ?? -1) <= 0)
                return false;
            if (special && !showSpecial)
                return false;
            if (perMonitor && (monId < 0 || c.monitor !== monId))
                return false;
            return true;
        }).sort((a, b) => (a.focusHistoryID ?? 0) - (b.focusHistoryID ?? 0));
        for (const w of windows) {
            const entry = root.resolveEntry(w);
            const key = entry?.id ?? w.class;
            let item = byKey[key];
            if (!item) {
                item = {
                    key,
                    entry,
                    className: w.class,
                    pinned: false,
                    windows: []
                };
                unpinned.push(item);
                byKey[key] = item;
            }
            item.windows.push(w);
        }

        const specialOnly = [];
        const normal = [];
        for (const item of unpinned) {
            if (item.windows.every(w => root.isSpecialWindow(w)))
                specialOnly.push(item);
            else
                normal.push(item);
        }
        specialOnly.sort((a, b) => String(a.windows[0]?.workspace?.name ?? "").localeCompare(String(b.windows[0]?.workspace?.name ?? "")));

        return [...pinned, ...specialOnly, ...normal];
    }
    readonly property var itemsByKey: {
        const map = {};
        for (const item of root.items)
            map[item.key] = item;
        return map;
    }

    property real offsetScale: shouldBeActive ? 0 : 1

    function isSpecialWindow(client: var): bool {
        const ws = client?.workspace;
        if (!ws)
            return false;
        return ws.type === "special" || String(ws.name ?? "").startsWith("special:") || (ws.id ?? 0) < 0;
    }

    function resolveTerminalApp(client: var): var {
        const map = root.terminalEntries;
        if (!map)
            return null;

        for (const rawTitle of [client?.initialTitle ?? "", client?.title ?? ""]) {
            const trimmed = rawTitle.trim();
            if (!trimmed)
                continue;
            const lower = trimmed.toLowerCase();
            if (lower in map)
                return map[lower];

            const head = lower.split(/(?::|\s+[-—–]\s+)/)[0].trim();
            if (head && head in map)
                return map[head];
        }
        return null;
    }

    function resolveEntry(client: var): var {
        const cls = client?.class ?? "";
        const initCls = client?.initialClass ?? "";
        const initTitle = client?.initialTitle ?? "";

        const candidates = [];
        for (const raw of [cls, initCls]) {
            if (!raw)
                continue;
            if (!candidates.includes(raw))
                candidates.push(raw);
            // Strip common wrapper/binary suffixes
            const stripped = raw.replace(/-(app|bin|wrapped)$/i, "");
            if (stripped && stripped !== raw && !candidates.includes(stripped))
                candidates.push(stripped);
        }

        let entry = null;
        for (const candidate of candidates) {
            const found = DesktopEntries.heuristicLookup(candidate);
            if (found) {
                entry = found;
                break;
            }
        }

        if (!entry && initTitle)
            entry = DesktopEntries.heuristicLookup(initTitle) ?? null;

        if (entry && entry.categories?.includes("TerminalEmulator")) {
            const termApp = root.resolveTerminalApp(client);
            if (termApp)
                return termApp;
        }

        return entry;
    }

    function activate(key: string): void {
        const item = root.itemsByKey[key];
        if (!item)
            return;

        if (item.windows.length === 0) {
            if (item.entry) {
                if (root.screen?.name)
                    Hypr.focusMonitor(root.screen.name);
                Apps.launch(item.entry);
            }
            return;
        }

        // Already on this app: on to its next window, so pressing again goes round them all
        const focused = item.windows.findIndex(w => (w.focusHistoryID ?? -1) === 0);
        const next = focused < 0 ? item.windows[0] : item.windows[(focused + 1) % item.windows.length];
        const addr = String(next.address).replace(/^0x/, "");
        if (String(next.workspace?.name ?? "") === "special:minimized") {
            const target = root.hyprMon?.activeWorkspace?.id ?? 1;
            Hypr.dispatch(`hl.dsp.window.move({ workspace = ${target}, follow = true, window = "address:0x${addr}" })`);
            Qt.callLater(() => Hypr.focusWindow(addr));
        } else {
            Hypr.focusWindow(addr);
        }
    }

    function launchNew(key: string): void {
        const item = root.itemsByKey[key];
        if (item?.entry) {
            if (root.screen?.name)
                Hypr.focusMonitor(root.screen.name);
            Apps.launch(item.entry);
        }
    }

    visible: offsetScale < 1
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? parent.height - height + (height + 5) * offsetScale : 0
    implicitWidth: content.implicitWidth
    implicitHeight: root.shownHeight
    opacity: root.floating ? 1 - offsetScale : 1

    Behavior on offsetScale {
        Anim {
            type: root.covered ? Anim.FastSpatial : Anim.DefaultSpatial
        }
    }

    HoverHandler {
        id: hover

        enabled: root.visible
    }

    // The pill's own background when it floats; attached, the frame draws it (see
    // modules/drawers/ContentWindow.qml)
    StyledRect {
        anchors.fill: content
        visible: root.floating
        radius: Tokens.rounding.extraLarge
        color: Colours.tPalette.surface
    }

    Item {
        id: content

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top

        implicitWidth: row.implicitWidth + Tokens.padding.large * 2
        implicitHeight: root.iconSize + Tokens.padding.large * 2

        Row {
            id: row

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            Repeater {
                model: ScriptModel {
                    values: root.items
                    objectProp: "key"
                }

                DockItem {
                    required property var modelData

                    dock: root
                    item: root.itemsByKey[modelData.key] ?? modelData
                    size: root.iconSize
                }
            }
        }
    }
}
