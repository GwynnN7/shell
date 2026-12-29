pragma ComponentBehavior: Bound

import QtQuick
import Caelestia
import Caelestia.Config
import Caelestia.Multimedia
import Caelestia.Scheme
import Caelestia.Shaders
import Caelestia.State
import qs.services

Item {
    id: root

    readonly property transitionShader shader: {
        CUtils.dependency(Config.background.wallpaperTransition);
        let transition = CUtils.enumToString(Config.background, "wallpaperTransition");
        if (!transition)
            return Shaders.crossfade;

        transition = transition[0].toLowerCase() + transition.slice(1);
        return Shaders[transition] ?? Shaders.crossfade;
    }

    property string source: Wallpapers.current
    property Item fromCapture: null
    property real transitionProgress: 1
    property bool transitioning: false
    // Freezes a live wallpaper without changing whether it is set to play, for game mode and
    // Power Saver; the preview in the settings stays live
    property bool paused
    // Whether anything is looking at the wallpaper at all: a fullscreen window or the lock screen
    // over it means the video can stop decoding
    property bool playing: true
    // NOTE(fork): the first picture has been decoded and is on screen (for the desktop's start-up
    // reveal, modules/background/Background.qml)
    readonly property bool ready: wallpaperVisual.ready

    signal captureRequested()

    onSourceChanged: {
        // Still loading behind the last captured frame: keep that frame up and load the new one instead
        if (source && !wallpaperVisual.ready && root.fromCapture && root.transitionProgress < 1) {
            transitionAnim.stop();
            wallpaperVisual.source = source;
            return;
        }

        // Assign directly on initial load when there is no previous frame to blend from
        if (!wallpaperVisual.source || !source || !wallpaperVisual.ready) {
            transitionAnim.stop();
            root.transitioning = false;
            root.fromCapture = null;
            root.transitionProgress = 1;
            wallpaperVisual.source = source;
            return;
        }

        transitionAnim.stop();
        root.transitioning = true;
        if (transitionRig.item)
            root.captureRequested();
    }

    Component.onCompleted: wallpaperVisual.source = source

    NumberAnimation on transitionProgress {
        id: transitionAnim

        running: false
        duration: root.shader.duration * Tokens.anim.durations.scale
        easing: root.shader.easing
        to: 1

        onFinished: {
            if (root.transitionProgress >= 1) {
                root.fromCapture = null;
                root.transitioning = false;
                Qt.callLater(() => CUtils.releaseWindowResources(root));
            }
        }
    }

    // Named wallpaperVisual so ShaderEffectSource.live inside transitionRig never shadows it
    Visual {
        id: wallpaperVisual

        anchors.fill: parent
        playing: PersistentState.wallpaperPlaying && root.playing && !root.paused
        playbackRate: PersistentState.wallpaperSpeed
        // Release video surfaces immediately when paused or hidden
        unloadDelay: root.paused || !root.playing ? 0 : 10000
        animate: false
        // Rasterize into an offscreen layer only while a transition shader samples it
        layer.enabled: root.transitioning || root.transitionProgress < 1

        onReadyChanged: {
            if (ready && source === root.source && root.transitionProgress < 1)
                transitionAnim.start();
        }
    }

    // Instantiate transition capture FBOs and shader only during an active wallpaper swap
    Loader {
        id: transitionRig

        anchors.fill: parent
        active: root.transitioning || root.transitionProgress < 1

        sourceComponent: Item {
            id: rig

            property ShaderEffectSource currentCapture: capture1

            function startCapture(): void {
                if (root.transitionProgress < 1 && effectLoader.item) {
                    currentCapture = currentCapture === capture1 ? capture2 : capture1;
                    currentCapture.sourceItem = effectLoader.item;
                } else {
                    currentCapture.sourceItem = wallpaperVisual;
                }

                currentCapture.visible = true;
                currentCapture.scheduleUpdate();
            }

            Connections {
                function onCaptureRequested(): void {
                    rig.startCapture();
                }

                target: root
            }

            ShaderEffectSource {
                id: capture1

                anchors.fill: parent
                live: false
                visible: false

                onScheduledUpdateCompleted: {
                    visible = false;
                    root.fromCapture = capture1;
                    capture2.sourceItem = null;
                    root.transitionProgress = 0;
                    wallpaperVisual.source = root.source;
                    if (wallpaperVisual.ready)
                        transitionAnim.start();
                }
            }

            ShaderEffectSource {
                id: capture2

                anchors.fill: parent
                live: false
                visible: false

                onScheduledUpdateCompleted: {
                    visible = false;
                    root.fromCapture = capture2;
                    capture1.sourceItem = null;
                    root.transitionProgress = 0;
                    wallpaperVisual.source = root.source;
                    if (wallpaperVisual.ready)
                        transitionAnim.start();
                }
            }

            Loader {
                id: effectLoader

                anchors.fill: parent
                active: root.fromCapture !== null && root.transitionProgress < 1

                sourceComponent: ShaderEffect {
                    property Item from: root.fromCapture
                    property Item to: wallpaperVisual
                    property real progress: root.transitionProgress

                    anchors.fill: parent
                    vertexShader: Shaders.passthrough
                    fragmentShader: root.shader.url
                }
            }
        }
    }
}
