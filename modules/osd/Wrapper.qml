pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property bool sidebarOrSessionVisible

    property bool hovered
    readonly property Brightness.Monitor monitor: Brightness.getMonitorForScreen(root.screen)
    readonly property bool shouldBeActive: screenState.osd && Config.osd.enabled && !(screenState.utilities && Config.utilities.enabled)
    property real offsetScale: shouldBeActive ? 0 : 1
    property real sidebarOffset: sidebarOrSessionVisible ? 12 : 0

    property real volume
    property bool muted
    property bool playerMode
    property real playerVolume
    property bool playerMuted
    property real playerMaxVolume: 1
    property real sourceVolume
    property bool sourceMuted
    property real brightness

    function show(): void {
        screenState.osd = true;
        timer.restart();
    }

    Component.onCompleted: {
        volume = Audio.volume;
        muted = Audio.muted;
        sourceVolume = Audio.sourceVolume;
        sourceMuted = Audio.sourceMuted;
        brightness = root.monitor?.brightness ?? 0;
    }

    visible: offsetScale < 1
    anchors.rightMargin: (-implicitWidth - 5 - sidebarOffset) * offsetScale
    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight
    opacity: 1 - offsetScale

    onVisibleChanged: {
        if (!visible)
            playerMode = false;
    }

    Behavior on offsetScale {
        Anim {}
    }

    Connections {
        function onMutedChanged(): void {
            root.playerMode = false;
            root.show();
            root.muted = Audio.muted;
        }

        function onVolumeChanged(): void {
            root.playerMode = false;
            root.show();
            root.volume = Audio.volume;
        }

        function onVolumeLimitReached(): void {
            root.playerMode = false;
            root.show();
        }

        function onSourceMutedChanged(): void {
            root.show();
            root.sourceMuted = Audio.sourceMuted;
        }

        function onSourceVolumeChanged(): void {
            root.show();
            root.sourceVolume = Audio.sourceVolume;
        }

        target: Audio
    }

    Connections {
        function onPlayerVolumeChanged(volume: real, muted: bool, maxVolume: real): void {
            root.playerMode = true;
            root.playerVolume = volume;
            root.playerMuted = muted;
            root.playerMaxVolume = maxVolume;
            root.show();
        }

        target: Players
    }

    Connections {
        function onBrightnessChanged(): void {
            root.show();
            root.brightness = root.monitor?.brightness ?? 0;
        }

        target: root.monitor
    }

    Timer {
        id: timer

        interval: root.Config.osd.hideDelay
        onTriggered: {
            if (!root.hovered)
                root.screenState.osd = false;
        }
    }

    Loader {
        id: content

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left

        asynchronous: true
        active: root.shouldBeActive || root.visible

        sourceComponent: Content {
            // The content itself keeps its normal (unmirrored) layout
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true
            monitor: root.monitor
            screenState: root.screenState
            volume: root.volume
            muted: root.muted
            playerMode: root.playerMode
            playerVolume: root.playerVolume
            playerMuted: root.playerMuted
            playerMaxVolume: root.playerMaxVolume
            sourceVolume: root.sourceVolume
            sourceMuted: root.sourceMuted
            brightness: root.brightness
        }
    }
}
