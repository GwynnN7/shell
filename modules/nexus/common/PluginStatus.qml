import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the first row of a plugin's Status section: an icon, a one-line state and a sentence
// on what it means. Every plugin that has a state to report uses this, so they all read the same
// way; InfoRows for the details go straight under it.
ConnectedRect {
    id: root

    property string icon
    property string headline
    property string text
    property color colour: Colours.palette.onSurfaceVariant

    Layout.fillWidth: true
    implicitHeight: row.implicitHeight + Tokens.padding.large * 2

    RowLayout {
        id: row

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.large
        anchors.leftMargin: Tokens.padding.largeIncreased
        spacing: Tokens.spacing.large

        MaterialIcon {
            text: root.icon
            color: root.colour
            fontStyle: Tokens.font.icon.large
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.headline
                color: root.colour
                font: Tokens.font.title.small
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.text
                color: Colours.palette.outline
                font: Tokens.font.label.medium
                wrapMode: Text.Wrap
            }
        }
    }
}
