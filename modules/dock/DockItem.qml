pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.Scheme
import qs.components

// NOTE(fork): one app in the dock. A dot under it for each open window (up to three; diamonds for
// windows in special workspaces), the one with focus drawn longer. A click brings the app up, or
// starts it when nothing of it is open; clicking it again while it has focus goes on to its next
// window. A middle click starts another one
Item {
    id: root

    required property var dock
    required property var item
    required property real size

    readonly property int windowCount: root.item?.windows?.length ?? 0
    readonly property string iconName: root.item?.entry?.icon ?? DesktopEntries.heuristicLookup(root.item?.className ?? "")?.icon ?? ""

    implicitWidth: root.size + Tokens.padding.small * 2
    implicitHeight: root.size + Tokens.padding.small * 2

    StateLayer {
        radius: Tokens.rounding.large
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onClicked: event => {
            if (event.button === Qt.MiddleButton)
                root.dock.launchNew(root.item.key);
            else
                root.dock.activate(root.item.key);
        }
    }

    IconImage {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -Tokens.padding.small / 2
        implicitSize: root.size
        asynchronous: true
        source: Quickshell.iconPath(root.iconName, "application-x-executable")
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
        spacing: 4

        Repeater {
            model: Math.min(3, root.windowCount)

            StyledRect {
                required property int index

                readonly property var win: root.item?.windows?.[index] ?? null
                readonly property bool active: (win?.focusHistoryID ?? -1) === 0
                readonly property bool special: root.dock.isSpecialWindow(win)

                implicitWidth: active ? 12 : 5
                implicitHeight: 5
                radius: special && !active ? 1 : 2.5
                rotation: special && !active ? 45 : 0
                color: special ? Colours.palette.tertiary : active ? Colours.palette.primary : Colours.palette.onSurfaceVariant

                Behavior on implicitWidth {
                    Anim {}
                }

                Behavior on rotation {
                    Anim {}
                }
            }
        }
    }
}
