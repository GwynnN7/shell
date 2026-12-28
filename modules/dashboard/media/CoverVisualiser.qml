pragma ComponentBehavior: Bound

import QtQuick
import M3Shapes
import Caelestia
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.Services
import qs.components
import qs.components.widgets
import qs.services

Item {
    id: root

    required property MediaSource source
    property bool active: true

    readonly property real centerX: width / 2
    readonly property real centerY: height / 2
    readonly property real spacing: Tokens.spacing.medium
    readonly property real maxMagnitude: (implicitWidth - cover.implicitWidth) / 2 - spacing

    readonly property int barCount: GlobalConfig.services.visualiserBars
    readonly property real barStrokeWidth: 360 / barCount - Tokens.spacing.small / 4
    readonly property bool roundCap: Tokens.rounding.scale !== 0
    // The bars read these snapshots rather than the analyser and the cover's rotation directly. Reading those
    // straight made every bar recompute (and the whole ring be rebuilt) on each analyser update and on every frame
    // of the cover's spin; the timer refreshes the levels at the shared decorative rate, and the edge distances only
    // when the cover has turned far enough for them to differ.

    property var levels: Array(barCount).fill(1e-2)

    property var edges: Array(barCount).fill(0)

    property real edgesAt: -1000

    function refreshEdges(): void {
        const rot = cover.shape.rotation;
        if (Math.abs(rot - edgesAt) < 3 && edges.length === barCount)
            return;

        edgesAt = rot;
        const next = new Array(barCount);
        for (let i = 0; i < barCount; i++)
            next[i] = cover.shape.distanceAtAngle(i * 360 / barCount + 90) + spacing + (360 / barCount - root.Tokens.spacing.small / 4) / 2;
        edges = next;
    }

    ServiceRef {
        service: !root.active || PowerSaving.pauseVisualisers || !PowerSaving.animations ? null : Audio.cava
    }

    Timer {
        interval: PowerSaving.frameMs
        repeat: true
        triggeredOnStart: true
        running: root.active && root.visible
        onTriggered: {
            root.refreshEdges();

            const live = !PowerSaving.pauseVisualisers && PowerSaving.animations;
            const values = Audio.cava.values;
            const next = new Array(root.barCount);
            for (let i = 0; i < root.barCount; i++)
                next[i] = live ? Math.max(1e-2, Math.min(1, values[i] ?? 0)) : 1e-2;
            root.levels = next;
        }
    }

    // Render radial bars as rotated rectangles instead of Shape.CurveRenderer, which
    // allocates a new offscreen curve texture on every visualiser frame update
    Repeater {
        model: root.barCount

        Item {
            id: bar

            required property int index
            readonly property real value: root.levels[index] ?? 1e-2
            readonly property real shapeEdgeDist: root.edges[index] ?? 0

            x: root.centerX
            y: root.centerY
            rotation: index * 360 / root.barCount

            Rectangle {
                x: bar.shapeEdgeDist - root.barStrokeWidth / 2
                y: -root.barStrokeWidth / 2
                width: bar.value * root.maxMagnitude + root.barStrokeWidth
                height: root.barStrokeWidth
                radius: root.roundCap ? height / 2 : 0
                antialiasing: true
                color: Colours.palette.primary

                Behavior on color {
                    CAnim {}
                }
            }
        }
    }

    CoverArt {
        id: cover

        anchors.centerIn: parent
        shape.shape: MaterialShape.Cookie9Sided
        source: root.source.coverSource
        spinning: root.active && root.source.isPlaying
        implicitWidth: Tokens.sizes.dashboard.mediaCoverArtSize
        implicitHeight: Tokens.sizes.dashboard.mediaCoverArtSize
    }
}
