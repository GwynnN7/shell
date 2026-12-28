pragma Singleton

import "../utils/windowRules.js" as Rules
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.services
import qs.utils

// NOTE(fork): how each app's windows open - floating, where, how big, on which workspace - for the
// Window rules page in Nexus. The rules are written into ~/.config/caelestia/hypr-user.lua, which
// hyprland.lua requires last, so they win over the dots' own rules and are there from login,
// before the shell is. Hyprland is reloaded so a change counts for the next window opened.
Singleton {
    id: root

    readonly property string configPath: `${Paths.config}/hypr-user.lua`

    property string savedText
    property bool loaded
    // See defaults() in utils/windowRules.js for what a rule holds
    property var rules: []
    // The rules the Hyprland config comes with, only to be shown. See fromConfig() in utils/windowRules.js
    property var configRules: []

    // The apps with a window open now, one entry per class: { class, title }
    readonly property var openApps: {
        const seen = {};
        for (const t of Hypr.toplevels.values) {
            const cls = t.lastIpcObject?.class ?? "";
            if (cls && cls !== "org.quickshell" && !seen[cls])
                seen[cls] = {
                    class: cls,
                    title: t.title
                };
        }
        return Object.values(seen).sort((a, b) => a.class.localeCompare(b.class));
    }

    // Special workspaces there are keybinds for, and any other in use
    readonly property list<string> specialNames: {
        const names = new Set(["special", "communication", "music", "sysmon", "todo"]);
        for (const ws of Hypr.workspaces.values)
            if (ws.name.startsWith("special:"))
                names.add(ws.name.slice(8));
        for (const rule of root.rules)
            if (rule.workspace.startsWith("special:"))
                names.add(rule.workspace.slice(8));
        return [...names];
    }

    function find(id: string): var {
        return root.rules.find(r => r.id === id) ?? null;
    }

    function matches(rule: var): bool {
        return Rules.matches(rule);
    }

    // Whether a rule makes any difference to the windows it matches
    function doesAnything(rule: var): bool {
        return Rules.effects(rule).length > 0;
    }

    // The id of the new rule
    function add(name: string, windowClass: string): string {
        const id = Rules.nextId(root.rules);
        root.rules = [...root.rules, Object.assign(Rules.defaults(), {
                id,
                name,
                class: windowClass
            })];
        commitTimer.restart();
        return id;
    }

    function set(id: string, fields: var): void {
        const rule = root.find(id);
        if (!rule || Object.keys(fields).every(k => rule[k] === fields[k]))
            return;
        root.rules = root.rules.map(r => r.id === id ? Object.assign({}, r, fields) : r);
        commitTimer.restart();
    }

    function remove(id: string): void {
        root.rules = root.rules.filter(r => r.id !== id);
        commitTimer.restart();
    }

    // Has Hyprland go over its config's rules again. Nothing says when they change, so whatever shows
    // them asks
    function refreshConfigRules(): void {
        if (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE"))
            configProc.running = true;
    }

    // The open window a rule is about, or null
    function windowFor(rule: var): HyprlandToplevel {
        if (!rule?.class)
            return null;
        const cls = rule.class.trim().toLowerCase();
        const title = rule.title.trim().toLowerCase();
        return Hypr.toplevels.values.find(t => (t.lastIpcObject?.class ?? "").toLowerCase() === cls && t.title.toLowerCase().includes(title)) ?? null;
    }

    // Floats the app where its window is right now, at the size it has
    function copyWindow(id: string): void {
        copyTimer.ruleId = id;
        Hyprland.refreshToplevels();
        copyTimer.restart();
    }

    function commit(): void {
        // Without the file's own contents a write would throw the rest of the user's config away
        if (!root.loaded)
            return;
        const next = Rules.withRules(root.savedText, root.rules);
        if (next === root.savedText)
            return;
        root.savedText = next;
        storage.setText(next);
        reloadTimer.restart();
    }

    function load(): void {
        // Asking for the text is what waits for the file; without one, onLoadFailed takes over
        const text = storage.text();
        if (!storage.loaded)
            return;
        root.savedText = text;
        root.loaded = true;
        // A change still waiting to be written is newer than what the file says
        if (!commitTimer.running)
            root.rules = Rules.parse(root.savedText);
    }

    // The file is read as the service is made (blockLoading), but `loaded` is only reported a
    // moment later; read it here as well, so a rule added in that moment can't lose the others
    Component.onCompleted: root.load()
    Component.onDestruction: {
        if (commitTimer.running)
            root.commit();
    }

    Timer {
        id: commitTimer

        // Long enough that stepping a size up a few times is one reload of Hyprland
        interval: 500
        onTriggered: root.commit()
    }

    Timer {
        id: reloadTimer

        interval: 100
        onTriggered: {
            Monitors.rememberForReload();
            Hypr.extras.message("reload");
        }
    }

    Timer {
        id: copyTimer

        property string ruleId

        // The refresh answers a moment later, and says nothing when it has
        interval: 150
        onTriggered: {
            const win = root.windowFor(root.find(ruleId));
            const ipc = win?.lastIpcObject;
            const mon = win?.monitor;
            if (!ipc?.at || !ipc?.size || !mon)
                return;
            root.set(ruleId, Object.assign({
                layout: "float",
                sized: true,
                position: "custom"
            }, Rules.placement(ipc.at, ipc.size, {
                x: mon.x,
                y: mon.y,
                // A monitor's size is in its own pixels and before it is turned
                width: (mon.lastIpcObject?.transform % 2 ? mon.height : mon.width) / mon.scale,
                height: (mon.lastIpcObject?.transform % 2 ? mon.width : mon.height) / mon.scale
            })));
        }
    }

    Process {
        id: configProc

        command: ["hyprctl", "eval", `dofile(${Rules.luaString(Quickshell.shellPath("assets/window-rules.lua"))})`]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = Rules.parseReport(text);
                if (found)
                    root.configRules = Rules.fromConfig(found);
                else
                    console.warn(`[WindowRules] couldn't read the rules in the Hyprland config: ${text.trim()}`);
            }
        }
    }

    FileView {
        id: storage

        path: root.configPath
        watchChanges: true
        printErrors: false
        blockLoading: true
        onFileChanged: reload()
        onLoaded: root.load()
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.savedText = "";
                root.loaded = true;
            }
        }
    }
}
