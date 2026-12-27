pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// NOTE(fork): adds a plugin from anyone's public git repository (Nexus -> Plugins). Checking the
// address only downloads it and lists what is there; nothing runs until one is installed, which is
// under a warning, since nobody here has read it
ColumnLayout {
    id: root

    // One of the plugins found is to be shown on its own page
    signal opened(id: string)

    function check(): void {
        if (field.text.trim() && !Plugins.probing)
            Plugins.probe(field.text);
    }

    spacing: Tokens.spacing.extraSmall / 2

    Component.onDestruction: Plugins.forgetFound()

    ConnectedRect {
        Layout.fillWidth: true
        searchLabel: Tr.tr("Add from a link")
        first: true
        last: Plugins.found.length === 0
        implicitHeight: form.implicitHeight + Tokens.padding.large * 2

        ColumnLayout {
            id: form

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Paste the address of a public git repository to see the plugins in it.")
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.body.small
                wrapMode: Text.Wrap
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.medium

                StyledTextField {
                    id: field

                    Layout.fillWidth: true
                    leadingIcon: "link"
                    placeholderText: "https://github.com/name/repository"
                    verticalPadding: Tokens.padding.medium
                    readOnly: Plugins.probing
                    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                    onTextEdited: Plugins.forgetFound()
                    onAccepted: root.check()
                }

                TextButton {
                    text: Plugins.probing ? Tr.tr("Checking…") : Tr.tr("Check")
                    type: TextButton.Tonal
                    disabled: Plugins.probing || !field.text.trim()
                    onClicked: root.check()
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: Plugins.probeError !== ""
                text: Plugins.probeError
                color: Colours.palette.error
                font: Tokens.font.body.small
                wrapMode: Text.Wrap
                maximumLineCount: 6
                elide: Text.ElideRight
            }
        }
    }

    ConnectedRect {
        Layout.fillWidth: true
        visible: Plugins.found.length > 0
        color: Colours.palette.errorContainer
        implicitHeight: warning.implicitHeight + Tokens.padding.large * 2

        RowLayout {
            id: warning

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.medium

            MaterialIcon {
                Layout.alignment: Qt.AlignTop
                text: "warning"
                color: Colours.palette.onErrorContainer
            }

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Nobody at novae has checked this. A plugin can read your files and run programs as you, so only install one from somebody you trust.")
                color: Colours.palette.onErrorContainer
                font: Tokens.font.body.small
                wrapMode: Text.Wrap
            }

            TextButton {
                text: Tr.tr("View code")
                type: TextButton.Text
                inactiveOnColour: Colours.palette.onErrorContainer
                onClicked: Qt.openUrlExternally(Plugins.found[0].source.url)
            }
        }
    }

    Repeater {
        model: Plugins.found

        FoundRow {}
    }

    component FoundRow: ConnectedRect {
        id: row

        required property var modelData
        required property int index
        readonly property bool installed: Plugins.installedOne(modelData.id)?.source?.url === modelData.source.url
        readonly property string progress: Plugins.progress(modelData.id)
        // Why it cannot be installed, or ""
        readonly property string obstacle: {
            if (installed)
                return "";
            if (modelData.taken === "store")
                return Tr.tr("Uses the name of a plugin in the store");
            if (Plugins.isInstalled(modelData.id))
                return Tr.tr("Another plugin with this name is installed");
            return modelData.api > Plugins.api ? Tr.tr("Needs a newer shell") : "";
        }

        Layout.fillWidth: true
        last: index === Plugins.found.length - 1
        implicitHeight: rowContent.implicitHeight + Tokens.padding.large * 2

        RowLayout {
            id: rowContent

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: row.modelData.icon
                color: Colours.palette.primary
                fontStyle: Tokens.font.icon.large
                // An icon that does not exist is drawn as its name, however long that is
                Layout.maximumWidth: 40
                clip: true
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: row.modelData.name
                    font: Tokens.font.title.small
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: row.modelData.summary
                    color: Colours.palette.onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    // TRANSLATORS: %1 = the short name of a plugin, %2 = the version of it, as letters and numbers
                    text: row.obstacle || Tr.tr("%1 · version %2").arg(row.modelData.id).arg(row.modelData.source.commit.slice(0, 7))
                    color: row.obstacle ? Colours.palette.error : Colours.palette.outline
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }

            TextButton {
                text: row.progress || (row.installed ? Tr.tr("Open") : Tr.tr("Install"))
                type: row.installed || row.progress ? TextButton.Tonal : TextButton.Filled
                disabled: row.progress !== "" || row.obstacle !== ""
                onClicked: {
                    if (row.installed)
                        root.opened(row.modelData.id);
                    else
                        Plugins.add(row.modelData);
                }
            }
        }
    }
}
