pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia
import qs.components.containers
import qs.components.plugins
import qs.services

// NOTE(fork): the "overlay" slot: a click-through layer above windows, under the shell's own panels,
// for plugins to draw in. Only mapped while something in it asks to be seen, with a `shown` property.
//
// It sits on the top layer and is created before the drawers (see shell.qml), so the bar, the
// border and every panel stay over it. Nothing in it takes input.
Variants {
    model: Plugins.inSlot("overlay").length > 0 ? Screens.screens : []

    StyledWindow {
        id: win

        required property ShellScreen modelData

        screen: modelData
        name: "plugins"
        visible: !PowerSaving.pausePlugins && slot.items.some(i => i.shown ?? false)
        mask: Region {}
        surfaceFormat.opaque: false

        Component.onCompleted: CUtils.setWindowPersistent(win, false)
        onVisibleChanged: {
            if (!visible)
                CUtils.releaseWindowResources(win);
        }

        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        PluginSlot {
            id: slot

            anchors.fill: parent
            slot: "overlay"
            host: QtObject {
                readonly property ShellScreen screen: win.modelData
                // The desktop underneath, as the desktop's own slots get it
                readonly property var desk: ShellState.componentsFor(win.modelData)?.background?.pluginHost ?? null
            }
        }
    }
}
