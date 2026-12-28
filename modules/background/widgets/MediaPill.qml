pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.dashboard.media

// The media card's pill: a round thumbnail, the track, and one button. The position runs round that
// button as a ring instead of along a bar, since a capsule this short has no line to spare for one
Item {
    id: root

    required property MediaSource source
    required property real progress

    implicitWidth: 300
    implicitHeight: 56

    RowLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.medium

        ClipRect {
            Layout.fillHeight: true
            Layout.preferredWidth: height
            radius: height / 2
            color: Colours.palette.surfaceContainerHigh

            MaterialIcon {
                anchors.centerIn: parent
                text: "music_note"
                color: Colours.palette.onSurfaceVariant
                fontStyle: Tokens.font.icon.medium
            }

            Image {
                readonly property int decodeEdge: Math.ceil(Math.max(width, height, 64) * (root.Window.window?.devicePixelRatio ?? 1) / 64) * 64

                anchors.fill: parent
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(decodeEdge, decodeEdge)
                source: root.source.available ? root.source.coverSource : ""
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.source.available ? (root.source.title || Tr.tr("Unknown title")) : Tr.tr("Nothing playing")
                color: root.source.available ? Colours.palette.onSurface : Colours.palette.onSurfaceVariant
                font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.source.available
                elide: Text.ElideRight
                text: root.source.artist || Tr.tr("Unknown artist")
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.label.small
            }
        }

        Item {
            Layout.fillHeight: true
            Layout.preferredWidth: height
            Layout.rightMargin: Tokens.spacing.extraSmall
            visible: root.source.available

            CircularProgress {
                anchors.fill: parent
                value: root.progress
                strokeWidth: 3
                spacing: Tokens.spacing.extraSmall
                fgColour: Colours.palette.primary
                bgColour: Qt.alpha(Colours.palette.secondaryContainer, 0.7)
            }

            // Drawn rather than an IconButton, so it can be sized to sit inside the ring with a gap
            StyledRect {
                anchors.centerIn: parent
                width: Math.round(parent.width * 0.66)
                height: width
                radius: width / 2
                color: Colours.palette.primary

                MaterialIcon {
                    anchors.centerIn: parent
                    text: root.source.isPlaying ? "pause" : "play_arrow"
                    color: Colours.palette.onPrimary
                    fill: 1
                    fontStyle: Tokens.font.icon.medium
                }

                StateLayer {
                    radius: width / 2
                    color: Colours.palette.onPrimary
                    disabled: !root.source.canTogglePlaying
                    onClicked: root.source.togglePlaying()
                }
            }
        }
    }
}
