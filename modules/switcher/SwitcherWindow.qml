pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// NOTE(fork): the Alt+Tab window switcher (see Switcher.qml for the cycling itself). A layer of
// its own per screen, drawn only on the focused monitor, so the pictures can sit over everything
// and take the keyboard for Escape and Enter.
StyledWindow {
    id: root

    // The one Switcher (Switcher.qml), which knows what is picked and whether it is up
    required property var switcher

    readonly property bool open: root.switcher.open && (Hypr.monitorFor(root.screen)?.name ?? "") === root.switcher.monitorName
    // 0 while closed, 1 while up; fades the scrim and the cards in and out
    property real reveal: 0

    // Where the pointer was when the cards came up. One left lying where a card appears is not
    // pointing at it, so it only picks once it has been moved
    property var restingAt: null

    signal closeAnimationFinished

    function pointAt(index: int, at: point): void {
        if (!root.open)
            return;
        if (!root.restingAt)
            root.restingAt = at;
        else if (Math.hypot(at.x - root.restingAt.x, at.y - root.restingAt.y) > 4)
            root.switcher.index = index;
    }

    onRevealChanged: {
        if (!root.open && reveal <= 0.01)
            closeAnimationFinished();
    }

    Component.onCompleted: {
        reveal = Qt.binding(() => root.open ? 1 : 0);
        if (root.open) {
            root.restingAt = null;
            Qt.callLater(() => grid.forceActiveFocus());
        }
    }

    name: "switcher"
    visible: root.reveal > 0.01
    implicitWidth: screen.width
    implicitHeight: screen.height
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    // The cards are made over, and the keyboard handed to them, as it opens. A moment later, so
    // the window is on screen and has its focus
    onOpenChanged: {
        if (!root.open) {
            if (reveal <= 0.01)
                closeAnimationFinished();
            return;
        }
        root.restingAt = null;
        Qt.callLater(() => grid.forceActiveFocus());
    }

    Behavior on reveal {
        Anim {
            type: Anim.FastEffects
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.alpha("black", 0.55 * root.reveal)
    }

    HyprlandFocusGrab {
        active: root.open
        windows: [root]
        onCleared: root.switcher.cancel()
    }

    Flow {
        id: grid

        // As many cards across as there are windows, up to five, each as wide as the row allows
        readonly property int windowCount: root.switcher.windows.length
        readonly property int perRow: Math.max(1, Math.min(grid.windowCount, 5))
        readonly property real cardWidth: Math.max(120, Math.floor(Math.min(300, (root.width * 0.86 - Tokens.spacing.medium * (grid.perRow - 1)) / grid.perRow)))

        anchors.centerIn: parent
        width: grid.perRow * grid.cardWidth + (grid.perRow - 1) * Tokens.spacing.medium
        height: childrenRect.height
        spacing: Tokens.spacing.medium
        focus: true

        Keys.onEscapePressed: root.switcher.cancel()
        Keys.onReturnPressed: root.switcher.commit()
        Keys.onEnterPressed: root.switcher.commit()

        Repeater {
            model: root.switcher.windows

            Card {
                required property var modelData
                required property int index

                client: modelData
                selected: index === root.switcher.index
                cardWidth: Math.round(grid.cardWidth)
                cardHeight: Math.round(grid.cardWidth * 0.62)
                capturing: root.open
                onPicked: root.switcher.pick(index)
                onHovered: at => root.pointAt(index, at)
            }
        }
    }
}
