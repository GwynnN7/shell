pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.utils

// NOTE(fork): the plugins that live outside the shell, in novae-dots/plugins. Each is a folder with a
// plugin.json saying what it is and which of its files go where; scripts/caelestia-plugins.py fetches,
// installs and removes them, and this keeps the result and starts what is installed. One can also be
// added from anybody else's repository, and is then only updated from there.
//
// Nothing in the shell knows a plugin by name, beyond where to put what it had before it moved out.
// The places one can add to are slots: some hold an item that is drawn there
// (components/plugins/PluginSlot.qml), and the ones in objectSlots an object describing what to add.
// CONTRIBUTING.md in that repository lists them all, with what each is handed or has to have.
Singleton {
    id: root

    // The version of all that, which goes up when there is more a plugin can do. One asking for a newer
    // version than this is not started
    readonly property int api: 4

    readonly property string script: Quickshell.shellPath("scripts/caelestia-plugins.py")

    // Manifests, as plugin.json has them: installed ones with `dir`, `rev` and `local` added, and
    // what the repository offers with `rev`
    property var installed: []
    property var catalog: []
    // Whether installed and catalog have been read at least once, and whether that has been tried
    property bool loaded
    property bool settled
    property string errorText

    // What is in the repository somebody asked to add from (see probe()), as manifests with a `source`,
    // and `taken` when the name cannot be used
    property var found: []
    property string probeError
    readonly property bool probing: [job, ...queue].some(j => j?.[0] === "probe")

    // The job running now, and the ones after it: [action, id, ...anything else it is given]
    property var job: null
    property var queue: []
    // Plugins just installed, whose service is still to be asked to set itself up
    property var toSetUp: ({})

    // ...and the ones whose buttons and menu entries are still to be put out
    property var fresh: ({})

    // The slots that hold an object rather than something drawn, and where the objects are kept
    readonly property var objectSlots: ({
            launcher: "launchers",
            action: "actions",
            activity: "activities",
            sidebar: "sidebars",
            widget: "widgets",
            card: "cards",
            panel: "panels",
            page: "pages",
            mediaPanel: "mediaPanels",
            dashboardTab: "dashboardTabs",
            audio: "audioRoutes",
            batteries: "batteries",
            player: "players",
            share: "shares"
        })
    // What a card was called in the utilities panel's order before it was a plugin's
    readonly property var formerCards: ({
            phone: "phoneShare"
        })
    // Each running plugin's service and objects, by plugin id
    property var services: ({})
    property var launchers: ({})
    property var actions: ({})
    property var activities: ({})
    property var sidebars: ({})
    property var widgets: ({})
    property var cards: ({})
    property var panels: ({})
    property var pages: ({})
    property var mediaPanels: ({})
    property var dashboardTabs: ({})
    property var audioRoutes: ({})
    property var batteries: ({})
    property var players: ({})
    property var shares: ({})
    // Everywhere a file can be sent from the shell, as [{ id, name, icon, send(urls) }]
    readonly property var shareTargets: [].concat(...Object.values(shares).map(s => Array.from(s.targets ?? [])))
    // What went wrong loading one, by plugin id
    property var failures: ({})

    readonly property bool busy: job !== null
    // Whether the repository is being asked for newer versions, and the installed ones it has one of
    readonly property bool checking: [job, ...queue].some(j => j?.[0] === "refresh")
    readonly property var outdated: installed.filter(p => hasUpdate(p.id))
    readonly property var running: installed.filter(p => p.api <= root.api)
    // Everything there is to show, installed or not
    readonly property var known: [...installed, ...catalog.filter(c => !installed.some(p => p.id === c.id))]

    // A manifest's text in the user's language, where the shell's catalogues happen to have it. The
    // mark is what trMarked() looks for, and plain text would come back as it is
    function text(source: string): string {
        return source ? Tr.trMarked(`\u0001${source}`) : "";
    }

    function find(id: string): var {
        return known.find(p => p.id === id) ?? null;
    }

    function installedOne(id: string): var {
        return installed.find(p => p.id === id) ?? null;
    }

    function isInstalled(id: string): bool {
        return installedOne(id) !== null;
    }

    function hasUpdate(id: string): bool {
        const mine = installedOne(id);
        if (!mine || mine.local)
            return false;
        // One from elsewhere is only ever updated from there, even if the store gets one of that name
        const latest = mine.source ? mine.latest : catalog.find(p => p.id === id)?.rev;
        return !!latest && latest !== mine.rev;
    }

    // Whether this shell is new enough for it
    function supported(id: string): bool {
        return (find(id)?.api ?? 0) <= api;
    }

    // What is being done to it, as the label for its button, or ""
    function progress(id: string): string {
        const mine = [job, ...queue].find(j => j?.[1] === id);
        if (mine)
            return mine[0] === "remove" ? Tr.tr("Removing…") : isInstalled(id) ? Tr.tr("Updating…") : Tr.tr("Installing…");
        return services[id]?.progress ?? "";
    }

    function fileUrl(id: string, file: string): string {
        const dir = installedOne(id)?.dir;
        return dir && file ? `file://${dir.split("/").map(encodeURIComponent).join("/")}/${file.split("/").map(encodeURIComponent).join("/")}` : "";
    }

    // The ids of the running plugins that put something in a slot
    function inSlot(slot: string): list<string> {
        return running.filter(p => p.provides[slot]).map(p => p.id);
    }

    function slotUrl(id: string, slot: string): string {
        return fileUrl(id, installedOne(id)?.provides[slot] ?? "");
    }

    // The launcher command a typed word belongs to, if a plugin has it
    function launcherFor(command: string): var {
        return command ? Object.values(launchers).find(l => l.command === command) ?? null : null;
    }

    function actionFor(command: string): var {
        return command ? Object.values(actions).find(a => a.command === command) ?? null : null;
    }

    // The ids of the plugins whose action is offered somewhere: "launcher", "menu" or "utilities"
    function actionsIn(place: string): list<string> {
        return Object.keys(actions).filter(id => actions[id].places?.includes(place) ?? true);
    }

    // An action just installed is put where it can be found, without a trip to rearrange either list
    function placeAction(id: string): void {
        const lists = {
            menu: GlobalConfig.background.deskMenu,
            utilities: GlobalConfig.utilities.quickToggles
        };
        for (const place in lists) {
            if (!actionsIn(place).includes(id))
                continue;
            const at = lists[place].values.findIndex(e => e.id === id);
            if (at >= 0)
                lists[place].at(at).enabled = true;
            else
                lists[place].insert({
                    id: id,
                    enabled: true
                });
        }
    }

    // Whether an activity has a file for a place, "bubble" for the notch or "bar" for the taskbar: one
    // without is kept out of it. An empty url is still true in JavaScript, so it is compared as text
    function activityHas(id: string, place: string): bool {
        return String(activities[id]?.[place] ?? "") !== "";
    }

    // An activity gets an entry in the bar, by the download ring, for when the notch cannot show it.
    // Only the once: after that taking it out of the bar is a choice
    function placeActivity(id: string): void {
        if (placed.ids.includes(id))
            return;
        const entries = GlobalConfig.bar.entries;
        const ids = entries.values.map(e => e.id);
        if (!ids.includes(id)) {
            const entry = {
                id: id,
                enabled: true
            };
            const before = ["downloads", "timer", "tray", "clock", "statusIcons", "power"].map(e => ids.indexOf(e)).find(i => i >= 0);
            if (before === undefined)
                entries.insert(entry);
            else
                entries.insert(entry, before);
        }
        placed.ids = [...placed.ids, id];
    }

    // A card goes at the end of the utilities panel, or where the one it had while it was part of the
    // shell was. Taking it out is removing the plugin, so there is nothing to remember
    function placeCard(id: string): void {
        const order = GlobalConfig.utilities.cards.order;
        const ids = order.values.map(e => e.id);
        if (ids.includes(id))
            return;
        const card = {
            id: id,
            size: "normal"
        };
        const former = ids.indexOf(formerCards[id]);
        if (former >= 0)
            order.insert(card, former);
        else
            order.insert(card);
    }

    function refresh(): void {
        enqueue("refresh", "");
    }

    function install(id: string): void {
        if (!isInstalled(id)) {
            toSetUp[id] = true;
            fresh[id] = true;
        }
        enqueue("install", id);
    }

    // Downloads someone's repository to see what is in it, without installing or running any of it
    function probe(url: string): void {
        found = [];
        probeError = "";
        if (url.trim())
            enqueue("probe", url.trim());
    }

    function forgetFound(): void {
        found = [];
        probeError = "";
    }

    // Installs one of those, as it was when it was shown
    function add(plugin: var): void {
        toSetUp[plugin.id] = true;
        fresh[plugin.id] = true;
        enqueue("add", plugin.id, [plugin.source.url, plugin.source.commit]);
    }

    function update(id: string): void {
        enqueue("install", id);
    }

    // A plugin that put something on the system takes it off again first, and stays if that fails or
    // is called off
    function remove(id: string): void {
        if (installedOne(id)?.local)
            return;
        const service = services[id];
        if (typeof service?.teardown === "function")
            service.teardown(ok => {
                if (ok)
                    root.enqueue("remove", id);
            });
        else
            enqueue("remove", id);
    }

    function enqueue(action: string, id: string, extra: var): void {
        if ([job, ...queue].some(j => j?.[0] === action && j?.[1] === id))
            return;
        queue = [...queue, [action, id, ...(extra ?? [])]];
        next();
    }

    function next(): void {
        if (job || queue.length === 0)
            return;
        job = queue[0];
        queue = queue.slice(1);
        errorText = "";
        proc.command = ["python3", script, ...job.filter(a => a !== "")];
        proc.running = true;
    }

    function finish(output: string): void {
        const [action, id] = job;
        // An update is an install over the one already there
        const updating = action === "install" && isInstalled(id);
        let result = null;
        try {
            result = JSON.parse(output.trim().split("\n").pop());
        } catch (e) {
            errorText = Tr.tr("Could not read the plugins. Is python3 installed?");
        }
        if (result) {
            errorText = result.error;
            catalog = result.catalog;
            // Only when it changed: everything a plugin draws hangs off this. A new version gets a
            // fresh start, whatever was wrong with the last one
            if (JSON.stringify(result.installed) !== JSON.stringify(installed)) {
                const left = Object.assign({}, failures);
                delete left[id];
                failures = left;
                installed = result.installed;
            }
            loaded = true;
        }

        settled = true;

        // Shown where the address was typed. It is not the store that could not be reached
        if (action === "probe") {
            found = result?.found ?? [];
            probeError = errorText;
            errorText = "";
            job = null;
            next();
            return;
        }

        const name = text((find(id) ?? found.find(p => p.id === id))?.name ?? id);
        if (errorText) {
            delete toSetUp[id];
            delete fresh[id];
            console.warn(lc, `${action} ${id}: ${errorText}`);
            if (id)
                Toaster.toast(action === "remove" ? Tr.tr("%1 not removed").arg(name) : updating ? Tr.tr("%1 not updated").arg(name) : Tr.tr("%1 not installed").arg(name), errorText, "error", Toast.Error);
            // Said in the toast, and nothing to do with the store either
            if (action === "add")
                errorText = "";
        } else if (action === "remove") {
            Toaster.toast(Tr.tr("%1 removed").arg(name), Tr.tr("Its settings are kept for next time"), "extension_off", Toast.Info);
        } else if (updating) {
            Toaster.toast(Tr.tr("%1 updated").arg(name), "", find(id)?.icon ?? "extension", Toast.Success);
        } else if ((action === "install" || action === "add") && typeof services[id]?.setUp !== "function") {
            Toaster.toast(Tr.tr("%1 installed").arg(name), "", find(id)?.icon ?? "extension", Toast.Success);
        }

        job = null;
        next();
    }

    function fail(id: string, message: string): void {
        console.warn(lc, `${id} did not load: ${message}`);
        failures = Object.assign({}, failures, {
            [id]: message.trim()
        });
    }

    // Makes the object in one of a plugin's files, or says why it could not
    function make(id: string, url: string, parent: QtObject): var {
        const comp = Qt.createComponent(url);
        const object = comp.status === Component.Ready ? comp.createObject(parent) : null;
        if (!object)
            fail(id, comp.errorString() || url);
        return object;
    }

    function register(kind: string, id: string, object: var): void {
        const next = Object.assign({}, root[kind]);
        if (object)
            next[id] = object;
        else
            delete next[id];
        root[kind] = next;

        if (!object)
            return;
        if (kind === "activities") {
            placeActivity(id);
        } else if (kind === "cards") {
            placeCard(id);
        } else if (kind === "actions" && fresh[id]) {
            delete fresh[id];
            placeAction(id);
        }
    }

    // The first start after plugins moved out of the shell installs the ones that were on, and is a
    // plain list after that
    Component.onCompleted: enqueue("migrate", "")

    LoggingCategory {
        id: lc

        name: "caelestia.qml.plugins"
        defaultLogLevel: LoggingCategory.Info
    }

    Process {
        id: proc

        stdout: StdioCollector {
            id: out
        }
        stderr: SplitParser {
            onRead: line => console.warn(lc, line)
        }
        onExited: root.finish(out.text)
    }

    Variants {
        model: root.running.filter(p => p.service).map(p => p.id)

        Holder {
            kind: "services"
            file: root.installedOne(modelData)?.service ?? ""
            onObjectChanged: {
                if (!object || !root.toSetUp[modelData])
                    return;
                delete root.toSetUp[modelData];
                object.setUp?.();
            }
        }
    }

    Variants {
        // Both in the one string, since an object would be a new one each time this is worked out
        model: [].concat(...Object.keys(root.objectSlots).map(slot => root.inSlot(slot).map(id => `${slot}/${id}`)))

        Holder {
            readonly property string slot: modelData.split("/")[0]

            pluginId: modelData.split("/")[1]
            kind: root.objectSlots[slot]
            file: root.installedOne(pluginId)?.provides[slot] ?? ""
        }
    }

    // Which activities have had their entry put in the bar
    FileView {
        path: `${Paths.state}/plugins.json`
        blockLoading: true
        printErrors: false
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: placed

            property list<string> ids: []
        }
    }

    component Holder: Scope {
        id: holder

        required property string modelData
        required property string kind
        property string pluginId: modelData
        required property string file
        readonly property string url: root.fileUrl(pluginId, file)
        property var object: null
        property bool ready

        function load(): void {
            const old = object;
            // Done before the new version starts, where the two would get in each other's way
            old?.stop?.();
            object = url ? root.make(pluginId, url, holder) : null;
            root.register(kind, pluginId, object);
            old?.destroy();
        }

        Component.onCompleted: {
            ready = true;
            load();
        }
        // Told to stop when its plugin has been removed, but not when the shell is only closing
        Component.onDestruction: {
            if (!root.running.some(p => p.id === pluginId))
                object?.stop?.();
            root.register(kind, pluginId, null);
        }
        onUrlChanged: if (ready)
            load()
    }
}
