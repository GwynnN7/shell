pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services
import qs.utils
import qs.modules.session as Session

// NOTE(fork): the session menu as it would open, drawn over the shrunken desktop while its page is up in
// the desktop editor (DeskEditor.qml). The real one covers the whole screen and takes the keyboard, so it
// can't be held open beside its settings the way the panels are. This is the same view, which follows
// the pointer but has nothing connected to it: pressing an action does nothing
Item {
    id: root

    required property ShellScreen screen
    required property bool shown

    // The real menu, for the corner it opens in and the frame it is drawn against
    readonly property var menu: ShellState.componentsFor(root.screen)?.rootWindow?.sessionMenu ?? null

    // Up, or still on its way out
    readonly property bool active: motion.active || strip.showing
    readonly property bool classic: Config.session.style === SessionStyle.Classic
    // How far its panel has covered the desktop
    readonly property real cover: motion.panelReveal

    Session.MenuMotion {
        id: motion

        opened: root.shown && Config.session.enabled && !root.classic
    }

    // The classic menu, against the edge it opens from
    StyledRect {
        id: strip

        readonly property bool atLeft: ShellState.componentsFor(root.screen)?.panels?.sessionLeft ?? false
        // Not read back from visible, which is false for as long as what it is in waits on active
        readonly property bool showing: offsetScale < 1
        property real offsetScale: root.shown && Config.session.enabled && root.classic ? 0 : 1

        anchors.verticalCenter: parent.verticalCenter
        x: atLeft ? -width * offsetScale : root.width - width * (1 - offsetScale)
        visible: showing
        implicitWidth: stripContent.implicitWidth
        implicitHeight: stripContent.implicitHeight
        color: Colours.palette.surface
        topLeftRadius: atLeft ? 0 : Tokens.rounding.extraLarge
        bottomLeftRadius: topLeftRadius
        topRightRadius: atLeft ? Tokens.rounding.extraLarge : 0
        bottomRightRadius: topRightRadius

        Behavior on offsetScale {
            Anim {}
        }

        Loader {
            id: stripContent

            active: strip.showing

            sourceComponent: Session.Content {
                screenState: ShellState.forScreen(root.screen)
                interactive: false
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: motion.active && root.menu !== null

        sourceComponent: Session.PowerView {
            actions: Session.SessionActions.onDial(Config.session, root.menu?.flipDialY ?? false)
            colours: Colours.palette
            baseColour: Colours.palette.surfaceContainerLowest
            panelColour: Colours.palette.surface
            panelEdgeColour: Colours.palette.surfaceContainerHigh
            optionColour: Colours.palette.surfaceContainerHigh
            twelveHour: Units.twelveHourClock
            mascot: Config.paths.sessionGif.trim() === "" ? "" : Paths.absolutePath(Config.paths.sessionGif)
            mascotSpeed: Config.general.sessionGifSpeed
            railWidth: root.menu?.railWidth ?? 0
            borderThickness: root.menu?.borderThickness ?? 0
            borderRounding: root.menu?.borderRounding ?? 0
            horizontalBar: !(root.menu?.bar.vertical ?? true)
            flipDialX: root.menu?.flipDialX ?? false
            flipDialY: root.menu?.flipDialY ?? false
            dialOrigin: root.menu?.powerOrigin ?? Qt.point(0, 0)
            normalPowerFont: Tokens.font.icon.small
            dialExpansion: motion.expansion
            handleMorph: motion.expansion
            reveal: motion.panelReveal
            contentReveal: motion.contentReveal
            dialReveal: motion.dialReveal
            cornerReveal: motion.cornerReveal
            acceptingInput: false
            trackingPointer: root.shown
        }
    }
}
