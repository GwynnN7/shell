pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components.misc
import qs.services

Singleton {
    id: root

    readonly property var toplevels: Hyprland.toplevels
    readonly property var workspaces: Hyprland.workspaces
    readonly property var monitors: Hyprland.monitors

    readonly property HyprlandWorkspace focusedWorkspace: Hyprland.focusedWorkspace
    // NOTE(fork): the name of the workspace really in view, straight from Hyprland's own events.
    // Quickshell's focusedWorkspace can lag behind (on Hyprland 0.57 it misses some switches), and
    // putting the view back on a stale one after a drop recreated a workspace already left
    property string activeWsName: ""
    readonly property string currentWsName: activeWsName || (focusedWorkspace?.name ?? "1")
    readonly property HyprlandMonitor focusedMonitor: Hyprland.focusedMonitor
    readonly property int activeWsNumber: Math.max(0, Number(focusedWorkspace?.address) || 0)
    readonly property HyprlandToplevel activeToplevel: {
        const t = Hyprland.activeToplevel;
        return isSpecialWorkspace(t?.workspace ?? null) || focusedWorkspace?.toplevels.values.length > 0 ? t : null;
    }

    readonly property HyprKeyboard keyboard: extras.devices.keyboards.find(kb => kb.main) ?? null
    readonly property bool capsLock: keyboard?.capsLock ?? false
    readonly property bool numLock: keyboard?.numLock ?? false
    readonly property string defaultKbLayout: keyboard?.layout.split(",")[0] ?? "??"
    readonly property string kbLayoutFull: keyboard?.activeKeymap ?? Tr.trCtx("Unknown", "keyboard layout")
    readonly property string kbLayout: kbMap.get(kbLayoutFull) ?? "??"
    readonly property var kbMap: new Map()

    readonly property alias extras: extras
    readonly property alias options: extras.options
    readonly property alias devices: extras.devices

    readonly property HyprlandWorkspace focusedSpecialWorkspace: specialWorkspaceFor(focusedMonitor)
    property HyprlandWorkspace lastSpecialWorkspace

    // Whether a screen of the shell has no monitor of Hyprland's tracked for it. That happens when a display is plugged in
    // while the shell is running and its add is missed: nothing then knows which workspace the screen is on, so the notch
    // takes the screen for an empty desktop and the bar's workspaces have nothing to click. Reads the monitor list itself
    // (not monitorFor) so it is re-worked out when the list changes
    readonly property bool untrackedScreen: Quickshell.screens.some(s => !Hyprland.monitors.values.some(m => m.name === s.name))
    property int resyncAttempts

    // NOTE(fork): the size each window was last seen at on the workspace in view, by address, as
    // "w,h". A window can only draw itself at a new size while it is on screen: one resized on a
    // workspace out of sight still has the frame it drew at its old size, and Hyprland squashes that
    // into the new one when it is captured. The overview leaves such a window as its icon until it
    // has been in view at that size (see modules/overview/WindowCard.qml)
    property var drawnSizes: ({})

    // NOTE(fork): the last good picture of each window, by address, as an ItemGrabResult. A window on
    // a workspace out of sight that is waiting to draw itself (just moved or resized, or busy) gets
    // no chance to while it is hidden, and Hyprland holds a capture of it until it does - so a card
    // made for it then would have nothing to show. It shows this instead (see WindowCard)
    property var snapshots: ({})

    // A reload drops the gestures, and reloadDynamicConfs can run more than once around
    // one (Hyprland then complains the repeat is shadowed), so register them once per load
    property bool gesturesRegistered

    // NOTE(fork): the key combination each plugin's action asks for, by plugin id. It ends up in a line
    // Hyprland runs, so anything but plain key names is left out
    readonly property var pluginBinds: {
        const binds = {};
        for (const id in Plugins.actions) {
            const keys = Plugins.actions[id].keybind ?? "";
            if (/^\w+( \+ \w+)*$/.test(keys))
                binds[id] = keys;
        }
        return binds;
    }
    property var heldBinds: ({})

    // NOTE(fork): the binds added on the Keybinds page (services/Keybinds.qml), made here so they work
    // whatever the user's Hyprland config looks like. One that names a shell shortcut goes straight
    // to it rather than through a process. A string, so it only changes when they do
    readonly property string customBinds: Keybinds.customBinds.map(b => {
        const shortcut = b.command.match(/^hyprctl dispatch global (caelestia:[\w-]+)$/)?.[1];
        const action = shortcut ? `hl.dsp.global(${luaString(shortcut)})` : `hl.dsp.exec_cmd(${luaString(b.command)})`;
        return `eval pcall(hl.unbind, ${luaString(b.combo)}) hl.bind(${luaString(b.combo)}, ${action})`;
    }).join("\n")

    // NOTE(fork): a window being dragged with Super and the mouse, or the key set for it, so it can be let go over a workspace on the bar
    // (Workspaces.qml, HWorkspaces.qml). Hyprland runs that drag itself: it says nothing of it, and no
    // window or panel gets the pointer until it is over. So a bind of the shell's own on the same keys
    // tells it one began and where it ended (see windowDragConf), and it asks for the pointer in between
    property bool draggingWindow
    // Where the pointer is during one, over all the screens
    property point windowDragPos
    // What starts one: Super and the left button, as the dotfiles have it, and the keys set for moving a
    // window on the Keybinds page. A string, so it only changes when they do
    readonly property string windowDragCombos: [...new Set(["SUPER + mouse:272", ...(Keybinds.entries.find(e => e.id === "kbMoveWindow")?.combos ?? [])])].join("\n")

    signal configReloaded
    // One was let go, with the pointer still at windowDragPos
    signal windowDropped(address: string, floating: bool)

    function dispatch(request: string): void {
        Hyprland.dispatch(request);
    }

    function hasFullscreenWindowOnWs(ws: HyprlandWorkspace): bool {
        return ws?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false;
    }

    function hasFullscreenWindow(mon: HyprlandMonitor): bool {
        const special = specialWorkspaceFor(mon);
        return special ? hasFullscreenWindowOnWs(special) : hasFullscreenWindowOnWs(mon?.activeWorkspace);
    }

    function hasTiledWindowOnWs(ws: HyprlandWorkspace): bool {
        return ws?.toplevels.values.some(t => !isToplevelIgnored(t, GlobalConfig.bar.workspaces.ignoredTags) && !t.lastIpcObject.floating) ?? false;
    }

    function hasTiledWindow(mon: HyprlandMonitor): bool {
        const special = specialWorkspaceFor(mon);
        return special ? hasTiledWindowOnWs(special) : hasTiledWindowOnWs(mon?.activeWorkspace);
    }

    function workspaceByAddress(ws: string): HyprlandWorkspace {
        return ws ? workspaces.values.find(w => w.address === ws) ?? null : null;
    }

    function isSpecialWorkspace(ws: HyprlandWorkspace): bool {
        return ws?.lastIpcObject.type === "special";
    }

    function specialWorkspaceFor(mon: HyprlandMonitor): HyprlandWorkspace {
        return workspaceByAddress(mon?.lastIpcObject.specialWorkspace?.address ?? "");
    }

    // Defensive escaping since Hyprland doesn't perform sanitization
    // A ";" is escaped too, since Hyprland splits a batch of requests on every one
    function luaString(value: string): string {
        return '"' + value.replace(/[\x00-\x1f\\";]/g, c => "\\" + c.charCodeAt(0).toString().padStart(3, "0")) + '"';
    }

    function focusWorkspace(ws: var): void {
        dispatch(`hl.dsp.focus({ workspace = ${luaString(String(ws))} })`);
    }

    // Shows a workspace on a given monitor rather than wherever it already is: with one bar per monitor, a click on a
    // workspace in a bar belongs to that bar's screen. Plain focusWorkspace would send the focus off to whichever monitor
    // holds the workspace, so on the second screen a click on another monitor's workspace seemed to do nothing
    function focusWorkspaceOnMonitor(ws: var, monitorName: string): void {
        dispatch(`hl.dsp.focus({ monitor = ${luaString(monitorName)} })`);
        dispatch(`hl.dsp.focus({ workspace = ${luaString(String(ws))}, on_current_monitor = true })`);
    }

    function focusMonitor(monitorName: string): void {
        dispatch(`hl.dsp.focus({ monitor = ${luaString(monitorName)} })`);
    }

    function toggleSpecial(name: string): void {
        dispatch(`hl.dsp.workspace.toggle_special(${luaString(trimWsName(name))})`);
    }

    // The address as exposed by HyprlandToplevel.address (hex, without the 0x prefix)
    function focusWindow(address: string): void {
        if (!address)
            return;

        dispatch(`hl.dsp.focus({ window = "address:0x${address}" })`);
    }

    // Moves a window to a workspace without following it there
    function moveWindowToWorkspace(address: string, ws: int): void {
        if (!address)
            return;

        dispatch(`hl.dsp.window.move({ workspace = ${ws}, follow = false, window = "address:0x${address}" })`);
    }

    // Where a window let go over a workspace on the bar goes. A floating one was left hanging off the
    // screen by the bar, so it is put in the middle
    function dropWindow(address: string, floating: bool, ws: int): void {
        const current = toplevels.values.find(t => t.address === address)?.workspace;
        if (ws <= 0 || !current || current.id === ws)
            return;

        moveWindowToWorkspace(address, ws);
        if (floating)
            dispatch(`hl.dsp.window.center({ window = "address:0x${address}" })`);
    }

    // Moves a window to a workspace, splitting it in on the given side (l/r/u/d) of whatever it
    // lands next to there, instead of wherever the target workspace's layout heuristic would put
    // it. The "preselect" layoutmsg that does this splits relative to whatever window is
    // currently *focused* on the active workspace - not whichever one the pointer happened to be
    // over, and not even necessarily on the target workspace at all. So this briefly focuses the
    // target workspace, then the specific target window within it (besideAddress, if one was
    // dropped near), issues the preselect and the move, then restores whatever was focused
    // before - all of it invisible as long as something else (the overview, in practice) is
    // covering the screen while this runs
    function moveWindowToWorkspaceSplit(address: string, ws: int, dir: string, besideAddress: string): void {
        if (!address || !dir)
            return;

        const previous = root.currentWsName;
        root.focusWorkspace(ws);
        if (besideAddress)
            root.focusWindow(besideAddress);
        dispatch(`hl.dsp.layout("preselect ${dir}")`);
        root.moveWindowToWorkspace(address, ws);
        root.focusWorkspace(previous);
    }

    // Trades the places of two windows in a workspace's layout
    // NOTE(fork): puts a floating window's top-left corner at (x, y) in the layout's coordinates
    function moveWindowTo(address: string, x: int, y: int): void {
        if (!address)
            return;

        dispatch(`hl.dsp.window.move({ x = ${x}, y = ${y}, window = "address:0x${address}" })`);
    }

    function storeSnapshot(address: string, result: var): void {
        if (!address || !result)
            return;
        const live = new Set(root.toplevels.values.map(t => t.address));
        const next = {};
        for (const key in root.snapshots)
            if (live.has(key))
                next[key] = root.snapshots[key];
        next[address] = result;
        root.snapshots = next;
    }

    function clearSnapshots(): void {
        if (Object.keys(root.snapshots).length > 0)
            root.snapshots = ({});
    }

    function dropWindowCaches(address: string): void {
        if (!address)
            return;
        if (address in root.snapshots) {
            const next = Object.assign({}, root.snapshots);
            delete next[address];
            root.snapshots = next;
        }
        if (address in root.drawnSizes) {
            const next = Object.assign({}, root.drawnSizes);
            delete next[address];
            root.drawnSizes = next;
        }
    }

    function noteDrawnSizes(): void {
        const ws = root.currentWsName;
        if (!ws)
            return;
        let changed = false;
        const next = Object.assign({}, root.drawnSizes);
        for (const t of root.toplevels.values) {
            const size = t.lastIpcObject?.size;
            if (t.workspace?.name !== ws || !size || !t.address)
                continue;
            const key = `${size[0]},${size[1]}`;
            if (next[t.address] !== key) {
                next[t.address] = key;
                changed = true;
            }
        }
        if (changed)
            root.drawnSizes = next;
    }

    // NOTE(fork): puts a window in between the two of a side-by-side (or stacked) pair and evens the
    // three out, the way dropping one into the gap between two reads. Dwindle on its own only halves
    // the window it splits, leaving a half and two quarters; the new window and the one it went in
    // beside already share their half evenly, so it is the pair's outer window that is brought down
    // to a third. Hyprland 0.57's splitratio only takes a change to the current split, not a value
    // to set it to, so the caller works out the change (`ratioDelta`) from how the pair is split now
    function moveWindowBetween(address: string, ws: int, dir: string, besideAddress: string, outerAddress: string, ratioDelta: real): void {
        if (!address || !dir || !besideAddress || !outerAddress)
            return;

        const previous = root.currentWsName;
        root.focusWorkspace(ws);
        root.focusWindow(besideAddress);
        dispatch(`hl.dsp.layout("preselect ${dir}")`);
        root.moveWindowToWorkspace(address, ws);
        if (Math.abs(ratioDelta) > 0.01) {
            root.focusWindow(outerAddress);
            dispatch(`hl.dsp.layout("splitratio ${ratioDelta.toFixed(4)}")`);
        }
        root.focusWorkspace(previous);
    }

    // NOTE(fork): puts a window down a whole side of a workspace - a full-height column on the left
    // or right, or a full-width row along the top or bottom - with everything already there kept as
    // it was beside it. Dwindle can only split one window, and its movetoroot reshuffles the windows
    // it moves past unless the one split hangs straight off the root, so instead the workspace's
    // layout is read back from where its windows are (`windows`: [{ address, x, y, w, h }], tiled
    // ones only), they are taken out, and put back one by one with the new window as the first
    // split. Each split is made with preselect (so, with dwindle:preserve_split, it keeps its
    // direction) and given back its share of the space with splitratio
    function moveWindowToEdge(address: string, ws: int, dir: string, windows: var): void {
        if (!address || !dir || !windows?.length)
            return;

        const across = dir === "l" || dir === "r";
        const first = dir === "l" || dir === "u";
        const rest = root.layoutTree(windows);
        const leaf = { address };
        const tree = {
            across,
            ratio: 1,
            a: first ? leaf : rest,
            b: first ? rest : leaf
        };

        const previous = root.currentWsName;
        for (const w of windows)
            root.stashWindow(w.address);
        root.stashWindow(address);
        root.focusWorkspace(ws);
        root.moveWindowToWorkspace(root.firstLeaf(tree), ws);
        root.placeTree(tree, ws);
        root.focusWorkspace(previous);
    }

    function firstLeaf(node: var): string {
        return node.address ?? root.firstLeaf(node.a);
    }

    // Splits the window already standing for the whole of `node` (its first leaf) into the node's
    // two sides, then each side in turn
    function placeTree(node: var, ws: int): void {
        if (node.address)
            return;
        const other = root.firstLeaf(node.b);
        root.focusWindow(root.firstLeaf(node.a));
        dispatch(`hl.dsp.layout("preselect ${node.across ? "r" : "d"}")`);
        root.moveWindowToWorkspace(other, ws);
        // The split just made is the new window's parent; it starts out even (1)
        if (Math.abs(node.ratio - 1) > 0.02) {
            root.focusWindow(other);
            dispatch(`hl.dsp.layout("splitratio ${(node.ratio - 1).toFixed(4)}")`);
        }
        root.placeTree(node.a, ws);
        root.placeTree(node.b, ws);
    }

    // The dwindle tree a set of tiled windows was laid out by, worked back from where they are: a
    // straight line right across them that no window crosses is a split. Where there is more than
    // one, the first is taken, and the ratio given to it keeps every window the size it was
    function layoutTree(windows: var): var {
        if (windows.length === 1)
            return { address: windows[0].address };

        const left = Math.min(...windows.map(w => w.x));
        const top = Math.min(...windows.map(w => w.y));
        const right = Math.max(...windows.map(w => w.x + w.w));
        const bottom = Math.max(...windows.map(w => w.y + w.h));
        const tolerance = 4;

        // The longer way first, the way dwindle itself would have split it
        const order = right - left >= bottom - top ? [true, false] : [false, true];
        for (const across of order) {
            const start = across ? left : top;
            const end = across ? right : bottom;
            const lo = w => across ? w.x : w.y;
            const hi = w => across ? w.x + w.w : w.y + w.h;
            const cuts = windows.map(hi).filter(c => c < end - tolerance).sort((p, q) => p - q);
            for (const cut of cuts) {
                const a = windows.filter(w => hi(w) <= cut + tolerance);
                const b = windows.filter(w => lo(w) >= cut - tolerance);
                if (a.length === 0 || b.length === 0 || a.length + b.length !== windows.length)
                    continue;
                const bStart = Math.min(...b.map(lo));
                // Its share of the space, the gap between counted half to each side
                const share = ((cut + bStart) / 2 - start) / Math.max(1, end - start);
                return {
                    across,
                    ratio: 2 * share,
                    a: root.layoutTree(a),
                    b: root.layoutTree(b)
                };
            }
        }

        // Not a layout dwindle could have made (it never is): side by side in order, evenly
        const sorted = windows.slice().sort((p, q) => p.x - q.x || p.y - q.y);
        return {
            across: true,
            ratio: 2 / sorted.length,
            a: { address: sorted[0].address },
            b: root.layoutTree(sorted.slice(1))
        };
    }

    // NOTE(fork): takes a window out of its workspace for a moment, so it can be put back into
    // the layout somewhere else (see moveWindowToWorkspaceSplit): moving a window to the workspace
    // it is already on does nothing at all. A named workspace rather than a special one: Hyprland
    // 0.57 takes the move to a special workspace and quietly does nothing
    function stashWindow(address: string): void {
        if (!address)
            return;

        dispatch(`hl.dsp.window.move({ workspace = ${luaString("name:caelestia-drag")}, follow = false, window = "address:0x${address}" })`);
    }

    function swapWindows(address: string, other: string): void {
        if (!address || !other)
            return;

        dispatch(`hl.dsp.window.swap({ window = "address:0x${address}", target = "address:0x${other}" })`);
    }

    function cycleSpecialWorkspace(direction: string): void {
        const openSpecials = workspaces.values.filter(w => isSpecialWorkspace(w) && w.lastIpcObject.windows > 0);

        if (openSpecials.length === 0)
            return;

        const activeSpecial = focusedSpecialWorkspace?.address;

        if (!activeSpecial) {
            if (lastSpecialWorkspace && lastSpecialWorkspace.lastIpcObject.windows > 0) {
                focusWorkspace(lastSpecialWorkspace.name);
                return;
            }

            focusWorkspace(openSpecials[0].name);
            return;
        }

        const currentIndex = openSpecials.findIndex(w => w.address === activeSpecial);
        let nextIndex = 0;

        if (currentIndex !== -1) {
            if (direction === "next")
                nextIndex = (currentIndex + 1) % openSpecials.length;
            else
                nextIndex = (currentIndex - 1 + openSpecials.length) % openSpecials.length;
        }

        focusWorkspace(openSpecials[nextIndex].name);
    }

    function monitorFor(screen: ShellScreen): HyprlandMonitor {
        return Hyprland.monitorFor(screen);
    }

    function trimWsName(name: string): string {
        return name.startsWith("special:") ? name.slice("special:".length) : name;
    }

    function toplevelsForWs(ws: string, ignoredTags = []): list<HyprlandToplevel> {
        return ws ? toplevels.values.filter(t => t.workspace?.address === ws && !isToplevelIgnored(t, ignoredTags)) : [];
    }

    function isToplevelIgnored(toplevel: HyprlandToplevel, ignoredTags = []): bool {
        const ipc = toplevel?.lastIpcObject;
        if (!ipc?.class || !ipc.mapped)
            return true;

        return ipc.tags?.some(tag => ignoredTags.includes(tag.replace(/\*$/, ""))) ?? false;
    }

    // Trackpad gestures, registered here so they work without anyone editing their
    // Hyprland config. Lua only: the shell has no known-good keyword form for these
    function gestureConf(fingers: int, direction: string, shortcut: string): string {
        return `eval hl.gesture({ fingers = ${fingers}, direction = "${direction}", action = function() hl.dispatch(hl.dsp.global("caelestia:${shortcut}")) end })`;
    }

    // The binds that report a window drag. They go beside the drag's own binds rather than in their place,
    // and take nothing from them, from a click or from typing. The one for the button or key coming up is
    // made as it goes down: one there already would be held back by the longer combination, and it has to
    // work with Super let go first. A press with no window under the pointer, on the desktop or the bar, is
    // not a drag.
    // No ";" in here, as Hyprland splits a batch on them
    function windowDragConf(): string {
        const passive = "non_consuming = true, transparent = true";
        const binds = windowDragCombos.split("\n").map(combo => {
            const key = combo.split("+").pop().trim();
            return key ? `table.insert(caelestia_drags, hl.bind(${luaString(combo)}, function() caelestia_drag(${luaString(key)}) end, { ${passive} }))` : "";
        });
        return `eval for _, b in ipairs(caelestia_drags or {}) do pcall(function() b:remove() end) end
            caelestia_drags = {}
            function caelestia_drag(key)
                if caelestia_drop then pcall(function() caelestia_drop:remove() end) end
                local w, c = hl.get_active_window(), hl.get_cursor_pos()
                if not w or not c or c.x < w.at.x or c.y < w.at.y or c.x > w.at.x + w.size.x or c.y > w.at.y + w.size.y then return end
                local address, held = w.address, true
                hl.dispatch(hl.dsp.event("caelestia:drag"))
                caelestia_drop = hl.bind(key, function()
                    if not held then return end
                    held = false
                    local d, p = hl.get_window("address:" .. address), hl.get_cursor_pos()
                    hl.dispatch(hl.dsp.event(string.format("caelestia:drop,%s,%s,%d,%d", address, tostring(d and d.floating), math.floor(p.x), math.floor(p.y))))
                end, { release = true, ignore_mods = true, ${passive} })
            end
            ${binds.join("\n")}`;
    }

    function reloadDynamicConfs(): void {
        // hl.bind adds rather than replaces, and this runs on every reload, so unbind first
        // or each run stacks another copy of the same bind.
        // NOTE(fork): the two statements are separated by a space, not a ";": batchMessage joins its
        // requests with ";" and Hyprland splits the batch on every one, so a ";" in here cut the
        // request in two and the bind half arrived as a bare (invalid) command. The lock-key binds
        // were never made, so the shell never heard Caps Lock or Num Lock change. transparent and
        // submap_universal come from upstream (#2425): the release isn't taken for shadowing, and the
        // binds work in every submap
        const confs = ["Caps_Lock", "Num_Lock", "code:66"].map(key => `eval pcall(hl.unbind, "${key}") hl.bind("${key}", hl.dsp.global("caelestia:refreshDevices"), { locked = true, non_consuming = true, ignore_mods = true, release = true, transparent = true, submap_universal = true })`);
        // NOTE(fork): Alt+Tab opens the shell's own window switcher (modules/switcher), with a live
        // picture of each window, rather than Hyprland's bare cycle. Bound here instead of in
        // variables.lua so it works whatever the user's config says: the old bind is taken off
        // first, since hl.bind only ever adds another one
        confs.push(`eval pcall(hl.unbind, "ALT + Tab") hl.bind("ALT + Tab", hl.dsp.global("caelestia:windowSwitcher"))`);
        // Hyprland only finds a bind to take off with its modifiers in the order they were written, and the
        // dotfiles have Shift first
        confs.push(`eval pcall(hl.unbind, "SHIFT + ALT + Tab") pcall(hl.unbind, "ALT + SHIFT + Tab") hl.bind("ALT + SHIFT + Tab", hl.dsp.global("caelestia:windowSwitcherPrev"))`);
        // Letting go of Alt is what switches to the pick, whatever else is held at the time
        for (const key of ["Alt_L", "Alt_R"])
            confs.push(`eval pcall(hl.unbind, "${key}") hl.bind("${key}", hl.dsp.global("caelestia:windowSwitcherRelease"), { non_consuming = true, ignore_mods = true, release = true, transparent = true })`);
        // NOTE(fork): Super+. opens the launcher's emoji picker (modules/launcher/EmojiPicker.qml),
        // in place of the dotfiles' bind to the CLI's fuzzel one, so it is there without them
        confs.push(`eval pcall(hl.unbind, "SUPER + Period") hl.bind("SUPER + Period", hl.dsp.global("caelestia:emoji"))`);
        // NOTE(fork): Super+Shift+Z opens the last closed window again (services/ClosedWindows.qml)
        confs.push(`eval pcall(hl.unbind, "SUPER + SHIFT + Z") hl.bind("SUPER + SHIFT + Z", hl.dsp.global("caelestia:reopenWindow"))`);
        // NOTE(fork): the keybinds plugins ask for. Only there while the plugin is installed (see
        // onPluginBindsChanged below). The old bind goes first, as above
        for (const id in pluginBinds)
            confs.push(`eval pcall(hl.unbind, "${pluginBinds[id]}") hl.bind("${pluginBinds[id]}", hl.dsp.global("caelestia:plugin-${id}"))`);
        confs.push(windowDragConf());
        // Last, so a bind the user made wins over any of the above on the same keys
        if (customBinds)
            confs.push(...customBinds.split("\n"));
        if (!gesturesRegistered) {
            gesturesRegistered = true;

            if (GlobalConfig.notifPopout.gestures) {
                const fingers = GlobalConfig.notifPopout.gestureFingers;
                // Left opens the popout, or moves it between its tabs once it is open;
                // right closes it whichever tab it is showing
                confs.push(gestureConf(fingers, "left", "notifPopoutOpenOrNextTab"), gestureConf(fingers, "right", "notifPopoutClose"));
            }

            if (GlobalConfig.overview.gestures) {
                const fingers = GlobalConfig.overview.gestureFingers;
                confs.push(gestureConf(fingers, "up", "overviewOpen"), gestureConf(fingers, "down", "overviewClose"));
            }
        }
        extras.batchMessage(confs);
    }

    // NOTE(fork): a Hyprland reload while the shell is still starting (its colours being written sets one
    // off) takes the binds above with it, and its event can come before anything is listening for it.
    // The lock-key bind is only ever the shell's, so without it there was a reload nobody heard
    function checkDynamicConfs(): void {
        extras.batchRequest(["j/binds"], binds => {
            // A list from C++, which is not an Array to JS; a reply that made no sense comes as a string
            if (typeof binds !== "object" || Array.from(binds).some(b => b.key === "Caps_Lock"))
                return;
            root.configReloaded();
            root.gesturesRegistered = false;
            root.reloadDynamicConfs();
        });
    }

    onFocusedSpecialWorkspaceChanged: {
        if (focusedSpecialWorkspace)
            lastSpecialWorkspace = focusedSpecialWorkspace;
    }
    onUntrackedScreenChanged: resyncAttempts = 0
    // NOTE(fork): installing or removing a plugin takes its combination or gives it back without a
    // Hyprland reload
    onPluginBindsChanged: {
        const gone = Object.values(heldBinds).filter(keys => !Object.values(pluginBinds).includes(keys));
        if (gone.length > 0)
            extras.batchMessage(gone.map(keys => `eval pcall(hl.unbind, "${keys}")`));
        if (Object.keys(pluginBinds).some(id => heldBinds[id] !== pluginBinds[id]))
            reloadDynamicConfs();
        heldBinds = pluginBinds;
    }
    // One taken away needs no undoing here: the page reloads Hyprland, which starts from its config
    onCustomBindsChanged: {
        if (customBinds)
            reloadDynamicConfs();
    }
    onWindowDragCombosChanged: extras.batchMessage([windowDragConf()])
    Component.onCompleted: reloadDynamicConfs()

    Timer {
        interval: 33
        repeat: true
        running: root.draggingWindow
        onTriggered: extras.batchRequest(["j/cursorpos"], pos => {
            if (root.draggingWindow && typeof pos === "object")
                root.windowDragPos = Qt.point(pos.x, pos.y);
        })
    }

    Timer {
        property int checks

        interval: 3000
        repeat: true
        running: checks < 4
        onTriggered: {
            checks++;
            root.checkDynamicConfs();
        }
    }

    Timer {
        interval: 800
        repeat: true
        running: root.untrackedScreen && root.resyncAttempts < 15
        onTriggered: {
            root.resyncAttempts++;
            Hyprland.refreshMonitors();
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
        }
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            // workspace>>NAME, focusedmon>>MONITOR,NAME
            if (n === "workspace")
                root.activeWsName = event.data;
            else if (n === "focusedmon")
                root.activeWsName = event.data.slice(event.data.indexOf(",") + 1);
            if (n.endsWith("v2"))
                return;

            if (n === "custom") {
                const drop = /^caelestia:drop,(?:0x)?([0-9a-f]+),(\w+),(-?\d+),(-?\d+)$/.exec(event.data);
                if (event.data === "caelestia:drag") {
                    // Nowhere, so the first place it is at always counts as a move
                    root.windowDragPos = Qt.point(-1e6, -1e6);
                    root.draggingWindow = true;
                } else if (drop) {
                    root.windowDragPos = Qt.point(Number(drop[3]), Number(drop[4]));
                    root.windowDropped(drop[1], drop[2] === "true");
                    root.draggingWindow = false;
                }
            } else if (n === "configreloaded") {
                root.draggingWindow = false;
                root.configReloaded();
                root.gesturesRegistered = false;
                root.reloadDynamicConfs();
            } else if (["workspace", "moveworkspace", "activespecial", "focusedmon"].includes(n)) {
                Hyprland.refreshWorkspaces();
                Hyprland.refreshMonitors();
            } else if (["openwindow", "closewindow", "movewindow"].includes(n)) {
                if (n === "closewindow")
                    root.dropWindowCaches(event.data);
                Hyprland.refreshToplevels();
                Hyprland.refreshWorkspaces();
            } else if (n.includes("mon")) {
                // A screen coming or going moves workspaces and windows about as well as adding a monitor
                Hyprland.refreshMonitors();
                Hyprland.refreshWorkspaces();
                Hyprland.refreshToplevels();
            } else if (n.includes("workspace")) {
                Hyprland.refreshWorkspaces();
            } else if (n === "fullscreen") {
                Hyprland.refreshToplevels();
                Hyprland.refreshWorkspaces();
            } else if (n.includes("window") || n.includes("group") || ["pin", "changefloatingmode", "minimize"].includes(n)) {
                Hyprland.refreshToplevels();
            }
        }

        target: Hyprland
    }

    Process {
        running: true
        command: ["hyprctl", "activeworkspace", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (!root.activeWsName)
                        root.activeWsName = JSON.parse(text).name ?? "";
                } catch (e) {}
            }
        }
    }

    FileView {
        id: kbLayoutFile

        path: Quickshell.env("CAELESTIA_XKB_RULES_PATH") || "/usr/share/X11/xkb/rules/base.lst"
        onLoaded: {
            const layoutMatch = text().match(/! layout\n([\s\S]*?)\n\n/);
            if (layoutMatch) {
                const lines = layoutMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-z]{2,})\s+([a-zA-Z() ]+)$/);
                    if (match)
                        root.kbMap.set(match[2], match[1]);
                }
            }

            const variantMatch = text().match(/! variant\n([\s\S]*?)\n\n/);
            if (variantMatch) {
                const lines = variantMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-zA-Z0-9_-]+)\s+([a-z]{2,}): (.+)$/);
                    if (match)
                        root.kbMap.set(match[3], match[2]);
                }
            }
        }
    }

    InternalIpc.Handler {
        function refreshDevices(): void {
            extras.refreshDevices();
        }

        function cycleSpecialWorkspace(direction: string): void {
            root.cycleSpecialWorkspace(direction);
        }

        function listSpecialWorkspaces(): string {
            return root.workspaces.values.filter(w => root.isSpecialWorkspace(w) && w.lastIpcObject.windows > 0).map(w => w.name).join("\n");
        }

        target: "hypr"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "refreshDevices"
        description: "Reload devices"
        onPressed: extras.refreshDevices()
        onReleased: extras.refreshDevices()
    }

    HyprExtras {
        id: extras
    }
}
