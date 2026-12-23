pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.Services
import qs.services
import qs.utils
import qs.modules.launcher

Searcher {
    id: root

    // The commands in the default list of actions that plugins took with them when they left the shell:
    // each is only offered while a plugin has it
    readonly property list<string> pluginCommands: ["gpu", "ai", "qrscan", "webcam"]
    readonly property var offered: GlobalConfig.launcher.actions.values.filter(a => isOffered(a))
    // What plugins add that isn't in that list already
    readonly property var fromPlugins: {
        const listed = GlobalConfig.launcher.actions.values.map(a => a.command?.[0] === "autocomplete" ? a.command[1] : a.command?.[0]);
        const found = Object.values(Plugins.launchers).map(l => [l, ["autocomplete", l.command]]);
        for (const id of Plugins.actionsIn("launcher"))
            found.push([Plugins.actions[id], [Plugins.actions[id].command]]);
        return found.filter(([, command]) => command[command.length - 1] && !listed.includes(command[command.length - 1])).map(([from, command]) => ({
                    name: from.name,
                    icon: from.icon,
                    description: from.description,
                    command: command
                }));
    }

    function isOffered(action: var): bool {
        if (!(action.enabled ?? true) || ((action.dangerous ?? false) && !GlobalConfig.launcher.enableDangerousActions))
            return false;

        const completes = action.command?.[0] === "autocomplete";
        const word = completes ? action.command[1] : action.command?.[0];
        if (completes && word === "clip")
            return GlobalConfig.launcher.enableClipboard;
        if (pluginCommands.includes(word))
            return (completes ? Plugins.launcherFor(word) : Plugins.actionFor(word)) !== null;
        return true;
    }

    function transformSearch(search: string): string {
        return search.slice(GlobalConfig.launcher.actionPrefix.length);
    }

    list: variants.instances
    useFuzzy: GlobalConfig.launcher.useFuzzy.actions

    Variants {
        id: variants

        // NOTE(fork): the ones that open a command of the launcher's own, less any whose feature is
        // off, and then the commands plugins add that aren't listed already
        model: [...root.offered, ...root.fromPlugins]

        Action {}
    }

    component Action: QtObject {
        required property var modelData
        readonly property string name: modelData.name ? Tr.trMarked(modelData.name) : Tr.trCtx("Unnamed", "launcher action with no name")
        readonly property string desc: modelData.description ? Tr.trMarked(modelData.description) : Tr.trCtx("No description", "launcher action with no description")
        readonly property string icon: modelData.icon ?? "help_outline"
        readonly property list<string> command: modelData.command ?? []
        readonly property bool enabled: modelData.enabled ?? true
        readonly property bool dangerous: modelData.dangerous ?? false

        function onClicked(list: AppList): void {
            if (command.length === 0)
                return;

            if (command[0] === "autocomplete" && command.length > 1) {
                if (command[1] === "clip" && !GlobalConfig.launcher.enableClipboard) return;
                list.search.text = `${GlobalConfig.launcher.actionPrefix}${command[1]} `;
            } else if (command[0] === "widgets") {
                // Hands the desktop over to its own rearrange mode rather than running anything
                list.screenState.launcher = false;
                list.screenState.deskEditPage = "widgets";
                list.screenState.deskEdit = true;
            } else if (Plugins.actionFor(command[0])) {
                list.screenState.launcher = false;
                Plugins.actionFor(command[0]).run("");
            } else if (command[0] === "colourpicker") {
                list.screenState.launcher = false;
                Quickshell.execDetached(["bash", `${Quickshell.shellDir}/assets/colourpicker.sh`]);
            } else if (["ocr", "lens"].includes(command[0])) {
                list.screenState.launcher = false;
                // Lens ends in a browser, so it is handed the one picked in Nexus → Apps (nothing,
                // when none is, leaves it to xdg-open)
                const extra = command[0] === "lens" ? GlobalConfig.general.apps.browser : [];
                // NOTE(fork): the region is picked with the shell's own region picker, which hands
                // the script a capture of it (see modules/areapicker/AreaPicker.qml)
                ShellState.runRegionTool(command[0], extra);
            } else if (command[0] === "ipc" && command.length > 2) {
                list.screenState.launcher = false;
                InternalIpc.call(command[1], command[2], command.slice(3));
            } else {
                list.screenState.launcher = false;
                if (!SessionManager.exec(command))
                    Quickshell.execDetached(command);
            }
        }
    }
}
