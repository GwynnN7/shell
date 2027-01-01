pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n

// NOTE(fork): where each part of the shell can sit, where it sits now, and how it is moved (bar.position,
// launcher.edge/align, ...). Shared by the Layout page in Nexus and the one in the desktop editor
// (modules/background/DeskEditor.qml), which draw it with LayoutMap and LayoutControls. Draws nothing itself
Item {
    id: root

    readonly property var elements: [
        {
            id: "bar",
            label: Tr.tr("Taskbar"),
            icon: "dock_to_bottom",
            kind: "bar"
        },
        {
            id: "launcher",
            label: Tr.tr("Launcher"),
            icon: "apps",
            kind: "panel"
        },
        {
            id: "dashboard",
            label: Tr.tr("Dashboard"),
            icon: "dashboard",
            kind: "panel"
        },
        {
            id: "notch",
            label: Tr.tr("Notch"),
            icon: "queue_music",
            kind: "panel"
        },
        {
            id: "osd",
            label: Tr.tr("Volume & brightness"),
            icon: "volume_up",
            kind: "side"
        },
        {
            id: "sidebar",
            label: Tr.tr("Sidebar & utilities"),
            icon: "notifications",
            kind: "side"
        },
        {
            id: "notifs",
            label: Tr.tr("Notification popups"),
            icon: "chat",
            kind: "side"
        },
        {
            id: "toasts",
            label: Tr.tr("Toasts"),
            icon: "campaign",
            kind: "side"
        },
        {
            id: "widgets",
            label: Tr.tr("Desktop widgets"),
            icon: "widgets",
            kind: "desktop"
        },
        {
            id: "icons",
            label: Tr.tr("Desktop icons"),
            icon: "grid_view",
            kind: "desktop"
        }
    ]

    readonly property var defaults: ({
            bar: "left",
            launcher: "bottom-center",
            dashboard: "top-center",
            notch: "top-center",
            osd: "right",
            sidebar: "right",
            popout: "right",
            notifs: "top-right",
            toasts: "bottom-right",
            widgets: "top-right",
            icons: "top-left"
        })

    // Which layer is being edited: the shell (bar, panels) or the desktop (widgets, icons) underneath it.
    // Only that layer's tiles are solid and draggable; the other fades back so the two never fight over a grab.
    property string editLayer: "shell"

    // The element being dragged on the map, empty when none is
    property string dragId

    function inActiveLayer(kind: string): bool {
        return kind === "bar" || (editLayer === "desktop" ? kind === "desktop" : kind !== "desktop");
    }

    function slotsFor(id: string): var {
        switch (id) {
        case "bar":
            return ["left", "right", "top", "bottom"];
        case "launcher":
        case "dashboard":
            return ["top-start", "top-center", "top-end", "bottom-start", "bottom-center", "bottom-end"];
        case "notch":
            return ["top-start", "top-center", "top-end"];
        case "widgets":
        case "icons":
        case "notifs":
        case "toasts":
            return ["top-left", "top-right", "bottom-left", "bottom-right"];
        default:
            return ["left", "right"];
        }
    }

    function currentSlot(id: string): string {
        const edges = ["top", "bottom"];
        const aligns = ["start", "center", "end"];
        switch (id) {
        case "bar":
            return ["left", "right", "top", "bottom"][Config.bar.position] ?? "left";
        case "launcher":
            return `${edges[Config.launcher.edge] ?? "bottom"}-${aligns[Config.launcher.align] ?? "center"}`;
        case "dashboard":
            return `${edges[Config.dashboard.edge] ?? "top"}-${aligns[Config.dashboard.align] ?? "center"}`;
        case "notch":
            return `top-${aligns[Config.notch.align] ?? "center"}`;
        case "osd":
            return ["left", "right"][Config.osd.side] ?? "right";
        case "sidebar":
            return ["left", "right"][Config.sidebar.side] ?? "right";
        case "notifs":
            return `${edges[Config.notifs.edge] ?? "top"}-${["left", "right"][Config.notifs.side] ?? "right"}`;
        case "toasts":
            return `${edges[GlobalConfig.utilities.toasts.edge] ?? "bottom"}-${["left", "right"][GlobalConfig.utilities.toasts.side] ?? "right"}`;
        case "widgets":
            return GlobalConfig.background.desktopWidgets.position;
        case "icons":
            return Config.background.desktopIcons.position;
        }
        return "";
    }

    function applySlot(id: string, slot: string): void {
        const edges = ["top", "bottom"];
        const aligns = ["start", "center", "end"];
        const sides = ["left", "right"];
        const parts = slot.split("-");
        switch (id) {
        case "bar":
            GlobalConfig.bar.position = ["left", "right", "top", "bottom"].indexOf(slot);
            break;
        case "launcher":
            GlobalConfig.launcher.edge = edges.indexOf(parts[0]);
            GlobalConfig.launcher.align = aligns.indexOf(parts[1]);
            break;
        case "dashboard":
            GlobalConfig.dashboard.edge = edges.indexOf(parts[0]);
            GlobalConfig.dashboard.align = aligns.indexOf(parts[1]);
            break;
        case "notch":
            GlobalConfig.notch.align = aligns.indexOf(parts[1]);
            break;
        case "osd":
            GlobalConfig.osd.side = sides.indexOf(slot);
            break;
        case "sidebar":
            GlobalConfig.sidebar.side = sides.indexOf(slot);
            break;
        case "notifs":
            GlobalConfig.notifs.edge = edges.indexOf(parts[0]);
            GlobalConfig.notifs.side = sides.indexOf(parts[1]);
            break;
        case "toasts":
            GlobalConfig.utilities.toasts.edge = edges.indexOf(parts[0]);
            GlobalConfig.utilities.toasts.side = sides.indexOf(parts[1]);
            break;
        case "widgets":
            GlobalConfig.background.desktopWidgets.position = slot;
            break;
        case "icons":
            GlobalConfig.background.desktopIcons.position = slot;
            break;
        }
    }

    // Every element's place, to be put back later with restore()
    function positions(): var {
        const out = {};
        for (const e of elements)
            out[e.id] = currentSlot(e.id);
        return out;
    }

    // Writes only what differs, so an element left alone isn't touched
    function restore(saved: var): void {
        for (const id in saved)
            if (saved[id] && saved[id] !== currentSlot(id))
                applySlot(id, saved[id]);
    }

    function resetAll(): void {
        for (const e of elements)
            applySlot(e.id, defaults[e.id]);
    }

    function prettySlot(slot: string): string {
        const names = {
            left: Tr.trCtx("Left", "layout position"),
            right: Tr.trCtx("Right", "layout position"),
            top: Tr.trCtx("Top", "layout position"),
            bottom: Tr.trCtx("Bottom", "layout position"),
            start: Tr.trCtx("Left", "layout position"),
            center: Tr.trCtx("Centre", "layout position"),
            end: Tr.trCtx("Right", "layout position")
        };
        return slot.split("-").map(p => names[p] ?? p).join(" · ");
    }

    visible: false
}
