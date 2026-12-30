pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.components.widgets
import qs.services

// NOTE(fork): the drop shelf (services/Shelf.qml), drawn inside a Bubble: a tray with a count while
// it sits closed, and the files themselves once it opens out, each one ready to be dragged back out
// into whatever wants it. While a file is being dragged towards the notch it opens on its own and
// says where to let go.
Item {
    id: root

    property real expandProg
    property bool mirrored
    // A file is being dragged over the bubble itself, or close enough to the notch to be headed for it
    property bool dropping
    // The drag is right over the bubble
    property bool dropHovered

    readonly property real detailWidth: detail.implicitWidth
    readonly property int maxShown: 6
    readonly property real tileSize: Math.max(24, root.height - Tokens.padding.extraSmall * 2)

    readonly property real textProg: Math.max(0, Math.min(1, (root.expandProg - 0.4) / 0.6))

    signal dropped(var urls)

    Item {
        id: circle

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: root.mirrored ? undefined : parent.left
        anchors.right: root.mirrored ? parent.right : undefined

        implicitWidth: height

        StyledRect {
            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall / 2
            radius: Tokens.rounding.full
            color: root.dropHovered ? Colours.palette.primary : root.dropping ? Colours.palette.primaryContainer : "transparent"

            Behavior on color {
                CAnim {}
            }
        }

        MaterialIcon {
            anchors.centerIn: parent

            text: root.dropping ? "move_to_inbox" : "inventory_2"
            color: root.dropHovered ? Colours.palette.onPrimary : root.dropping ? Colours.palette.onPrimaryContainer : Colours.palette.primary
            fontStyle: Tokens.font.icon.small
        }

        StyledRect {
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            visible: Shelf.count > 0 && !root.dropping
            implicitWidth: Math.max(implicitHeight, countText.implicitWidth + Tokens.padding.small)
            implicitHeight: countText.implicitHeight + Tokens.padding.extraSmall / 2
            radius: Tokens.rounding.full
            color: Colours.palette.primary

            StyledText {
                id: countText

                anchors.centerIn: parent

                text: Shelf.count
                color: Colours.palette.onPrimary
                font: Tokens.font.label.small
            }
        }
    }

    Item {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: root.mirrored ? parent.left : circle.right
        anchors.right: root.mirrored ? circle.left : parent.right

        visible: root.expandProg > 0.001
        clip: true

        RowLayout {
            id: detail

            LayoutMirroring.enabled: root.mirrored
            LayoutMirroring.childrenInherit: true

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: root.mirrored ? undefined : parent.left
            anchors.right: root.mirrored ? parent.right : undefined
            anchors.leftMargin: root.mirrored ? 0 : Tokens.spacing.small
            anchors.rightMargin: root.mirrored ? Tokens.spacing.small : 0

            opacity: root.textProg
            spacing: Tokens.spacing.extraSmall

            // Where to let go, while something is on its way in
            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: Tokens.spacing.small
                visible: root.dropping || Shelf.count === 0
                text: root.dropping ? (root.dropHovered ? Tr.tr("Let go to shelve") : Tr.tr("Drop here to shelve")) : Tr.tr("Drag files here")
                color: Colours.palette.onSurface
                font: Tokens.font.label.large
            }

            Repeater {
                model: root.dropping ? [] : Shelf.items.slice(-root.maxShown).reverse()

                ShelfTile {
                    required property var modelData

                    Layout.alignment: Qt.AlignVCenter
                    item: modelData
                    size: root.tileSize
                }
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                visible: !root.dropping && Shelf.count > root.maxShown
                text: "+" + (Shelf.count - root.maxShown)
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.label.medium
            }

            Repeater {
                model: root.dropping || Shelf.files.length === 0 ? [] : Plugins.shareTargets

                IconButton {
                    required property var modelData

                    Layout.alignment: Qt.AlignVCenter
                    icon: modelData.icon
                    type: IconButton.Text
                    padding: Tokens.padding.extraSmall / 2
                    font: Tokens.font.icon.small
                    onClicked: Shelf.sendTo(modelData)
                }
            }

            IconButton {
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: Tokens.spacing.extraSmall
                visible: !root.dropping && Shelf.count > 0

                icon: "delete_sweep"
                type: IconButton.Text
                padding: Tokens.padding.extraSmall / 2
                font: Tokens.font.icon.small
                onClicked: Shelf.clear()
            }
        }
    }

    DropArea {
        id: dropArea

        anchors.fill: parent
        keys: ["text/uri-list"]

        onEntered: drag => {
            if (Shelf.draggingOut) {
                drag.accepted = false;
                return;
            }
            root.dropHovered = true;
        }
        onExited: root.dropHovered = false
        onDropped: drop => {
            root.dropHovered = false;
            if (Shelf.draggingOut || !drop.hasUrls)
                return;
            root.dropped(drop.urls);
            // A copy, never a move: the file stays where it was, the shelf only points at it
            drop.accept(Qt.CopyAction);
        }
    }
}
