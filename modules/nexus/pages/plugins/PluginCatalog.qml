pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.services

// NOTE(fork): every plugin Nexus -> Plugins offers. They all ship with the shell; "installing" one
// switches it on and "removing" it switches it off, so nothing is downloaded and nothing is lost by
// removing one - its settings are kept for next time.
//
// To add one: an entry here, a case in installed()/setInstalled(), and (if it has settings) a
// component in PluginDetailPage.qml keyed by its id.
Singleton {
    id: root

    // The plugin the details page shows
    property string selected: "snow"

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

    readonly property var plugins: [
        {
            id: "snow",
            name: Tr.tr("Let it snow"),
            icon: "ac_unit",
            category: "festive",
            tint: "#9ccbfb",
            summary: Tr.tr("Snowfall that settles on your desktop widgets"),
            description: Tr.tr("Snow falls over the wallpaper and builds up on top of the desktop widgets, melting slowly so it never gets out of hand. It piles up along the bottom of the screen too."),
            features: [Tr.tr("Settles on widgets"), Tr.tr("Piles up along the bottom"), Tr.tr("Wind, speed and amount")],
            usage: Tr.tr("Snow falls on every screen while it is installed. How much falls, how fast, and where it settles are set below.")
        },
        {
            id: "lights",
            name: Tr.tr("Christmas lights"),
            icon: "lightbulb",
            category: "festive",
            tint: "#ffb74d",
            summary: Tr.tr("Twinkling lights along the screen and around Nexus"),
            description: Tr.tr("A string of lights hangs along the top of every screen and around this settings window. Pick classic colours, warm white, candy cane or your own scheme, and have them twinkle, chase or stay lit."),
            features: [Tr.tr("Along the top of the screen"), Tr.tr("Around the settings window"), Tr.tr("Twinkle, chase or steady")],
            usage: Tr.tr("The lights hang along the top of the screen and round this window. Where they hang, their pattern and their colours are set below.")
        },
        {
            id: "supergfxctl",
            name: Tr.tr("GPU mode switching"),
            icon: "memory",
            category: "system",
            tint: "#a5d6a7",
            summary: Tr.tr("Switch graphics modes with supergfxctl from the launcher"),
            description: Tr.tr("Adds a gpu action to the launcher that switches between integrated, hybrid and dedicated graphics through supergfxctl. Only useful on laptops that have it, which is mostly ASUS ones."),
            features: [Tr.tr("Launcher action"), Tr.tr("Needs supergfxctl")],
            usage: Tr.tr("Type the launcher's action prefix followed by gpu to switch graphics modes.")
        },
        {
            id: "scheduling",
            name: Tr.tr("Shell priority fix"),
            icon: "speed",
            category: "system",
            tint: "#ce93d8",
            summary: Tr.tr("Stop ananicy treating the shell as a background daemon"),
            description: Tr.tr("The stock ananicy rules give quickshell a low priority, which is fair where it only draws a bar but here it is the whole desktop. This installs a rule that schedules it like a desktop shell, so it stops dropping frames while you scroll."),
            features: [Tr.tr("Smoother scrolling and panels"), Tr.tr("Needs ananicy")],
            usage: Tr.tr("Installing adds an ananicy rule, which asks for your password, so the shell is scheduled like a desktop shell. Removing it takes the rule out again.")
        },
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
        },
        {
            id: "wormhole",
            name: Tr.tr("Desktop portals (Wormhole)"),
            icon: "hub",
            category: "system",
            tint: "#90caf9",
            summary: Tr.tr("Material 3 portal dialogs that match the shell"),
            description: Tr.tr("Builds AstraSuite's Wormhole, a desktop portal backend whose file pickers, app choosers, screen sharing, permissions and other dialogs use the shell's colours, fonts and shapes, and selects it for xdg-desktop-portal. The shell keeps its own screenshot and colour picker. It installs into ~/.local without root; the previous portal settings are kept as a backup."),
            features: [Tr.tr("Screen sharing and permissions"), Tr.tr("File and app pickers"), Tr.tr("Built from source into ~/.local")],
            usage: Tr.tr("Installing builds AstraSuite's Wormhole from source into ~/.local with CMake and selects it for desktop portals. It needs git, CMake, a C++ compiler and the Qt 6, PipeWire and Wayland development packages.")
        },
        {
            id: "loginscreen",
            name: Tr.tr("Login screen"),
            icon: "login",
            category: "system",
            tint: "#ce93d8",
            summary: Tr.tr("An SDDM login screen that matches the shell"),
            description: Tr.tr("novae's SDDM theme, built from the same pieces as the lock screen. It wears your colours and wallpaper, follows them when they change, and shows the battery, Wi-Fi and a power menu. Installing it needs your password, and puts in sddm too if it is missing."),
            features: [Tr.tr("Your colours and wallpaper"), Tr.tr("Wi-Fi, battery and power menu"), Tr.tr("Optional fingerprint login")],
            usage: Tr.tr("Installing fetches the theme from novae-dots/plugins and asks for your password to put it in place. It shows the next time sddm starts, so at the next boot. Preview it first to see it in a window.")
        },
        {
            id: "dragselect",
            name: Tr.tr("Drag select"),
            icon: "select",
            category: "fun",
            tint: "#80deea",
            summary: Tr.tr("Draw a selection box by dragging across the desktop"),
            description: Tr.tr("Drag across the bare wallpaper to draw a selection box, the way you can on other desktops. It doesn't select anything; it's just there to fidget with."),
            features: [Tr.tr("Drag on the wallpaper"), Tr.tr("Follows your colour scheme"), Tr.tr("Purely for fun")],
            usage: Tr.tr("Drag across the bare wallpaper to draw a selection box.")
        }
    ]

    function find(id: string): var {
        return plugins.find(p => p.id === id) ?? null;
    }

    function categoryName(id: string): string {
        return categories.find(c => c.id === id)?.name ?? "";
    }

    function installed(id: string): bool {
        switch (id) {
        case "snow":
            return GlobalConfig.plugins.snow.enabled;
        case "lights":
            return GlobalConfig.plugins.lights.enabled;
        case "dragselect":
            return GlobalConfig.plugins.dragSelect.enabled;
        case "supergfxctl":
            return GlobalConfig.plugins.supergfxctl.enabled;
        case "scheduling":
            return Scheduling.ruleInstalled;
        // These four were settings of their own before they were plugins, so installing one is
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
        case "wormhole":
            return Wormhole.installed;
        case "loginscreen":
            return LoginScreen.installed;
        }
        return false;
    }

    // Whether it has anything to set once installed, rather than only a page saying what it does.
    // The card's button says Settings for these and Info for the rest
    function hasSettings(id: string): bool {
        return ["snow", "lights", "ai", "equalizer", "qrscan", "webcam", "builds", "wormhole", "loginscreen"].includes(id);
    }

    // What a plugin that installs in the background is doing right now, as the label to show in
    // place of its button ("Installing…"), or "" when it is not working on anything
    function progress(id: string): string {
        if (id === "wormhole" && Wormhole.state === "working") {
            if (Wormhole.action === "--install")
                return Tr.tr("Installing…");
            if (Wormhole.action === "--remove")
                return Tr.tr("Removing…");
            return Tr.tr("Working…");
        }
        if (id === "loginscreen" && LoginScreen.state === "working") {
            if (LoginScreen.action === "--install")
                return LoginScreen.installed ? Tr.tr("Updating…") : Tr.tr("Installing…");
            if (LoginScreen.action === "--remove")
                return Tr.tr("Removing…");
            return Tr.tr("Working…");
        }
        if (id === "scheduling" && Scheduling.state === "working")
            return Scheduling.ruleInstalled ? Tr.tr("Removing…") : Tr.tr("Installing…");
        return "";
    }

    // Whether installing it can be done right now
    function available(id: string): bool {
        if (id === "scheduling")
            return Scheduling.available && !Scheduling.busy;
        if (id === "wormhole")
            return !Wormhole.busy;
        if (id === "loginscreen")
            return !LoginScreen.busy;
        return true;
    }

    function setInstalled(id: string, on: bool): void {
        switch (id) {
        case "snow":
            GlobalConfig.plugins.snow.enabled = on;
            break;
        case "lights":
            GlobalConfig.plugins.lights.enabled = on;
            break;
        case "dragselect":
            GlobalConfig.plugins.dragSelect.enabled = on;
            break;
        case "supergfxctl":
            GlobalConfig.plugins.supergfxctl.enabled = on;
            break;
        case "scheduling":
            if (on)
                Scheduling.apply();
            else
                Scheduling.remove();
            break;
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
        case "wormhole":
            if (on)
                Wormhole.install();
            else
                Wormhole.remove();
            break;
        case "loginscreen":
            if (on)
                LoginScreen.install();
            else
                LoginScreen.remove();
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
    }
}
