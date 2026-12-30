pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.services
import qs.modules.launcher.services

// NOTE(fork): the windows closed lately, newest first, and opening one again where it was. It is the app
// that is opened again, not what was in it: that is up to the app. Kept in memory only, so what was
// open is never written anywhere
Singleton {
    id: root

    readonly property int maxWindows: Math.max(0, GlobalConfig.launcher.maxClosedWindows)
    // How long a reopened app has to show its window before it is no longer waited for
    readonly property int openTimeout: 30000

    // { id, entry, name, title, class, workspace, floating, x, y, width, height }
    property var windows: []
    // The ones opened again whose window is yet to show up, each with when to give up on it
    property var pending: []
    // The toasts still up that offer a window back, by its id
    readonly property var toasts: ({})
    property int lastId

    // Hyprland has already forgotten a window by the time its closewindow event gets here, so its Lua
    // side is asked to send along where the window was. A dialog closes like any other window and nothing
    // says it is one, so a floating window with a bigger one of the same process behind it is taken for one.
    // A title can have tabs and line breaks of its own, which would be taken for the ends of these.
    // No ";" in here, see Hypr.reloadDynamicConfs
    readonly property string hook: `
        if caelestia_closed_windows then caelestia_closed_windows:remove() end
        caelestia_closed_windows = hl.on("window.close", function(w)
            if w.floating then
                for _, o in ipairs(hl.get_windows()) do
                    if o.pid == w.pid and o.address ~= w.address and o.size.x > w.size.x and o.size.y > w.size.y then return end
                end
            end
            local function clean(s) return (string.gsub(s or "", "%c", " ")) end
            hl.dispatch(hl.dsp.event(table.concat({
                "caelestia-closed", w.floating and "1" or "0", w.at.x, w.at.y, w.size.x, w.size.y,
                clean(w.workspace and w.workspace.addressable_name), clean(w.initial_class), clean(w.initial_title), clean(w.title)
            }, "\\t")))
        end)`.replace(/\s*\n\s*/g, " ").trim()

    function installHook(): void {
        Hypr.extras.message(`eval ${root.hook}`);
    }

    // The app a window belongs to. One running in a terminal has the terminal's class, but the launcher
    // starts it with its own id as the title
    function entryFor(windowClass: string, title: string): DesktopEntry {
        const entry = windowClass ? DesktopEntries.heuristicLookup(windowClass) : null;
        if (entry?.categories.includes("TerminalEmulator")) {
            const hosted = title ? DesktopEntries.heuristicLookup(title) : null;
            if (hosted?.runInTerminal)
                return hosted;
        }
        return entry;
    }

    function remember(data: string): void {
        const [, floating, x, y, width, height, workspace, windowClass, initialTitle, ...title] = data.split("\t");
        const entry = root.entryFor(windowClass, initialTitle);
        // Without an app there is nothing to open again
        if (!entry)
            return;

        const closed = {
            id: ++root.lastId,
            entry,
            name: entry.name,
            title: title.join(" "),
            class: windowClass,
            workspace,
            floating: floating === "1",
            x: Math.round(Number(x)),
            y: Math.round(Number(y)),
            width: Math.round(Number(width)),
            height: Math.round(Number(height))
        };
        root.windows = [closed, ...root.windows].slice(0, root.maxWindows);
        root.offerUndo(closed);
    }

    // Says a window was closed, with a button to have it back
    function offerUndo(closed: var): void {
        if (!GlobalConfig.utilities.toasts.windowClosed || !root.windows.includes(closed))
            return;

        // Toasts take markup in their message, and a title can be anything a web page likes
        const title = closed.title.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        // TRANSLATORS: %1 = an app's name
        const toast = Toaster.toast(Tr.tr("%1 was closed").arg(closed.name), title, "history", Toast.Info, 3000, Tr.trCtx("Undo", "button"));
        toast.activated.connect(() => root.reopen(closed));
        toast.closedChanged.connect(() => delete root.toasts[closed.id]);
        root.toasts[closed.id] = toast;
    }

    function search(text: string): var {
        const query = text.trim().toLowerCase();
        return root.windows.filter(w => w.name.toLowerCase().includes(query) || w.title.toLowerCase().includes(query));
    }

    function reopen(closed: var): void {
        // Already opened again some other way
        if (!root.windows.includes(closed))
            return;

        root.toasts[closed.id]?.close();
        root.windows = root.windows.filter(w => w !== closed);
        root.pending = [...root.pending.filter(p => p.until > Date.now()),
            {
                closed,
                until: Date.now() + root.openTimeout
            }
        ];

        // Gone to first, so the window opens there on its own and is there to be seen. Not when it is in view
        // already: with binds:workspace_back_and_forth that would leave it for the one before
        if (closed.workspace && (Hypr.focusedSpecialWorkspace || closed.workspace.replace(/^name:/, "") !== Hypr.currentWsName))
            Hypr.focusWorkspace(closed.workspace);
        Apps.launch(closed.entry);
    }

    function reopenLast(): void {
        if (root.windows.length > 0)
            root.reopen(root.windows[0]);
        else
            Toaster.toast(Tr.tr("Nothing to reopen"), Tr.tr("No windows have been closed lately"), "history");
    }

    // Puts a window that just opened where the one it stands in for was, if it is one
    function place(address: string, workspace: string, windowClass: string): void {
        const match = root.pending.find(p => p.until > Date.now() && p.closed.class === windowClass);
        if (!match)
            return;

        root.pending = root.pending.filter(p => p !== match);

        const closed = match.closed;
        const target = `window = "address:0x${address}"`;
        // An app that was slow to open may have been left for another workspace by now
        if (closed.workspace && workspace !== closed.workspace.replace(/^name:/, ""))
            Hypr.dispatch(`hl.dsp.window.move({ workspace = ${Hypr.luaString(closed.workspace)}, follow = false, ${target} })`);
        if (closed.floating) {
            Hypr.dispatch(`hl.dsp.window.float({ action = "on", ${target} })`);
            Hypr.dispatch(`hl.dsp.window.resize({ x = ${closed.width}, y = ${closed.height}, ${target} })`);
            Hypr.moveWindowTo(address, closed.x, closed.y);
        }
    }

    // Turned down, it forgets the oldest right away rather than when the next one is closed
    onMaxWindowsChanged: root.windows = root.windows.slice(0, root.maxWindows)
    Component.onCompleted: {
        // The apps are only read once something asks for them, which would be too late for the first window
        DesktopEntries.applications;
        root.installHook();
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "custom" && event.data.startsWith("caelestia-closed\t")) {
                root.remember(event.data);
            } else if (event.name === "openwindow" && root.pending.length > 0) {
                // ADDRESS,WORKSPACE,CLASS,TITLE
                const [address, workspace, windowClass] = event.data.split(",");
                root.place(address, workspace, windowClass);
            }
        }

        target: Hyprland
    }

    Connections {
        // A reload starts Hyprland's Lua over, without the hook
        function onConfigReloaded(): void {
            root.installHook();
        }

        target: Hypr
    }
}
