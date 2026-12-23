pragma Singleton

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.services

// NOTE(fork): every plugin Nexus -> Plugins offers. Most live in novae-dots/plugins, and installing
// one downloads it (services/Plugins.qml); a new plugin belongs there, and nothing here has to know
// about it. The rest still ship with the shell, where "installing" one only switches it on. Either
// way a plugin's settings are kept when it is removed.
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

    // The ones that are still part of the shell
    readonly property var builtIn: [
        {
            id: "ai",
            name: Tr.tr("AI search & chat"),
            icon: "auto_awesome",
            category: "tools",
            tint: "#80cbc4",
            summary: Tr.tr("Ask an AI from the launcher, or chat with it in the sidebar"),
            description: Tr.tr("Adds an ai action to the launcher for quick questions, and a chat tab in the sidebar that keeps your conversations. Works with Gemini, OpenAI, Anthropic, Ollama and any OpenAI-compatible service."),
            features: [Tr.tr("Launcher action"), Tr.tr("Sidebar chat tab"), Tr.tr("Needs an API key or Ollama")],
            usage: Tr.tr("Ask a question from the launcher with the AI action, or open the chat tab in the sidebar. Most providers need an API key, set below.")
        },
        {
            // NOTE(fork): screen time was always on for everyone; most people never look at it
            id: "screentime",
            name: Tr.tr("Screen time"),
            icon: "hourglass",
            category: "tools",
            tint: "#ffcc80",
            summary: Tr.tr("See how long you spend in each app and on each website"),
            description: Tr.tr("Records the time you spend in each app, and in a Firefox-based browser on each website, and what each app costs the battery. A Screen time page in settings breaks it down by hour, day and week, and by app, website or category."),
            features: [Tr.tr("Time per app and website"), Tr.tr("Hour, day and week views"), Tr.tr("Battery use per app")],
            usage: Tr.tr("Recording starts as soon as it is installed, and a Screen time page shows in settings under Devices. Removing it stops recording; what was recorded is kept.")
        },
        {
            id: "qrscan",
            name: Tr.tr("QR & barcode scanner"),
            icon: "qr_code_scanner",
            category: "tools",
            tint: "#ffd54f",
            summary: Tr.tr("Read a QR code or barcode from a part of the screen"),
            description: Tr.tr("Adds a scanner action to the launcher, an entry to the desktop's right-click menu and a choice to every hot corner, and binds it to Super + Shift + Q. Pick a region of the screen and the code in it is copied to the clipboard or opened, as set on its page. Needs zbar, which provides zbarimg."),
            features: [Tr.tr("Launcher action"), Tr.tr("Right-click menu and hot corner"), Tr.tr("Needs zbar")],
            usage: Tr.tr("Use it from the launcher, the right-click menu, a hot corner or Super + Shift + Q. It needs zbar, which provides zbarimg.")
        },
        {
            id: "webcam",
            name: Tr.tr("Webcam mirror"),
            icon: "videocam",
            category: "tools",
            tint: "#90caf9",
            summary: Tr.tr("See yourself while you talk or record"),
            description: Tr.tr("Shows a live picture from the camera in a small window over the desktop. Open it from the launcher, the right-click menu or the utilities panel, and close it with the cross; the camera turns off when it closes."),
            features: [Tr.tr("Launcher action"), Tr.tr("Right-click menu"), Tr.tr("Utilities button")],
            usage: Tr.tr("Open it from the launcher, the right-click menu or the utilities panel. It uses the default camera and only turns it on while the mirror is open.")
        },
        {
            // NOTE(fork): the build watcher ran for everyone; most people have no builds to follow
            id: "builds",
            name: Tr.tr("Build watcher"),
            icon: "rocket_launch",
            category: "tools",
            tint: "#ffab91",
            summary: Tr.tr("Follow a GitHub repository's builds in the notch"),
            description: Tr.tr("Shows a build in the notch while it runs, with the step it is on, and says whether it passed once every check on the commit is done. Follows GitHub Actions, and hosts like Cloudflare Pages, Vercel and Netlify through the checks they report. Adds a builds card to the desktop widgets too."),
            features: [Tr.tr("Notch bubble"), Tr.tr("Desktop widget"), Tr.tr("Needs the GitHub CLI")],
            usage: Tr.tr("Sign in once with gh auth login, then add the repositories to follow below. Their builds show in the notch, and on the builds card if you add it to the desktop.")
        },
        {
            id: "phone",
            name: Tr.tr("Phone integration"),
            icon: "smartphone",
            category: "tools",
            tint: "#90caf9",
            summary: Tr.tr("Send files to and browse an Android phone over KDE Connect"),
            description: Tr.tr("Adds a phone card to the utilities panel: send files, browse the phone's storage and mirror its screen. The phone needs the KDE Connect app, paired with this computer."),
            features: [Tr.tr("Utilities card"), Tr.tr("Send and browse files"), Tr.tr("Needs KDE Connect")],
            usage: Tr.tr("The phone card shows in the utilities panel. Pair your phone with KDE Connect first.")
        },
        {
            id: "music",
            name: Tr.tr("Music player & library"),
            icon: "library_music",
            category: "media",
            tint: "#f48fb1",
            summary: Tr.tr("Play your own music from a tab in the sidebar"),
            description: Tr.tr("A music tab in the sidebar that plays the files in your music folder, with a queue, shuffle, repeat and a library you can browse by folder or search."),
            features: [Tr.tr("Sidebar tab"), Tr.tr("Queue and library"), Tr.tr("Plays local files")],
            usage: Tr.tr("A music tab shows in the sidebar, playing what is in your music folder.")
        },
        {
            id: "equalizer",
            name: Tr.tr("System-wide equalizer"),
            icon: "graphic_eq",
            category: "media",
            tint: "#b39ddb",
            summary: Tr.tr("A ten band equalizer for everything you hear"),
            description: Tr.tr("Routes all audio through a PipeWire filter chain with ten bands and presets, tuned from the dashboard's media tab. It can drive the equalizer in EasyEffects instead, if you have that. Off until installed, since it changes how all your sound is played."),
            features: [Tr.tr("Ten bands and presets"), Tr.tr("Tuned in the dashboard"), Tr.tr("PipeWire or EasyEffects")],
            usage: Tr.tr("Tune the bands and pick a preset from the equalizer button in the dashboard's media tab. It runs as a PipeWire filter chain, or in EasyEffects.")
        }
    ]

    // ...and the ones from novae-dots/plugins, in the same shape. One the shell still has itself is
    // left out: this shell is then older than that plugin's move to the repository
    readonly property var fetched: Plugins.known.filter(p => !builtIn.some(b => b.id === p.id)).map(p => ({
                id: p.id,
                name: Plugins.text(p.name),
                icon: p.icon,
                category: categories.some(c => c.id === p.category) ? p.category : "tools",
                tint: p.tint ?? "#90caf9",
                summary: Plugins.text(p.summary),
                description: Plugins.text(p.description),
                features: (p.features ?? []).map(f => Plugins.text(f)),
                usage: Plugins.text(p.usage ?? ""),
                author: p.author ?? "",
                local: p.local ?? false,
                external: true
            }))

    readonly property var plugins: [...fetched, ...builtIn]

    function find(id: string): var {
        return plugins.find(p => p.id === id) ?? null;
    }

    function categoryName(id: string): string {
        return categories.find(c => c.id === id)?.name ?? "";
    }

    function isFetched(id: string): bool {
        return fetched.some(p => p.id === id);
    }

    function installed(id: string): bool {
        if (isFetched(id))
            return Plugins.isInstalled(id);

        switch (id) {
        // These were settings of their own before they were plugins, so installing one is
        // still that same setting: nobody's setup changes, and switching them anywhere else agrees
        case "ai":
            return GlobalConfig.launcher.enableAiSearch || (GlobalConfig.sidebar.aiChat ?? false);
        case "phone":
            return GlobalConfig.utilities.cards.phoneShare;
        // The same setting the tracker always followed, so turning it on here is recording on
        case "screentime":
            return GlobalConfig.general.screenTime.enabled;
        case "music":
            return GlobalConfig.sidebar.music ?? true;
        case "equalizer":
            return GlobalConfig.services.equalizer;
        case "qrscan":
            return GlobalConfig.plugins.qrScan.enabled;
        case "webcam":
            return GlobalConfig.plugins.webcam.enabled;
        case "builds":
            return GlobalConfig.plugins.builds.enabled;
        }
        return false;
    }

    // Whether it has anything to set once installed, rather than only a page saying what it does.
    // The card's button says Settings for these and Info for the rest
    function hasSettings(id: string): bool {
        return isFetched(id) ? !!Plugins.find(id).settings : ["ai", "equalizer", "qrscan", "webcam", "builds"].includes(id);
    }

    // What is being done to a plugin right now, as the label to show in place of its button
    // ("Installing…"), or "" when nothing is
    function progress(id: string): string {
        return Plugins.progress(id);
    }

    // Whether installing or removing it can be done right now
    function available(id: string): bool {
        return !isFetched(id) || Plugins.isInstalled(id) ? !(Plugins.find(id)?.local ?? false) : Plugins.supported(id);
    }

    function setInstalled(id: string, on: bool): void {
        if (isFetched(id)) {
            if (on)
                Plugins.install(id);
            else
                Plugins.remove(id);
            return;
        }

        switch (id) {
        case "ai":
            GlobalConfig.launcher.enableAiSearch = on;
            GlobalConfig.sidebar.aiChat = on;
            break;
        case "phone":
            GlobalConfig.utilities.cards.phoneShare = on;
            break;
        case "screentime":
            GlobalConfig.general.screenTime.enabled = on;
            break;
        case "music":
            GlobalConfig.sidebar.music = on;
            break;
        case "equalizer":
            GlobalConfig.services.equalizer = on;
            break;
        case "qrscan":
            GlobalConfig.plugins.qrScan.enabled = on;
            break;
        case "builds":
            GlobalConfig.plugins.builds.enabled = on;
            break;
        case "webcam": {
            GlobalConfig.plugins.webcam.enabled = on;

            // The utilities button and the right-click menu entry follow the plugin, so they are
            // there the first time it is installed without a trip to rearrange either list
            const toggles = GlobalConfig.utilities.quickToggles;
            let listed = false;
            for (let i = 0; i < toggles.count; i++) {
                if (toggles.at(i).id === "webcam") {
                    toggles.at(i).enabled = on;
                    listed = true;
                }
            }
            if (on && !listed)
                toggles.insert({
                    id: "webcam",
                    enabled: true
                });

            const menu = GlobalConfig.background.deskMenu;
            listed = false;
            for (let i = 0; i < menu.count; i++) {
                if (menu.at(i).id === "webcam") {
                    menu.at(i).enabled = on;
                    listed = true;
                }
            }
            if (on && !listed)
                menu.insert({
                    id: "webcam",
                    enabled: true
                });

            if (!on)
                Webcam.close();
            break;
        }
        }

        const plugin = find(id);
        Toaster.toast(on ? Tr.tr("%1 installed").arg(plugin.name) : Tr.tr("%1 removed").arg(plugin.name), on ? plugin.summary : Tr.tr("Its settings are kept for next time"), plugin.icon, on ? Toast.Success : Toast.Info);
    }
}
