import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the bottom of a plugin's page for the ones that run a script: the last lines it
// printed while it runs or after it failed, and the error itself. Hidden while there is neither.
ColumnLayout {
    id: root

    property list<string> log: []
    property bool showLog
    property string error

    Layout.fillWidth: true
    visible: logBox.visible || errorBox.visible
    spacing: Tokens.spacing.extraSmall / 2

    SectionHeader {
        text: Tr.tr("Output")
    }

    ConnectedRect {
        id: logBox

        Layout.fillWidth: true
        first: true
        last: !errorBox.visible
        visible: root.showLog && root.log.length > 0
        implicitHeight: logText.implicitHeight + Tokens.padding.large * 2
        color: Colours.tPalette.surfaceContainerHigh

        StyledText {
            id: logText

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.large

            wrapMode: Text.Wrap
            text: root.log.slice(-12).join("\n")
            color: Colours.palette.onSurfaceVariant
            font: Tokens.font.mono.small
        }
    }

    ConnectedRect {
        id: errorBox

        Layout.fillWidth: true
        first: !logBox.visible
        last: true
        visible: root.error !== ""
        implicitHeight: errorText.implicitHeight + Tokens.padding.large * 2
        color: Colours.palette.errorContainer

        RowLayout {
            id: errorText

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: "error"
                color: Colours.palette.onErrorContainer
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: root.error
                color: Colours.palette.onErrorContainer
                font: Tokens.font.label.medium
            }
        }
    }
}
