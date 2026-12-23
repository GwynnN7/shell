pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// NOTE(fork): the notch's build bubble (modules/notch/BuildSegment.qml), drawn in the bar while the
// notch is not showing it - the same fallback the download ring takes, and beside it. A ring filling
// against how long a build usually takes while one runs, then a tick or a cross once it is done.
// Clicking it opens the build in the browser; hovering it says which one it is.
StyledRect {
    id: root

    readonly property bool running: Builds.running
    readonly property bool known: Builds.progress >= 0
    readonly property color accent: Builds.failed(Builds.latest) ? Colours.palette.error : Colours.palette.primary
    readonly property int size: Tokens.sizes.bar.innerWidth

    implicitWidth: root.size
    implicitHeight: root.size

    color: Colours.tPalette.surfaceContainer
    radius: Tokens.rounding.full

    CircularProgress {
        id: ring

        anchors.fill: parent
        anchors.margins: Tokens.padding.extraSmall / 2

        visible: root.running
        strokeWidth: 3
        // A quarter arc to turn while there is nothing to judge the build's length by
        value: root.known ? Builds.progress : 0.25
        fgColour: root.accent
        bgColour: Qt.alpha(Colours.palette.outlineVariant, 0.6)

        RotationAnimator on rotation {
            // Only spin while a build is running: a running animator redraws the window every frame
            running: root.running && root.visible && !root.known && PowerSaving.animations
            loops: Animation.Infinite
            from: 0
            to: 360
            duration: 1400
        }

        // The animator leaves the ring wherever it stopped, which would offset a real progress arc
        Binding {
            target: ring
            property: "rotation"
            value: 0
            when: root.known || !PowerSaving.animations
        }
    }

    MaterialIcon {
        anchors.centerIn: parent

        text: root.running ? "rocket_launch" : Builds.statusIcon(Builds.latest)
        color: root.accent
        fill: root.running ? 0 : 1
        fontStyle: Tokens.font.icon.small
    }

    StateLayer {
        radius: Tokens.rounding.full
        color: root.accent

        onClicked: Builds.open(null)
    }
}
