pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.effects
import qs.modules.notifications as Notifications
import qs.modules.utilities.toasts as Toasts

// NOTE(fork): hosts fullscreen notifications and toasts on a lazy Overlay window so they appear
// above fullscreen windows without keeping drawers on Overlay (which breaks direct scanout).
Scope {
    id: root

    required property ShellScreen screen
    required property ContentWindow contentWindow

    readonly property bool useOverlay: contentWindow.hasFullscreen && !contentWindow.onOverlayLayer
    readonly property bool wantsNotifs: GlobalConfig.notifs.fullscreen === NotifsFullscreen.On && (contentWindow.panels.notifications.hasPopups || contentWindow.panels.notifications.visible)
    readonly property bool wantsToasts: GlobalConfig.utilities.toasts.fullscreen !== "off" && contentWindow.panels.toasts.hasToasts
    readonly property bool shouldShow: useOverlay && (wantsNotifs || wantsToasts)

    property bool overlayActive

    onShouldShowChanged: {
        if (shouldShow) {
            closeTimer.stop();
            overlayActive = true;
        } else if (!useOverlay) {
            closeTimer.stop();
            overlayActive = false;
        } else {
            closeTimer.restart();
        }
    }

    Component.onCompleted: {
        if (shouldShow)
            overlayActive = true;
    }

    Timer {
        id: closeTimer

        interval: 60
        onTriggered: {
            if (!root.shouldShow)
                root.overlayActive = false;
        }
    }

    LazyLoader {
        active: root.overlayActive

        StyledWindow {
            id: win

            readonly property var panels: root.contentWindow.panels
            readonly property bool notifsLeft: panels.notifsLeft
            readonly property bool notifsTop: panels.notifsTop
            readonly property bool toastsLeft: panels.toastsLeft
            readonly property bool toastsTop: panels.toastsTop
            readonly property bool notifsToastsShared: panels.notifsToastsShared
            readonly property real edgeGap: contentItem.Tokens.padding.medium

            screen: root.screen
            name: "fullscreen-overlay"
            animType: StyledWindow.NoAnim

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            mask: Region {
                x: notifBg.visible ? notifBg.x : 0
                y: notifBg.visible ? notifBg.y : 0
                width: notifBg.visible ? notifBg.width : 0
                height: notifBg.visible ? notifBg.height : 0

                Region {
                    x: toasts.visible ? toasts.x : 0
                    y: toasts.visible ? toasts.y : 0
                    width: toasts.visible ? toasts.width : 0
                    height: toasts.visible ? Math.max(0, toasts.height) : 0
                }
            }

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            StyledRect {
                id: notifBg

                readonly property bool showNotifs: GlobalConfig.notifs.fullscreen === NotifsFullscreen.On && notifContent.implicitHeight > 0

                x: win.notifsLeft ? win.edgeGap : parent.width - width - win.edgeGap
                y: win.notifsTop ? win.edgeGap : (win.notifsToastsShared && toasts.visible ? toasts.y - win.edgeGap : parent.height - win.edgeGap) - height
                width: notifContent.implicitWidth
                height: notifContent.implicitHeight
                visible: showNotifs

                radius: Tokens.rounding.extraLarge
                color: Colours.tPalette.surface

                Elevation {
                    anchors.fill: parent
                    radius: parent.radius
                    z: -1
                    level: 3
                }

                Notifications.Content {
                    id: notifContent

                    anchors.fill: parent
                    screenState: root.contentWindow.screenState
                    fullscreen: true
                    externalPopups: root.contentWindow.panels.notifications.popups
                    atLeft: win.notifsLeft
                    atBottom: !win.notifsTop
                }
            }

            Toasts.Toasts {
                id: toasts

                fullscreen: true
                fromTop: win.toastsTop
                visible: GlobalConfig.utilities.toasts.fullscreen !== "off" && toasts.hasToasts
                x: win.toastsLeft ? win.edgeGap : parent.width - width - win.edgeGap
                y: win.toastsTop ? (win.notifsToastsShared && notifBg.visible ? notifBg.y + notifBg.height + win.edgeGap : win.edgeGap) : parent.height - Math.max(0, height) - win.edgeGap
            }
        }
    }
}
