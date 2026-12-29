pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components.misc
import qs.services
import qs.utils
import Quickshell.Io

Singleton {
    id: root

    property string previousSinkName: ""
    // The output the user picked last, and whether it has been put back yet this start
    property string lastOutput
    property bool outputStateLoaded
    property bool outputRestored
    property string previousSourceName: ""

    property list<PwNode> sinks: []
    property list<PwNode> sources: []
    property list<PwNode> streams: []

    readonly property PwNode sink: Pipewire.defaultAudioSink
    // NOTE(fork): plugins the sound goes through on its way out, such as the equalizer: the default sink is
    // then one of their own nodes rather than a device
    readonly property var routes: Object.values(Plugins.audioRoutes)
    // The output device actually in use: while the sound goes through a plugin, the one it hands it on to
    readonly property PwNode outputDevice: {
        const route = routes.find(r => r.isInternal(sink));
        return route ? route.device : sink;
    }
    readonly property bool routesReady: Plugins.settled && !routes.some(r => r.waiting)
    readonly property PwNode source: Pipewire.defaultAudioSource

    readonly property bool muted: !!sink?.audio?.muted
    readonly property real volume: sink?.audio?.volume ?? 0
    // Output counts as muted when it is turned all the way down as well as when the sink itself is muted: muting
    // here is a volume of 0 (see toggleMuted), but something else may still mute the sink
    readonly property bool silent: muted || volume <= 0
    // The level toggleMuted takes the volume back to
    property real volumeBeforeMute: 0

    readonly property bool sourceMuted: !!source?.audio?.muted
    readonly property real sourceVolume: source?.audio?.volume ?? 0

    readonly property alias cava: cava
    readonly property alias beatTracker: beatTracker

    // A tap on the OSD popping it out even when the value doesn't actually move
    signal volumeLimitReached()

    function setVolume(newVolume: real): void {
        if (sink?.ready && sink?.audio) {
            sink.audio.muted = false;
            sink.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    // Mute is the volume at 0 rather than the sink's mute flag, so the slider shows it and moving the slider
    // is enough to undo it. Unmuting goes back to the level it was muted from, or half if there is none
    function toggleMuted(): void {
        if (!(sink?.ready && sink?.audio))
            return;

        const audio = sink.audio;
        if (audio.muted || audio.volume <= 0) {
            audio.muted = false;
            if (audio.volume <= 0)
                audio.volume = Math.min(GlobalConfig.services.maxVolume, root.volumeBeforeMute > 0 ? root.volumeBeforeMute : 0.5);
        } else {
            root.volumeBeforeMute = audio.volume;
            audio.volume = 0;
        }
    }

    // Keybind/scroll-wheel steps, as opposed to setVolume above: these shouldn't un-mute, since
    // stepping volume while muted is "change the level for when I unmute", not "unmute me now"
    function adjustVolume(newVolume: real): void {
        if (sink?.ready && sink?.audio)
            sink.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
    }

    function incrementVolume(amount: real): void {
        if (root.volume >= GlobalConfig.services.maxVolume) {
            root.volumeLimitReached();
            SoundEffects.play("volumeTick");
            return;
        }

        adjustVolume(volume + (amount || GlobalConfig.services.audioIncrement));
        SoundEffects.play("volumeTick");
    }

    function decrementVolume(amount: real): void {
        if (root.volume <= 0) {
            root.volumeLimitReached();
            SoundEffects.play("volumeTick");
            return;
        }

        adjustVolume(volume - (amount || GlobalConfig.services.audioIncrement));
        SoundEffects.play("volumeTick");
    }

    function setSourceVolume(newVolume: real): void {
        if (source?.ready && source?.audio) {
            source.audio.muted = false;
            source.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function toggleSourceMuted(): void {
        if (source?.ready && source?.audio)
            source.audio.muted = !source.audio.muted;
    }

    function incrementSourceVolume(amount: real): void {
        setSourceVolume(sourceVolume + (amount || GlobalConfig.services.audioIncrement));
    }

    function decrementSourceVolume(amount: real): void {
        setSourceVolume(sourceVolume - (amount || GlobalConfig.services.audioIncrement));
    }

    // Makes a device the output: through a plugin the sound goes through, if there is one, otherwise as the default sink itself
    function applyOutput(node: PwNode): void {
        if (routes.some(r => r.choose(node)))
            return;

        Pipewire.preferredDefaultAudioSink = node;
    }

    // What the user picks is remembered, so it is still the output after the shell restarts
    function setAudioSink(newSink: PwNode): void {
        if (!newSink)
            return;

        if (newSink.name !== lastOutput) {
            lastOutput = newSink.name;
            outputSaveTimer.restart();
        }

        // The device already in use: nothing more to change. This matters while the equalizer is on, because the
        // radio buttons in the bar popout report a click on the device they show as selected as soon as it is set,
        // and acting on that would take the default output back from the equalizer
        if (newSink === outputDevice)
            return;

        applyOutput(newSink);
    }

    // Whether it is something a plugin puts the sound through rather than a device. The equalizer's are known by
    // name as well, since PipeWire goes on loading them after the plugin has been removed
    function isInternalNode(node: PwNode): bool {
        return routes.some(r => r.isInternal(node)) || (node?.name ?? "").startsWith("caelestia_eq.");
    }

    // Puts the output the user last picked back once the device is there (and any plugin the sound goes through is
    // ready).
    // Only once per start, so a device chosen afterwards by other means is not overridden
    function restoreOutput(): void {
        if (outputRestored || !outputStateLoaded)
            return;

        const node = sinks.find(s => s.name === lastOutput);
        if (!node || !routesReady)
            return;

        outputRestored = true;
        if (node !== outputDevice)
            applyOutput(node);
    }

    function setAudioSource(newSource: PwNode): void {
        Pipewire.preferredDefaultAudioSource = newSource;
    }

    function cycleNextAudioOutput(): void {
        if (sinks.length === 0)
            return;

        const currentIndex = sinks.findIndex(s => s === outputDevice);
        const nextIndex = (currentIndex + 1) % sinks.length;
        setAudioSink(sinks[nextIndex]);
    }

    function setStreamVolume(stream: PwNode, newVolume: real): void {
        if (stream?.ready && stream?.audio) {
            stream.audio.muted = false;
            stream.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function setStreamMuted(stream: PwNode, muted: bool): void {
        if (stream?.ready && stream?.audio) {
            stream.audio.muted = muted;
        }
    }

    function getStreamVolume(stream: PwNode): real {
        return stream?.audio?.volume ?? 0;
    }

    function getStreamMuted(stream: PwNode): bool {
        return !!stream?.audio?.muted;
    }

    function getStreamName(stream: PwNode): string {
        if (!stream)
            return Tr.trCtx("Unknown", "unknown audio stream");
        // Try application name first, then description, then name
        return stream.properties["application.name"] || stream.description || stream.name || Tr.trCtx("Unknown application", "unknown application audio stream");
    }

    // Match an MPRIS player to its PipeWire audio stream: exact PID / process-tree first,
    // falling back to normalized application metadata when audio comes from an unrelated process.
    function findStreamForPlayer(player): PwNode {
        if (!player || root.streams.length === 0)
            return null;

        const playerPid = Processes.dbusServicePid(player.dbusName ?? "");
        const candidates = [];

        if (playerPid > 0) {
            let bestPidScore = 0;
            for (const stream of root.streams) {
                if (!stream?.ready || !stream?.audio || !stream.isSink)
                    continue;
                const streamPid = Number(stream.properties?.["application.process.id"] ?? 0);
                if (streamPid <= 0)
                    continue;
                const score = streamPid === playerPid ? 200 : Processes.sameProcessTree(streamPid, playerPid) ? 150 : 0;
                if (score > bestPidScore) {
                    bestPidScore = score;
                    candidates.length = 0;
                    candidates.push(stream);
                } else if (score > 0 && score === bestPidScore) {
                    candidates.push(stream);
                }
            }
        }

        const norm = s => (s ?? "").toLowerCase().replace(/[^a-z0-9]/g, "");
        if (candidates.length === 0) {
            const lastSeg = s => {
                const parts = (s ?? "").split(".");
                return norm(parts[parts.length - 1]);
            };
            const rawDbus = (player.dbusName ?? "").replace(/^org\.mpris\.MediaPlayer2\./, "").replace(/\.instance\d+(_\d+)?$/i, "");
            const playerTokens = [];
            for (const t of [norm(player.desktopEntry), lastSeg(player.desktopEntry), norm(player.identity), norm(rawDbus), lastSeg(rawDbus)]) {
                if (t && !playerTokens.includes(t))
                    playerTokens.push(t);
            }
            if (playerTokens.length === 0)
                return null;

            let bestScore = 0;
            for (const stream of root.streams) {
                if (!stream?.ready || !stream?.audio || !stream.isSink)
                    continue;
                const props = stream.properties ?? ({});
                const bin = (props["application.process.binary"] ?? "").replace(/-bin$/i, "");
                const streamTokens = [
                    norm(props["application.icon-name"]),
                    lastSeg(props["application.icon-name"]),
                    norm(props["application.name"]),
                    norm(props["application.id"]),
                    lastSeg(props["application.id"]),
                    norm(bin),
                    norm(stream.description),
                    norm(stream.name)
                ].filter(Boolean);

                let score = 0;
                for (const pt of playerTokens) {
                    for (const st of streamTokens) {
                        if (pt === st)
                            score = Math.max(score, 100);
                        else if (pt.length >= 3 && st.length >= 3 && (pt.includes(st) || st.includes(pt)))
                            score = Math.max(score, 50);
                    }
                }
                if (score > bestScore) {
                    bestScore = score;
                    candidates.length = 0;
                    candidates.push(stream);
                } else if (score > 0 && score === bestScore) {
                    candidates.push(stream);
                }
            }
        }

        if (candidates.length <= 1)
            return candidates[0] ?? null;

        // Disambiguate multiple streams from the same player by track title
        const titleNorm = norm(player.trackTitle);
        if (titleNorm.length >= 4) {
            const titleHit = candidates.find(s => norm(s.properties?.["media.name"]).includes(titleNorm));
            if (titleHit)
                return titleHit;
        }
        return candidates[0];
    }

    function refreshNodes(): void {
        const newSinks = [];
        const newSources = [];
        const newStreams = [];

        for (const node of Pipewire.nodes.values) {
            if (!node.isStream) {
                if (node.isSink) {
                    // The equalizer's virtual sink is not an output device: offering it would
                    // route audio into something with no hardware behind it, and the shell
                    // remembers the pick, so it would stay routed there
                    if (root.isInternalNode(node))
                        continue;

                    newSinks.push(node);
                } else if (node.audio) {
                    newSources.push(node);
                }
            } else if (node.audio && !AudioMirror.isMirrorNode(node)) {
                // The loopbacks playing to extra devices are the shell's own plumbing, kept at the
                // output's level by AudioMirror, so they are not listed as apps with a volume of their own
                newStreams.push(node);
            }
        }

        root.sinks = newSinks;
        root.sources = newSources;
        root.streams = newStreams;
    }

    onRoutesReadyChanged: restoreOutput()
    onSinksChanged: restoreOutput()

    onSinkChanged: {
        if (!sink?.ready)
            return;

        const newSinkName = sink.description || sink.name || Tr.trCtx("Unknown device", "unknown audio device");

        if (previousSinkName && previousSinkName !== newSinkName && GlobalConfig.utilities.toasts.audioOutputChanged)
            Toaster.toast(Tr.tr("Audio output changed"), Tr.tr("Now using: %1").arg(newSinkName), "volume_up");

        previousSinkName = newSinkName;
    }

    onSourceChanged: {
        if (!source?.ready)
            return;

        const newSourceName = source.description || source.name || Tr.trCtx("Unknown device", "unknown audio device");

        if (previousSourceName && previousSourceName !== newSourceName && GlobalConfig.utilities.toasts.audioInputChanged)
            Toaster.toast(Tr.tr("Audio input changed"), Tr.tr("Now using: %1").arg(newSourceName), "mic");

        previousSourceName = newSourceName;
    }

    // Populate immediately: Pipewire.nodes may already be filled by the time this
    // lazily-loaded singleton is created, so onValuesChanged would never fire.
    Component.onCompleted: {
        refreshNodes();
        previousSinkName = sink?.description || sink?.name || Tr.trCtx("Unknown device", "unknown audio device");
        previousSourceName = source?.description || source?.name || Tr.trCtx("Unknown device", "unknown audio device");
    }

    Connections {
        function onValuesChanged(): void {
            root.refreshNodes();
        }

        target: Pipewire.nodes
    }

    FileView {
        id: outputState

        path: `${Paths.state}/audio-output.json`
        printErrors: false
        onLoaded: {
            try {
                const data = JSON.parse(text());
                if (typeof data.output === "string")
                    root.lastOutput = data.output;
            } catch (e) {
                // Nothing saved yet, or unreadable: nothing to put back
            }
            root.outputStateLoaded = true;
            root.restoreOutput();
        }
        onLoadFailed: root.outputStateLoaded = true
    }

    Timer {
        id: outputSaveTimer

        interval: 500
        onTriggered: outputState.setText(JSON.stringify({
            output: root.lastOutput
        }))
    }

    // Always track the current defaults so volume/mute bind even if the lists
    // momentarily lag behind the default node.
    PwObjectTracker {
        objects: [root.sink, root.source, ...root.sinks, ...root.sources, ...root.streams].filter(n => n)
    }

    CavaProvider {
        id: cava

        bars: GlobalConfig.services.visualiserBars
    }

    BeatTracker {
        id: beatTracker
    }

    InternalIpc.Handler {
        function cycleOutput(): void {
            root.cycleNextAudioOutput();
        }

        function volumeUp(): void {
            root.incrementVolume(0);
        }

        function volumeDown(): void {
            root.decrementVolume(0);
        }

        function toggleMute(): void {
            root.toggleMuted();
        }

        function toggleMicMute(): void {
            root.toggleSourceMuted();
        }

        target: "audio"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "volumeUp"
        description: "Raise volume"
        onPressed: root.incrementVolume(0)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "volumeDown"
        description: "Lower volume"
        onPressed: root.decrementVolume(0)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "volumeMute"
        description: "Toggle mute"
        onPressed: root.toggleMuted()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "micMute"
        description: "Toggle microphone mute"
        onPressed: root.toggleSourceMuted()
    }
}
