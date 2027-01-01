pragma Singleton

import QtQuick
import Quickshell
import Caelestia.I18n
import qs.services

// NOTE(fork): every entry the desktop's right-click menu (modules/background/DeskMenu.qml) can show,
// by the id it is listed under in background.deskMenu. The menu builds itself from that list, and
// Nexus > Panels > Right-click menu picks from these. `group` only orders the add dialog. A divider
// is a line rather than an entry, and is the one id that can be listed more than once
Singleton {
    id: root

    readonly property var builtIn: ({
            editDesktop: {
                icon: "edit",
                label: Tr.tr("Edit desktop"),
                group: Tr.tr("Desktop")
            },
            addWidgets: {
                icon: "widgets",
                label: Tr.tr("Add widgets"),
                group: Tr.tr("Desktop")
            },
            splashText: {
                icon: "subtitles",
                label: Tr.tr("Splash text"),
                group: Tr.tr("Desktop")
            },
            layout: {
                icon: "dashboard_customize",
                label: Tr.tr("Edit layout"),
                group: Tr.tr("Panels")
            },
            utilities: {
                icon: "construction",
                label: Tr.tr("Customise utilities"),
                group: Tr.tr("Panels")
            },
            taskbar: {
                icon: "dock_to_bottom",
                label: Tr.tr("Customise taskbar"),
                group: Tr.tr("Panels")
            },
            dashboard: {
                icon: "dashboard",
                label: Tr.tr("Customise dashboard"),
                group: Tr.tr("Panels")
            },
            sidebar: {
                icon: "dock_to_right",
                label: Tr.tr("Customise sidebar"),
                group: Tr.tr("Panels")
            },
            wallpaper: {
                icon: "wallpaper",
                label: Tr.tr("Change wallpaper"),
                group: Tr.tr("Wallpaper")
            },
            randomWallpaper: {
                icon: "shuffle",
                label: Tr.tr("Random wallpaper"),
                group: Tr.tr("Wallpaper")
            },
            screenshot: {
                icon: "screenshot_monitor",
                label: Tr.tr("Screenshot"),
                group: Tr.tr("Screen tools")
            },
            ocr: {
                icon: "text_fields",
                label: Tr.tr("Copy text from screen (OCR)"),
                group: Tr.tr("Screen tools")
            },
            lens: {
                icon: "image_search",
                label: Tr.tr("Search screen with Google Lens"),
                group: Tr.tr("Screen tools")
            },
            colourPicker: {
                icon: "colorize",
                label: Tr.tr("Pick a colour"),
                group: Tr.tr("Screen tools")
            },
            terminal: {
                icon: "terminal",
                label: Tr.tr("Open terminal"),
                group: Tr.tr("Apps")
            },
            files: {
                icon: "folder_open",
                label: Tr.tr("Open file manager"),
                group: Tr.tr("Apps")
            },
            launcher: {
                icon: "apps",
                label: Tr.tr("App launcher"),
                group: Tr.tr("Apps")
            },
            clipboard: {
                icon: "content_paste",
                label: Tr.tr("Clipboard history"),
                group: Tr.tr("Apps")
            },
            overview: {
                icon: "grid_view",
                label: Tr.tr("Overview"),
                group: Tr.tr("Apps")
            },
            nexus: {
                icon: "settings",
                label: Tr.tr("Settings"),
                group: Tr.tr("Apps")
            },
            customiseMenu: {
                icon: "tune",
                label: Tr.tr("Customise this menu"),
                group: Tr.tr("Apps")
            },
            lock: {
                icon: "lock",
                label: Tr.tr("Lock"),
                group: Tr.tr("Session")
            },
            session: {
                icon: "power_settings_new",
                label: Tr.tr("Session menu"),
                group: Tr.tr("Session")
            },
            divider: {
                icon: "horizontal_rule",
                label: Tr.tr("Divider"),
                group: Tr.tr("Layout")
            }
        })

    // The actions plugins offer, each under its plugin's id, so an entry is only there while its
    // plugin is installed
    readonly property var entries: {
        const all = Object.assign({}, builtIn);
        for (const id of Plugins.actionsIn("menu"))
            all[id] = {
                icon: Plugins.actions[id].icon,
                label: Plugins.actions[id].name,
                group: Tr.tr("Plugins")
            };
        return all;
    }

    function labelFor(id: string): string {
        return entries[id]?.label ?? id;
    }

    function iconFor(id: string): string {
        return entries[id]?.icon ?? "help";
    }

    // Whether the entry takes a picture of the screen as it starts, so has to wait for the menu to go
    function capturesScreen(id: string): bool {
        return ["screenshot", "ocr", "lens", "colourPicker"].includes(id) || (Plugins.actions[id]?.capturesScreen ?? false);
    }

    // The enabled entries of a background.deskMenu list as the menu shows them: unknown ids left out,
    // and no divider at either end or straight after another
    function shown(values: var): list<string> {
        const out = [];
        for (const e of values ?? []) {
            if (!e?.enabled || !(e.id in entries))
                continue;
            if (e.id === "divider" && (out.length === 0 || out[out.length - 1] === "divider"))
                continue;
            out.push(e.id);
        }
        while (out.length > 0 && out[out.length - 1] === "divider")
            out.pop();
        return out;
    }
}
