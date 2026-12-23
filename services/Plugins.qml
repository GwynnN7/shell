pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n

// NOTE(fork): the plugins that live outside the shell, in novae-dots/plugins. Each is a folder with a
// plugin.json saying what it is and which of its files go where; scripts/caelestia-plugins.py fetches,
// installs and removes them, and this keeps the result and starts what is installed.
//
// Nothing in the shell knows a plugin by name. The places one can add to are the slots
// (components/plugins/PluginSlot.qml draws them) and the launcher's commands; CONTRIBUTING.md in
// that repository lists both, with what each is handed.
Singleton {
    id: root

    // The version of all that. A plugin asking for a newer one is not started; going up by one means
    // plugins written for the last one may not work
    readonly property int api: 1

    readonly property string script: Quickshell.shellPath("scripts/caelestia-plugins.py")

    // Manifests, as plugin.json has them: installed ones with `dir`, `rev` and `local` added, and
    // what the repository offers with `rev`
    property var installed: []
    property var catalog: []
    // Whether installed and catalog have been read at least once
    property bool loaded
    property string errorText

    // The job running now, and the ones after it: [action, id]
    property var job: null
    property var queue: []
    // Plugins just installed, whose service is still to be asked to set itself up
    property var toSetUp: ({})

    // Each running plugin's service and launcher command, by plugin id
    property var services: ({})
    property var launchers: ({})
    // What went wrong loading one, by plugin id
    property var failures: ({})

    readonly property bool busy: job !== null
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
        const theirs = catalog.find(p => p.id === id);
        return !!mine && !mine.local && !!theirs && theirs.rev !== mine.rev;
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
        return Object.values(launchers).find(l => l.command === command) ?? null;
    }

    function refresh(): void {
        enqueue("refresh", "");
    }

    function install(id: string): void {
        if (!isInstalled(id))
            toSetUp[id] = true;
        enqueue("install", id);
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

    function enqueue(action: string, id: string): void {
        if ([job, ...queue].some(j => j?.[0] === action && j?.[1] === id))
            return;
        queue = [...queue, [action, id]];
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

        const name = text(find(id)?.name ?? id);
        if (errorText) {
            delete toSetUp[id];
            console.warn(lc, `${action} ${id}: ${errorText}`);
            if (id)
                Toaster.toast(action === "remove" ? Tr.tr("%1 not removed").arg(name) : Tr.tr("%1 not installed").arg(name), errorText, "error", Toast.Error);
        } else if (action === "remove") {
            Toaster.toast(Tr.tr("%1 removed").arg(name), Tr.tr("Its settings are kept for next time"), "extension_off", Toast.Info);
        } else if (action === "install" && typeof services[id]?.setUp !== "function") {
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
        model: root.inSlot("launcher")

        Holder {
            kind: "launchers"
            file: root.installedOne(modelData)?.provides.launcher ?? ""
        }
    }

    component Holder: Scope {
        id: holder

        required property string modelData
        required property string kind
        required property string file
        readonly property string url: root.fileUrl(modelData, file)
        property var object: null
        property bool ready

        function load(): void {
            const old = object;
            object = url ? root.make(modelData, url, holder) : null;
            root.register(kind, modelData, object);
            old?.destroy();
        }

        Component.onCompleted: {
            ready = true;
            load();
        }
        Component.onDestruction: root.register(kind, modelData, null)
        onUrlChanged: if (ready)
            load()
    }
}
