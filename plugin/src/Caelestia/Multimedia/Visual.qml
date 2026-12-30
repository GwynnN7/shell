pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import Caelestia.Config
import Caelestia.Multimedia

Item {
    id: root

    property alias source: vis.source
    property alias fillMode: vis.fillMode
    property alias playing: vis.playing
    property alias playbackRate: vis.playbackRate
    property alias unloadDelay: vis.unloadDelay
    readonly property alias type: vis.type
    property bool animate: true
    readonly property bool ready: vis.videoReady || frozen || image.status === Image.Ready

    // The player has unloaded and its last frame stays up, until a new frame or source replaces it
    property bool frozen
    // That frame has been copied into the still, so the video surfaces are no longer needed
    property bool stillCaptured

    function startFallback(): void {
        fallback.restart();
    }

    onFrozenChanged: {
        stillCaptured = false;
        // The player unloads as an animation ends, and starting a timer from there upsets Qt's
        if (frozen)
            Qt.callLater(startFallback);
    }

    opacity: !animate || ready ? 1 : 0
    clip: true

    Behavior on opacity {
        NumberAnimation {
            duration: Tokens.anim.durations.expressiveDefaultEffects
            easing: Tokens.anim.expressiveDefaultEffects
        }
    }

    VisualSource {
        id: vis

        videoOutput: videoOut.item
        sizeSource: root

        onPlayerActiveChanged: {
            if (!playerActive && videoReady)
                root.frozen = true;
        }
        onVideoReadyChanged: {
            if (videoReady)
                root.frozen = false;
        }
        onSourceChanged: root.frozen = false
    }

    // Nothing is drawn while the window is covered, so the copy may never happen. The preview takes
    // over then, or the frame is kept if there is no preview
    Timer {
        id: fallback

        interval: 1000
        onTriggered: {
            if (!root.stillCaptured && !vis.playerActive && image.status === Image.Ready)
                root.frozen = false;
        }
    }

    Loader {
        id: videoOut

        x: vis.imageRect.x
        y: vis.imageRect.y
        width: vis.imageRect.width
        height: vis.imageRect.height

        // Keep VideoOutput alive only while the player is loaded, or until its last frame has been
        // copied, so the last VA-API/GL video frame is released
        active: vis.type === VisualSource.Live && (vis.playerActive || (root.frozen && !root.stillCaptured))
        sourceComponent: VideoOutput {
            fillMode: vis.fillMode
            endOfStreamPolicy: VideoOutput.KeepLastFrame
        }
    }

    Image {
        id: image

        x: vis.imageRect.x
        y: vis.imageRect.y
        width: vis.imageRect.width
        height: vis.imageRect.height

        // The preview is another frame of the video, so don't flash it while the last one is copied
        visible: !root.frozen || root.stillCaptured
        source: vis.imagePath
        sourceSize: vis.sourceSize
        asynchronous: true
        autoTransform: true
        fillMode: vis.fillMode
    }

    // Above the preview, which shows again if the copy is lost with the window's resources
    Loader {
        x: vis.imageRect.x
        y: vis.imageRect.y
        width: vis.imageRect.width
        height: vis.imageRect.height

        active: root.frozen
        sourceComponent: ShaderEffectSource {
            sourceItem: videoOut
            live: false

            onScheduledUpdateCompleted: root.stillCaptured = true
            Component.onCompleted: scheduleUpdate()
        }
    }
}
