pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// NOTE(fork): the keyboard layouts in use, and every one XKB has, for the Input page in Nexus.
// Hyprland takes them as two comma separated lists that have to line up, input:kb_layout and
// input:kb_variant, so both are always written together. InputSettings applies and saves them.
//
// A layout is handled as an id here: "gb", or "gb:dvorak" for one of its variants
Singleton {
    id: root

    // XKB has room for four layouts in a keymap
    readonly property int maxLayouts: 4

    readonly property list<string> current: {
        const variants = InputSettings.kbVariant.split(",");
        return InputSettings.kbLayout.split(",").map((layout, i) => root.idFor(layout.trim(), variants[i]?.trim() ?? "")).filter(id => id !== "");
    }
    readonly property bool full: current.length >= maxLayouts

    // { id, name }, sorted by name with the variants after the plain layouts
    property var available: []
    readonly property var names: new Map(available.map(l => [l.id, l.name]))

    function idFor(layout: string, variant: string): string {
        return variant ? `${layout}:${variant}` : layout;
    }

    function nameFor(id: string): string {
        return root.names.get(id) ?? id;
    }

    function add(id: string): void {
        if (!root.full && !root.current.includes(id))
            root.save([...root.current, id]);
    }

    function remove(index: int): void {
        // An empty list would put Hyprland back on its own default, which is not what was asked for
        if (root.current.length > 1)
            root.save(root.current.filter((_, i) => i !== index));
    }

    function move(from: int, to: int): void {
        const next = [...root.current];
        next.splice(to, 0, ...next.splice(from, 1));
        root.save(next);
    }

    function save(ids: list<string>): void {
        const parts = ids.map(id => id.split(":"));
        InputSettings.set(InputSettings.kbLayoutKey, parts.map(p => p[0]).join(","));
        InputSettings.set(InputSettings.kbVariantKey, parts.map(p => p[1] ?? "").join(","));
    }

    // The lines of one section of the rules list, which starts at "! name" and ends at a blank line
    function section(text: string, name: string): list<string> {
        const match = text.match(new RegExp(`^! ${name}\\n([\\s\\S]*?)(?:\\n\\n|$(?![\\s\\S]))`, "m"));
        return match ? match[1].split("\n") : [];
    }

    function parse(text: string): var {
        const found = [];
        for (const line of root.section(text, "layout")) {
            // "  gb              English (UK)"
            const match = line.match(/^\s*(\S+)\s+(.+)$/);
            // "custom" is a placeholder for a layout the user writes, and fails to load without one
            if (match && match[1] !== "custom")
                found.push({
                    id: match[1],
                    name: match[2]
                });
        }
        for (const line of root.section(text, "variant")) {
            // "  dvorak          gb: English (UK, Dvorak)"
            const match = line.match(/^\s*(\S+)\s+([^\s:]+):\s+(.+)$/);
            if (match)
                found.push({
                    id: root.idFor(match[2], match[1]),
                    name: match[3]
                });
        }
        return found.sort((a, b) => a.id.includes(":") - b.id.includes(":") || a.name.localeCompare(b.name));
    }

    FileView {
        path: Quickshell.env("CAELESTIA_XKB_RULES_PATH") || "/usr/share/X11/xkb/rules/base.lst"
        onLoaded: root.available = root.parse(text())
    }
}
