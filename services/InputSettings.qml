pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.utils

// NOTE(fork): mouse, scroll and touchpad options live in Hyprland, and changing them from Nexus
// is a runtime keyword, which is forgotten the moment the config is reloaded or the session
// restarts. Anything changed here is therefore both applied straight away and written into
// ~/.config/caelestia/hypr-user.lua, the user config the dots' hyprland.lua requires last - that
// is what makes the choices survive a reboot. Only the options that were actually touched are
// written, so everything else in the user's own hyprland config still wins.
Singleton {
    id: root

    readonly property string sensitivityKey: "input:sensitivity"
    readonly property string accelProfileKey: "input:accel_profile"
    readonly property string forceNoAccelKey: "input:force_no_accel"
    readonly property string scrollFactorKey: "input:scroll_factor"
    // Not an option of Hyprland's: it only has the one sensitivity, for every pointer, and a device
    // can be given its own. This is that, for each touchpad there is (see deviceLines)
    readonly property string touchpadSensitivityKey: "touchpad:sensitivity"
    readonly property string touchpadScrollFactorKey: "input:touchpad:scroll_factor"
    readonly property string naturalScrollKey: "input:touchpad:natural_scroll"
    readonly property string kbLayoutKey: "input:kb_layout"
    readonly property string kbVariantKey: "input:kb_variant"

    // Sourced last by ~/.config/hypr/hyprland.lua, and created empty by it if it is missing
    readonly property string configPath: `${Paths.config}/hypr-user.lua`

    // Kept in memory while a slider is dragged so the UI follows it. Applying makes the shell
    // re-read every Hyprland option, so it is only done once the value settles rather than on
    // every mouse move.
    property var overrides: ({})
    // The config file as it is on disk, so the managed block can be rewritten without touching
    // anything else the user has in there
    property string savedText: ""
    property bool loaded: false
    // The managed block parsed back off disk. overrides only ever holds what was changed in this
    // session, and a write replaces the whole block, so without this a setting changed today
    // would delete every setting made before the last restart - which is what stopped these
    // surviving a reboot.
    property var fileOverrides: ({})
    // The touchpads connected now, and the ones the block already names, which are kept so one that
    // is unplugged still has its sensitivity when it is back. All by the names Hyprland has for them
    property list<string> touchpads: []
    property list<string> fileTouchpads: []
    readonly property list<string> knownTouchpads: [...new Set([...root.fileTouchpads, ...root.touchpads])].sort()

    readonly property real sensitivity: root.current(root.sensitivityKey, 0)
    // The mouse's until it is given one of its own, which is what Hyprland does as well
    readonly property real touchpadSensitivity: root.current(root.touchpadSensitivityKey, root.sensitivity)
    readonly property string accelProfile: root.current(root.accelProfileKey, "")
    readonly property real scrollFactor: root.current(root.scrollFactorKey, 1)
    readonly property real touchpadScrollFactor: root.current(root.touchpadScrollFactorKey, 1)
    readonly property bool naturalScroll: root.current(root.naturalScrollKey, false)
    // Until these are changed here they are whatever the keyboard really has, which is what the
    // user's own config set
    readonly property string kbLayout: root.current(root.kbLayoutKey, Hypr.keyboard?.layout ?? "")
    readonly property string kbVariant: root.current(root.kbVariantKey, Hypr.keyboard?.lastIpcObject.variant ?? "")

    // What this session changed, then what the managed block already says, then the option's own
    // default. A shell reload leaves overrides empty, so without the block in the middle every
    // slider on the page snapped back to its default afterwards - while the setting itself was
    // still in force, which is what made them look like they had not survived.
    //
    // Hyprland is not asked. Hypr.options comes from `hyprctl descriptions`, whose "current" is
    // not the live value: on this version it reads 0 for a sensitivity that is really 1, and
    // false for blur that is really on. The block is written here and sourced last by the user's
    // hyprland.lua, so for the options this page owns it is the authority anyway
    function current(key: string, fallback: var): var {
        return root.overrides[key] ?? root.fileOverrides[key] ?? fallback;
    }

    function set(key: string, value: var): void {
        const next = Object.assign({}, root.overrides);
        next[key] = value;
        root.overrides = next;
        commitTimer.restart();
    }

    // The flat profile is what switches acceleration off. force_no_accel does too, but by taking the
    // pointer's movement from before the sensitivity is worked in, so neither slider did anything with
    // it on. It is written as off rather than left alone, for a config that pins it
    function setAccel(enabled: bool): void {
        root.set(root.accelProfileKey, enabled ? "adaptive" : "flat");
        root.set(root.forceNoAccelKey, false);
    }

    // This page used to turn force_no_accel on with acceleration off, so it goes the first time a
    // sensitivity is moved. The flat profile written beside it keeps acceleration off
    function setSensitivity(key: string, value: real): void {
        if (root.current(root.forceNoAccelKey, false))
            root.set(root.forceNoAccelKey, false);
        root.set(key, value);
    }

    function findTouchpads(): void {
        if (!touchpadFinder.running)
            touchpadFinder.running = true;
    }

    // One that wasn't there when the sensitivity was set gets it as well
    function coverTouchpads(): void {
        const value = root.merged()[root.touchpadSensitivityKey];
        if (root.loaded && value !== undefined && root.touchpads.some(name => !root.fileTouchpads.includes(name)))
            root.set(root.touchpadSensitivityKey, value);
    }

    // The settings that are options of Hyprland's, without the touchpads' own
    function options(overrides: var): var {
        const next = Object.assign({}, overrides);
        delete next[root.touchpadSensitivityKey];
        return next;
    }

    // One line for each touchpad, with the sensitivity they share
    function deviceLines(): list<string> {
        const value = root.merged()[root.touchpadSensitivityKey];
        return value === undefined ? [] : root.knownTouchpads.map(name => `hl.device({ name = ${root.luaValue(name)}, sensitivity = ${root.luaValue(value)} })`);
    }

    function apply(): void {
        const options = root.options(root.overrides);
        if (Object.keys(options).length > 0)
            Hypr.extras.applyOptions(options);
        if (root.overrides[root.touchpadSensitivityKey] !== undefined) {
            for (const line of root.deviceLines())
                Hypr.extras.message(`eval ${line}`);
        }
    }

    function commit(): void {
        props.overrides = root.merged();
        root.apply();
        root.write();
    }

    readonly property string blockStart: "-- >>> caelestia input settings"
    readonly property string blockEnd: "-- <<< caelestia input settings"

    // "input:touchpad:scroll_factor" -> { input: { touchpad: { scroll_factor: ... } } }, which is
    // the table shape hl.config takes and the same one Hypr.extras builds for its own eval
    function nest(overrides: var): var {
        const nested = {};
        for (const key in overrides) {
            const parts = key.split(":");
            let node = nested;
            for (let i = 0; i < parts.length - 1; i++) {
                if (!node[parts[i]])
                    node[parts[i]] = {};
                node = node[parts[i]];
            }
            node[parts[parts.length - 1]] = overrides[key];
        }
        return nested;
    }

    // Lua strings are quoted, everything else is written as it is, so true/false and numbers
    // land in the config as the types Hyprland expects
    function luaValue(value: var): string {
        if (typeof value === "string")
            return `"${value.replace(/\\/g, "\\\\").replace(/"/g, "\\\"")}"`;
        return String(value);
    }

    function luaTable(table: var, indent: string): string {
        // Sorted, so the block comes out the same no matter which settings were moved in what
        // order and a change only ever touches the lines it has to
        return Object.keys(table).sort().map(key => {
            const value = table[key];
            if (value !== null && typeof value === "object")
                return `${indent}${key} = {\n${root.luaTable(value, indent + "    ")}\n${indent}},`;
            return `${indent}${key} = ${root.luaValue(value)},`;
        }).join("\n");
    }

    // Reads a value back out of the block exactly as luaValue() wrote it
    function parseLuaValue(raw: string): var {
        const value = raw.trim();
        if (value === "true")
            return true;
        if (value === "false")
            return false;
        if (/^".*"$/.test(value))
            return value.slice(1, -1).replace(/\\"/g, "\"").replace(/\\\\/g, "\\");
        const num = Number(value);
        return value !== "" && Number.isFinite(num) ? num : value;
    }

    // The block is written by block() below, so its shape is known exactly: an hl.config({ ... })
    // wrapper around nested `key = {` tables and `key = value,` leaves. Parsed back into the flat
    // "input:touchpad:scroll_factor" keys that set() and Hypr.extras.applyOptions() both use.
    function parseBlock(text: string): var {
        const start = text.indexOf(root.blockStart);
        if (start === -1)
            return ({});
        const end = text.indexOf(root.blockEnd, start);
        if (end === -1)
            return ({});

        const parsed = {};
        const path = [];
        const device = /^hl\.device\(\{ name = "(.*)", sensitivity = (\S+) \}\)$/;
        for (const raw of text.slice(start + root.blockStart.length, end).split("\n")) {
            const line = raw.trim();
            const touchpad = device.exec(line);
            if (touchpad) {
                parsed[root.touchpadSensitivityKey] = root.parseLuaValue(touchpad[2]);
                continue;
            }
            if (line === "" || line.startsWith("--") || line.startsWith("hl.config") || line === "})")
                continue;
            if (line === "}," || line === "}") {
                path.pop();
                continue;
            }

            const open = /^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*\{$/.exec(line);
            if (open) {
                path.push(open[1]);
                continue;
            }

            const leaf = /^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?),?$/.exec(line);
            if (leaf)
                parsed[path.concat(leaf[1]).join(":")] = root.parseLuaValue(leaf[2]);
        }
        return parsed;
    }

    // The touchpads the block names, in the lines deviceLines() wrote
    function parseTouchpads(text: string): var {
        const start = text.indexOf(root.blockStart);
        const end = text.indexOf(root.blockEnd, start);
        const names = [];
        if (start === -1 || end === -1)
            return names;
        for (const line of text.slice(start, end).split("\n")) {
            const touchpad = /^hl\.device\(\{ name = (".+"), sensitivity = /.exec(line.trim());
            if (touchpad)
                names.push(root.parseLuaValue(touchpad[1]));
        }
        return names;
    }

    // What the block already held, with this session's changes on top
    function merged(): var {
        return Object.assign({}, root.fileOverrides, root.overrides);
    }

    function block(): string {
        const options = root.options(root.merged());
        const config = Object.keys(options).length > 0 ? [`hl.config({\n${root.luaTable(root.nest(options), "    ")}\n})`] : [];
        return [root.blockStart, ...config, ...root.deviceLines(), root.blockEnd, ""].join("\n");
    }

    // Appended to the end of the file, so it is read after whatever the user wrote there and wins
    // for the options it names. The previous block is matched by its markers and replaced, so
    // changing a setting twice does not leave two of them behind.
    function replaced(text: string): string {
        const body = text.replace(/-- >>> caelestia input settings[\s\S]*?-- <<< caelestia input settings\n?/g, "").replace(/\s+$/, "");
        return `${body}${body ? "\n\n" : ""}${root.block()}`;
    }

    function write(): void {
        // Without the file's own contents a write would throw the user's config away, and an
        // empty override set would leave an empty - and broken - block behind
        if (!root.loaded || Object.keys(root.overrides).length === 0)
            return;

        const next = root.replaced(root.savedText);
        // Rewriting identical content would only churn the file
        if (next !== root.savedText)
            storage.setText(next);
    }

    // What was changed before the last reload, so the page reads right in the moment before the
    // file comes back off disk (and still does if it cannot be read at all). Everything in here
    // was written to the block as well, so the file replaces it rather than disagreeing with it
    Component.onCompleted: {
        if (!root.loaded)
            root.fileOverrides = Object.assign({}, props.overrides);
    }

    // Hyprland doesn't say which of its pointers are touchpads, so that comes from udev. The names are
    // then matched to Hyprland's own, which are in lower case with dashes for spaces, and a number on
    // the end when another device has the same one
    Process {
        id: touchpadFinder

        running: true
        command: ["sh", "-c", `for d in /sys/class/input/event*; do grep -qs '^E:ID_INPUT_TOUCHPAD=1' "/run/udev/data/c$(cat "$d/dev")" && cat "$d/device/name"; done; echo; hyprctl -j devices`]
        stdout: StdioCollector {
            onStreamFinished: {
                const split = text.indexOf("\n{");
                if (split === -1)
                    return;
                const names = text.slice(0, split).split("\n").filter(n => n).map(n => n.toLowerCase().replace(/[ ,]/g, "-"));
                try {
                    const mice = JSON.parse(text.slice(split)).mice.map(m => m.name);
                    root.touchpads = mice.filter(m => names.some(n => m === n || (m.startsWith(`${n}-`) && /^\d+$/.test(m.slice(n.length + 1)))));
                    root.coverTouchpads();
                } catch (e) {
                    console.warn("Could not read Hyprland's devices:", e);
                }
            }
        }
    }

    Timer {
        id: commitTimer

        interval: 150
        onTriggered: root.commit()
    }

    Connections {
        function onConfigReloaded(): void {
            // A reload puts the config file's own values back, so anything changed here that has
            // not been written down yet would be lost without this
            root.apply();
        }

        target: Hypr
    }

    FileView {
        id: storage

        path: root.configPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            root.savedText = text();
            root.fileOverrides = root.parseBlock(root.savedText);
            root.fileTouchpads = root.parseTouchpads(root.savedText);
            root.loaded = true;
            root.coverTouchpads();
            // Anything changed before this could be written down lands in the config now
            root.write();
        }
        onLoadFailed: err => {
            // The dots create the file on the next Hyprland start, so there is nothing to
            // preserve - only the block to add
            if (err === FileViewError.FileNotFound) {
                root.savedText = "";
                root.fileOverrides = ({});
                root.fileTouchpads = [];
                root.loaded = true;
                root.write();
            }
        }
    }

    PersistentProperties {
        id: props

        property var overrides: ({})

        reloadableId: "inputSettings"
    }
}
