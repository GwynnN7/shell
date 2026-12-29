pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.State
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

// NOTE(fork): the media tab's per-app volume drawer, the sibling of the equalizer one: the same
// panel under the player, but listing the streams that are playing right now with a slider for
// each one's own volume. The list is the audio service's streams, so whatever PipeWire reports -
// a browser, a game, the in-shell player - turns up here, and the level set on a row stays with
// that app rather than with the output device.
StyledRect {
    id: root

    readonly property bool vertical: PersistentState.appVolumesVertical

    clip: true
    color: Colours.tPalette.surfaceContainer
    radius: Tokens.rounding.large

    Item {
        id: body

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        visible: root.enabled && height > 0

        RowLayout {
            id: header

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                text: "tune"
                color: Colours.palette.onSurfaceVariant
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("App volumes")
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.body.medium
                elide: Text.ElideRight
            }

            StyledText {
                visible: Audio.streams.length > 0
                text: Tr.trN("%n app", "%n apps", Audio.streams.length)
                color: Colours.palette.outline
                font: Tokens.font.label.small
            }

            IconButton {
                visible: Audio.streams.length > 0
                icon: root.vertical ? "view_agenda" : "view_column"
                type: IconButton.Text
                onClicked: PersistentState.appVolumesVertical = !PersistentState.appVolumesVertical
            }
        }

        StyledText {
            id: empty

            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: Tokens.spacing.medium
            visible: Audio.streams.length === 0
            text: Tr.tr("No apps playing audio")
            color: Colours.palette.outline
            font: Tokens.font.body.small
        }

        StyledListView {
            id: streams

            anchors.top: header.bottom
            anchors.topMargin: Tokens.spacing.small
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            visible: Audio.streams.length > 0 && !root.vertical
            clip: true
            spacing: Tokens.spacing.small
            model: Audio.streams
            // Above WheelScroller (z: 1) so slider wheel handlers receive events before list scrolling
            contentItem.z: 2

            delegate: AppVolumeRow {
                width: streams.width
                listScrolling: streams.wheelScrolling || streams.moving
            }
        }

        Flickable {
            id: verticalFlick

            anchors.top: header.bottom
            anchors.topMargin: Tokens.spacing.small
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            visible: Audio.streams.length > 0 && root.vertical
            clip: true
            flickableDirection: Flickable.HorizontalFlick
            contentWidth: Math.max(width, verticalRow.implicitWidth)
            contentHeight: height
            interactive: contentWidth > width

            RowLayout {
                id: verticalRow

                width: Math.max(verticalFlick.width, implicitWidth)
                height: verticalFlick.height
                spacing: Tokens.spacing.small

                Repeater {
                    model: Audio.streams

                    AppVolumeBand {
                        id: band

                        wide: true
                        Layout.minimumWidth: 84
                        onMoved: volume => Audio.setStreamVolume(band.modelData, volume)
                    }
                }
            }
        }
    }
}
