pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.modules.nexus.common

// What goes with the layout map (LayoutMap.qml): which layer it edits, where everything is now, and a
// reset. Anything put inside goes between the layer buttons and the list, which is where Nexus has its map
ColumnLayout {
    id: root

    required property LayoutSlots slots
    default property alias content: middle.data

    spacing: Tokens.spacing.large

    StyledText {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: root.slots.editLayer === "shell" ? Tr.tr("Drag a tile to move that part of the shell. It snaps to the places it supports, and the change applies straight away.") : Tr.tr("Now editing the desktop: the widgets and app icons sit on the wallpaper, underneath everything else. Drag them to a corner. Widgets you have placed by hand stay where you put them.")
        color: Colours.palette.onSurfaceVariant
        font: Tokens.font.body.small
    }

    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        spacing: Tokens.spacing.small

        TextButton {
            text: Tr.tr("Shell")
            type: TextButton.Tonal
            isToggle: true
            checked: root.slots.editLayer === "shell"
            onClicked: root.slots.editLayer = "shell"
        }

        TextButton {
            text: Tr.tr("Desktop")
            type: TextButton.Tonal
            isToggle: true
            checked: root.slots.editLayer === "desktop"
            onClicked: root.slots.editLayer = "desktop"
        }
    }

    ColumnLayout {
        id: middle

        Layout.fillWidth: true
        visible: children.length > 0
    }

    // Where everything currently is
    Repeater {
        model: root.slots.elements

        ConnectedRect {
            id: row

            required property var modelData
            required property int index

            Layout.fillWidth: true
            first: index === 0
            last: index === root.slots.elements.length - 1
            implicitHeight: rowLayout.implicitHeight + rowLayout.anchors.margins * 2

            RowLayout {
                id: rowLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                MaterialIcon {
                    text: row.modelData.icon
                    color: Colours.palette.onSurfaceVariant
                    fontStyle: Tokens.font.icon.medium
                }

                StyledText {
                    Layout.fillWidth: true
                    text: row.modelData.label
                    font: Tokens.font.body.small
                    elide: Text.ElideRight
                }

                StyledText {
                    text: root.slots.prettySlot(root.slots.currentSlot(row.modelData.id))
                    color: Colours.palette.primary
                    font: Tokens.font.label.medium
                }
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: Tr.tr("The sidebar and utilities share one side; notification popups and toasts can each go in any corner, and share a column when they pick the same one. With \"Mirror panels with a right-hand bar\" on in the Taskbar settings, every side panel also flips when the bar is on the right.")
        color: Colours.palette.outline
        font: Tokens.font.label.small
    }

    TextButton {
        Layout.alignment: Qt.AlignRight
        text: Tr.tr("Reset layout")
        type: TextButton.Tonal
        onClicked: root.slots.resetAll()
    }
}
