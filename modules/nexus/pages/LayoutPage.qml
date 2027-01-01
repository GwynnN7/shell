pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services
import qs.modules.nexus.common

// Where every part of the shell sits, on a miniature screen. The desktop editor has the same page with the
// desktop itself as the screen (modules/background/DeskEditor.qml); both are made of LayoutSlots, LayoutMap
// and LayoutControls
PageBase {
    id: root

    readonly property real aspect: root.nState.screen && root.nState.screen.height > 0 ? root.nState.screen.width / root.nState.screen.height : 16 / 10

    title: Tr.tr("Layout")

    LayoutControls {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        slots: layoutSlots

        ClippingRectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: width / root.aspect
            color: Colours.palette.surfaceContainerLowest
            radius: Tokens.rounding.large
            border.color: Colours.palette.outlineVariant
            border.width: 1

            LayoutSlots {
                id: layoutSlots
            }

            LayoutMap {
                anchors.fill: parent
                slots: layoutSlots
            }

            // Hold the page still while a tile is being dragged
            Binding {
                property: "interactive"

                target: root.flickable
                value: layoutSlots.dragId === ""
            }
        }
    }
}
