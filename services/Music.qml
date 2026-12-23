pragma Singleton

import QtQuick
import Quickshell
import qs.services

// NOTE(fork): the in-shell player, as everything that shows what is playing sees it. The player itself
// is the music plugin (novae-dots/plugins), which hands its own over through the "player" slot; without
// one, this is a player with nothing in it, so nobody asking has to know whether there is one
Singleton {
    id: root

    readonly property var player: Object.values(Plugins.players)[0]?.player ?? null
    readonly property bool available: player !== null

    readonly property bool playing: player?.playing ?? false
    // Paused only a moment ago still counts, and when it last made a sound
    readonly property bool recentlyPlaying: player?.recentlyPlaying ?? false
    readonly property real lastPlayedAt: player?.lastPlayedAt ?? 0

    readonly property bool hasTrack: player?.hasTrack ?? false
    readonly property string title: player?.title ?? ""
    readonly property string artist: player?.artist ?? ""
    readonly property string album: player?.album ?? ""
    readonly property string coverPath: player?.coverPath ?? ""
    readonly property string currentFile: player?.currentFile ?? ""
    readonly property string fileName: player?.fileName ?? ""
    readonly property real duration: player?.duration ?? 0
    readonly property real position: player?.position ?? 0
    readonly property var tags: player?.tags ?? ({})

    readonly property var queue: player?.queue ?? []
    readonly property bool shuffle: player?.shuffle ?? false
    // "off", "one" or "all"
    readonly property string repeatMode: player?.repeatMode ?? "off"
    readonly property real volume: player?.volume ?? 1

    function togglePlaying(): void {
        player?.togglePlaying();
    }

    function next(): void {
        player?.next();
    }

    function previous(): void {
        player?.previous();
    }

    function seek(seconds: real): void {
        player?.seek(seconds);
    }

    function toggleShuffle(): void {
        if (player)
            player.shuffle = !player.shuffle;
    }

    function cycleRepeat(): void {
        player?.cycleRepeat();
    }

    function setVolume(value: real): void {
        player?.setVolume(value);
    }

    function ensureTags(): void {
        player?.ensureTags?.();
    }
}
