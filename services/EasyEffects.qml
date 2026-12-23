pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import qs.services

// The equalizer in EasyEffects' output chain, for the dashboard's equalizer when EasyEffects is
// picked as its backend (Nexus -> Plugins -> System-wide equalizer). From caelestia-equalizer by
// DevMagician543.
//
// EasyEffects is spoken to over its control socket by scripts/caelestia-easyeffects.py, one request at a time:
// edits made while one is out are queued, and merged by band. Nothing is read or written unless the
// tab or the settings page asks for it. services/Equalizer.qml has the same properties and functions
// from bandModel down
Singleton {
    id: root

    // Whether the command is there at all, looked up when the settings page asks (checkInstalled)
    property bool installed: false

    readonly property ListModel bandModel: ListModel {}
    readonly property string backendName: "EasyEffects"
    readonly property var presetNames: Equalizer.presetNames
    readonly property bool audible: ready && !bypass && !globalBypass
    readonly property string status: {
        if (root.ready)
            return "";
        switch (root.code) {
        case "":
            return Tr.tr("Checking EasyEffects…");
        case "not-installed":
            return Tr.tr("EasyEffects is not installed");
        case "not-running":
            return Tr.tr("EasyEffects is not running");
        case "plugin-missing":
            return Tr.tr("Equalizer plugin missing");
        case "plugin-not-loaded":
            return Tr.tr("Equalizer plugin not loaded");
        case "no-equalizer":
            return Tr.tr("No equalizer in EasyEffects");
        case "no-response":
            return Tr.tr("EasyEffects is not responding");
        }
        return Tr.tr("Equalizer unavailable");
    }
    // What to do about it
    readonly property string hint: {
        if (root.globalBypass)
            return Tr.tr("Turn off global bypass in EasyEffects to hear the equalizer.");
        if (root.ready || root.code === "")
            return "";
        switch (root.code) {
        case "not-installed":
            return Tr.tr("Install EasyEffects 8.3 or later, or switch back to PipeWire in Nexus → Plugins.");
        case "not-running":
            return Tr.tr("Start EasyEffects, then reconnect.");
        case "plugin-missing":
            return Tr.tr("Install the LSP LV2 plugins (lsp-plugins-lv2), restart EasyEffects, then reconnect.");
        case "plugin-not-loaded":
            return Tr.tr("Restart EasyEffects so it picks up the LSP plugins, then reconnect.");
        case "no-equalizer":
            return Tr.tr("Add an Equalizer to the EasyEffects output chain, then reconnect.");
        }
        return root.detail;
    }

    property bool ready: false
    property bool bypass: false
    property bool globalBypass: false
    property bool busy: false
    property string activePreset
    property int dragging: 0

    // Why it is not ready, as the helper puts it, and anything more it had to say
    property string code
    property string detail

    // Requests waiting for the one that is out, and the band edits not sent yet
    property var pending: []
    property var dirtyBands: ({})
    // Goes up with every edit, so an answer to a request made before the edit is not put over it
    property int revision: 0
    property int requestRevision: 0
    property bool received: false

    function localBands(): var {
        const bands = [];
        for (let i = 0; i < root.bandModel.count; i++) {
            const band = root.bandModel.get(i);
            bands.push({
                frequency: band.frequency,
                gain: band.gain
            });
        }
        return bands;
    }

    function run(args: var): void {
        if (args[0] === "gains") {
            // Edits to the same band replace each other, edits to others are kept
            const previous = root.pending.find(item => item[0] === "gains");
            const changes = Object.assign({}, previous ? JSON.parse(previous[1]) : {}, JSON.parse(args[1]));
            root.pending = [...root.pending.filter(item => item[0] !== "gains"), ["gains", JSON.stringify(changes)]];
        } else if (args[0] === "preset") {
            // A preset replaces every band edit and preset before it
            root.pending = [...root.pending.filter(item => item[0] !== "gains" && item[0] !== "preset"), args];
        } else {
            root.pending = [...root.pending.filter(item => item[0] !== args[0]), args];
        }
        root.dispatchNext();
    }

    function dispatchNext(): void {
        if (root.busy || root.pending.length === 0)
            return;
        const args = root.pending[0];
        root.pending = root.pending.slice(1);
        root.busy = true;
        root.received = false;
        root.requestRevision = root.revision;
        helper.command = ["python3", Quickshell.shellPath("scripts/caelestia-easyeffects.py"), ...args];
        helper.running = true;
    }

    function refresh(): void {
        if (!root.busy && !root.dragging && !saveTimer.running)
            root.run(["snapshot"]);
    }

    function preview(index: int, gain: real): void {
        const rounded = Math.round(gain * 10) / 10;
        if (Math.abs(root.bandModel.get(index).gain - rounded) < 0.05)
            return;
        root.revision++;
        root.bandModel.setProperty(index, "gain", rounded);
        root.dirtyBands = Object.assign({}, root.dirtyBands, {
            [index]: rounded
        });
        root.activePreset = Equalizer.presetFor(root.localBands());
        saveTimer.restart();
    }

    function save(): void {
        saveTimer.stop();
        if (!root.ready || Object.keys(root.dirtyBands).length === 0)
            return;
        const changes = root.dirtyBands;
        root.dirtyBands = ({});
        root.run(["gains", JSON.stringify(changes)]);
    }

    function selectPreset(index: int): void {
        if (!root.ready)
            return;
        saveTimer.stop();
        root.dirtyBands = ({});
        root.revision++;
        const gains = Equalizer.gainsFor(index, root.localBands().map(b => b.frequency));
        for (let i = 0; i < gains.length; i++)
            root.bandModel.setProperty(i, "gain", gains[i]);
        root.activePreset = Equalizer.presetFor(root.localBands());
        root.run(["preset", JSON.stringify(gains)]);
    }

    function setEnabled(on: bool): void {
        root.revision++;
        root.bypass = !on;
        root.run(["enabled", on ? "true" : "false"]);
    }

    function checkInstalled(): void {
        installedProc.running = true;
    }

    function fail(code: string): void {
        root.ready = false;
        root.code = code;
        root.detail = "";
    }

    function apply(result: var): void {
        root.ready = result.ready === true;
        root.code = result.code ?? "";
        root.detail = result.detail ?? "";
        // Something was changed since this was asked for: the bands here are the newer ones
        if (!root.ready || root.revision !== root.requestRevision || root.dragging || root.pending.length > 0 || Object.keys(root.dirtyBands).length > 0)
            return;
        // Set in place where they can be, so a slider keeps its focus
        if (root.bandModel.count !== result.bands.length) {
            root.bandModel.clear();
            root.bandModel.append(result.bands);
        } else {
            result.bands.forEach((band, i) => root.bandModel.set(i, band));
        }
        root.activePreset = Equalizer.presetFor(root.localBands());
        root.bypass = result.bypass;
        root.globalBypass = result.globalBypass;
    }

    Timer {
        id: saveTimer

        interval: 100
        onTriggered: root.save()
    }

    Process {
        id: installedProc

        command: ["sh", "-c", "command -v easyeffects"]
        onExited: exitCode => root.installed = exitCode === 0
    }

    Process {
        id: helper

        stdout: StdioCollector {
            onStreamFinished: {
                root.received = true;
                try {
                    root.apply(JSON.parse(text));
                } catch (e) {
                    root.fail("failed");
                }
            }
        }
        onExited: exitCode => {
            root.busy = false;
            if (exitCode !== 0 || !root.received)
                root.fail("failed");
            if (!root.ready) {
                root.pending = [];
                root.dirtyBands = ({});
                saveTimer.stop();
            } else {
                Qt.callLater(root.dispatchNext);
            }
        }
    }
}
