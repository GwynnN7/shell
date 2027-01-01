pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components

// NOTE(fork): the classic session menu's panel. With the dial picked instead it stays shut: the dial covers the
// whole screen over the drawers (Menu.qml), and all this does is keep the height of the stretch of the screen's
// edge that it can be dragged open from
Item {
    id: root

    required property ScreenState screenState
    required property bool sidebarVisible
    readonly property real nonAnimWidth: content.implicitWidth

    readonly property bool shouldBeActive: screenState.session && Config.session.enabled && Config.session.style === SessionStyle.Classic
    // Open, or still on its way out
    readonly property bool shown: shouldBeActive || visible
    property real offsetScale: shouldBeActive ? 0 : 1
    property real sidebarOffset: sidebarVisible ? 14 : 0

    visible: offsetScale < 1
    anchors.rightMargin: (-implicitWidth - 5 - sidebarOffset) * offsetScale
    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight || 510 // Hard coded fallback for first open
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }

    Loader {
        id: content

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left

        active: root.shown

        sourceComponent: Content {
            // The content itself keeps its normal (unmirrored) layout
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true
            screenState: root.screenState
        }
    }
}
