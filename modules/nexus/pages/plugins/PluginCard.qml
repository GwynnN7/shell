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

// NOTE(fork): one plugin in the store (Nexus -> Plugins). The whole card opens its details; the
// button installs it, or opens its settings once it is installed
ConnectedRect {
    id: root

    required property var plugin
    readonly property bool installed: PluginCatalog.installed(plugin.id)
    readonly property string progress: PluginCatalog.progress(plugin.id)
    readonly property color tint: plugin.tint
    readonly property bool failed: installed && !!Plugins.failures[plugin.id]

    signal opened

    first: true
    last: true
    searchLabel: plugin.name
    Layout.fillWidth: true
    implicitHeight: Math.max(176, content.implicitHeight + Tokens.padding.large * 2)
    clip: true

    // A wash of the plugin's colour from the top corner, so the cards don't all read the same
    Rectangle {
        anchors.fill: parent
        radius: Tokens.rounding.extraLarge
        opacity: 0.12
        gradient: Gradient {
            orientation: Gradient.Horizontal

            GradientStop {
                position: 0
                color: root.tint
            }
            GradientStop {
                position: 0.7
                color: "transparent"
            }
        }
    }

    StateLayer {
        radius: Tokens.rounding.extraLarge
        onClicked: root.opened()
    }

    ColumnLayout {
        id: content

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            Rectangle {
                implicitWidth: 52
                implicitHeight: 52
                radius: Tokens.rounding.large
                color: Qt.alpha(root.tint, 0.22)

                MaterialIcon {
                    anchors.centerIn: parent
                    text: root.plugin.icon
                    color: root.tint
                    fill: 1
                    fontStyle: Tokens.font.icon.extraLarge
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: root.plugin.name
                    font: Tokens.font.title.medium
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: PluginCatalog.categoryName(root.plugin.category)
                    color: Colours.palette.outline
                    font: Tokens.font.label.medium
                }
            }

            // Installed badge, or what it is doing while it installs or removes in the background
            Rectangle {
                visible: root.installed || root.progress !== ""
                implicitWidth: badge.implicitWidth + Tokens.padding.medium * 2
                implicitHeight: badge.implicitHeight + Tokens.padding.extraSmall * 2
                radius: height / 2
                color: root.progress ? Colours.palette.secondaryContainer : Colours.palette.tertiaryContainer

                RowLayout {
                    id: badge

                    anchors.centerIn: parent
                    spacing: 4

                    MaterialIcon {
                        id: badgeIcon

                        text: root.progress ? "progress_activity" : "check"
                        color: root.progress ? Colours.palette.onSecondaryContainer : Colours.palette.onTertiaryContainer
                        fontStyle: Tokens.font.icon.small

                        RotationAnimation on rotation {
                            running: root.progress !== ""
                            loops: Animation.Infinite
                            from: 0
                            to: 360
                            duration: 1000
                            onRunningChanged: if (!running)
                                badgeIcon.rotation = 0
                        }
                    }

                    StyledText {
                        text: root.progress || Tr.tr("Installed")
                        color: root.progress ? Colours.palette.onSecondaryContainer : Colours.palette.onTertiaryContainer
                        font: Tokens.font.label.medium
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.fillHeight: true
            text: root.plugin.summary
            color: Colours.palette.onSurfaceVariant
            font: Tokens.font.body.small
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: {
                    if (root.failed)
                        return Tr.tr("Did not load");
                    if (root.plugin.local)
                        return Tr.tr("Local copy");
                    if (!Plugins.supported(root.plugin.id))
                        return Tr.tr("Needs a newer shell");
                    // Its author is only what it says itself, so where it came from is shown instead
                    if (root.plugin.external)
                        // TRANSLATORS: %1 = the address a plugin was added from, such as github.com/name/repository
                        return root.plugin.sourceUrl ? Tr.tr("From %1").arg(root.plugin.sourceUrl.replace("https://", "")) : Tr.tr("Not from the store");
                    // TRANSLATORS: %1 = who made a plugin
                    return root.plugin.author ? Tr.tr("By %1").arg(root.plugin.author) : "";
                }
                color: root.failed ? Colours.palette.error : Colours.palette.outline
                font: Tokens.font.label.small
                elide: Text.ElideRight
            }

            TextButton {
                visible: root.installed && root.progress === "" && Plugins.hasUpdate(root.plugin.id)
                text: Tr.tr("Update")
                type: TextButton.Filled
                onClicked: Plugins.update(root.plugin.id)
            }

            TextButton {
                text: root.progress || (root.installed ? (PluginCatalog.hasSettings(root.plugin.id) ? Tr.tr("Settings") : Tr.tr("Info")) : Tr.tr("Install"))
                type: root.installed || root.progress ? TextButton.Tonal : TextButton.Filled
                disabled: root.progress !== "" || (!root.installed && !PluginCatalog.available(root.plugin.id))
                onClicked: {
                    if (root.installed)
                        root.opened();
                    else
                        PluginCatalog.setInstalled(root.plugin.id, true);
                }
            }
        }
    }
}
