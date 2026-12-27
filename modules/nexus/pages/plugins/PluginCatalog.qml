pragma Singleton

import Quickshell
import Caelestia.I18n
import qs.services

// NOTE(fork): every plugin Nexus -> Plugins offers, which are the ones in novae-dots/plugins, any added
// from somebody else's repository and any in the local folder. Installing one downloads it (services/Plugins.qml), and its settings are kept when
// it is removed. Nothing here has to know about a new one.
Singleton {
    id: root

    // The plugin the details page shows
    property string selected

    readonly property var categories: [
        {
            id: "all",
            name: Tr.tr("All"),
            icon: "apps"
        },
        {
            id: "festive",
            name: Tr.tr("Festive"),
            icon: "park"
        },
        {
            id: "media",
            name: Tr.tr("Media"),
            icon: "music_note"
        },
        {
            id: "tools",
            name: Tr.tr("Tools"),
            icon: "construction"
        },
        {
            id: "system",
            name: Tr.tr("System"),
            icon: "settings"
        },
        {
            id: "fun",
            name: Tr.tr("Fun"),
            icon: "toys"
        }
    ]

    readonly property var plugins: Plugins.known.map(p => ({
                id: p.id,
                name: Plugins.text(p.name),
                icon: p.icon,
                category: categoryOf(p),
                tint: p.tint ?? "#90caf9",
                summary: Plugins.text(p.summary),
                description: Plugins.text(p.description),
                features: (p.features ?? []).map(f => Plugins.text(f)),
                usage: Plugins.text(p.usage ?? ""),
                author: p.author ?? "",
                local: p.local ?? false,
                // Where it was added from, for one that is not from the store
                sourceUrl: p.source?.url ?? "",
                sourceCommit: p.source?.commit ?? "",
                external: !!p.source
            }))

    // The banner is for the store's own, so a festive one from elsewhere is listed with the rest
    function categoryOf(plugin: var): string {
        if (plugin.source && plugin.category === "festive")
            return "fun";
        return categories.some(c => c.id === plugin.category && c.id !== "all") ? plugin.category : "tools";
    }

    function find(id: string): var {
        return plugins.find(p => p.id === id) ?? null;
    }

    function categoryName(id: string): string {
        return categories.find(c => c.id === id)?.name ?? "";
    }

    function installed(id: string): bool {
        return Plugins.isInstalled(id);
    }

    // Whether it has anything to set once installed, rather than only a page saying what it does.
    // The card's button says Settings for these and Info for the rest
    function hasSettings(id: string): bool {
        return !!Plugins.find(id)?.settings;
    }

    // What is being done to a plugin right now, as the label to show in place of its button
    // ("Installing…"), or "" when nothing is
    function progress(id: string): string {
        return Plugins.progress(id);
    }

    // Whether installing or removing it can be done right now
    function available(id: string): bool {
        return Plugins.isInstalled(id) ? !(Plugins.find(id)?.local ?? false) : Plugins.supported(id);
    }

    function setInstalled(id: string, on: bool): void {
        if (on)
            Plugins.install(id);
        else
            Plugins.remove(id);
    }
}
