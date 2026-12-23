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

// NOTE(fork): one plugin's page in the store: what it is, install or remove it, and its settings
// once it is installed. Which plugin is PluginCatalog.selected
PageBase {
    id: root

    readonly property var plugin: PluginCatalog.find(PluginCatalog.selected) ?? PluginCatalog.plugins[0]
    readonly property bool installed: PluginCatalog.installed(plugin.id)
    readonly property string progress: PluginCatalog.progress(plugin.id)
    readonly property color tint: plugin.tint

    readonly property Component aiComp: Component {
        AiSettings {}
    }
    readonly property Component equalizerComp: Component {
        EqualizerSettings {}
    }
    readonly property Component qrComp: Component {
        QrSettings {}
    }
    readonly property Component webcamComp: Component {
        WebcamSettings {}
    }
    readonly property Component buildsComp: Component {
        BuildsSettings {}
    }

    title: plugin.name
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Header
        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: true
            clip: true
            implicitHeight: header.implicitHeight + Tokens.padding.extraLarge * 2

            Rectangle {
                anchors.fill: parent
                radius: Tokens.rounding.extraLarge
                opacity: 0.16
                gradient: Gradient {
                    GradientStop {
                        position: 0
                        color: root.tint
                    }
                    GradientStop {
                        position: 1
                        color: "transparent"
                    }
                }
            }

            ColumnLayout {
                id: header

                anchors.fill: parent
                anchors.margins: Tokens.padding.extraLarge
                spacing: Tokens.spacing.large

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.large

                    Rectangle {
                        implicitWidth: 80
                        implicitHeight: 80
                        radius: Tokens.rounding.extraLarge
                        color: Qt.alpha(root.tint, 0.25)

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: root.plugin.icon
                            color: root.tint
                            fill: 1
                            fontStyle: Tokens.font.icon.extraLarge
                            scale: 1.5
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            Layout.fillWidth: true
                            text: root.plugin.name
                            font: Tokens.font.headline.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                const category = PluginCatalog.categoryName(root.plugin.category);
                                if (!root.plugin.external)
                                    return Tr.tr("%1 · Built into novae").arg(category);
                                // TRANSLATORS: %1 = a category of plugins, %2 = who made this one
                                return root.plugin.author ? Tr.tr("%1 · By %2").arg(category).arg(root.plugin.author) : category;
                            }
                            color: Colours.palette.outline
                            font: Tokens.font.label.medium
                        }
                    }

                    TextButton {
                        visible: root.installed && root.progress === "" && Plugins.hasUpdate(root.plugin.id)
                        text: Tr.tr("Update")
                        type: TextButton.Filled
                        onClicked: Plugins.update(root.plugin.id)
                    }

                    TextButton {
                        text: root.progress || (root.installed ? Tr.tr("Remove") : Tr.tr("Install"))
                        type: root.installed || root.progress ? TextButton.Tonal : TextButton.Filled
                        disabled: root.progress !== "" || !PluginCatalog.available(root.plugin.id)
                        onClicked: PluginCatalog.setInstalled(root.plugin.id, !root.installed)
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.plugin.description
                    color: Colours.palette.onSurfaceVariant
                    font: Tokens.font.body.medium
                    wrapMode: Text.Wrap
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    Repeater {
                        model: root.plugin.features

                        Rectangle {
                            id: chip

                            required property string modelData

                            implicitWidth: chipRow.implicitWidth + Tokens.padding.medium * 2
                            implicitHeight: chipRow.implicitHeight + Tokens.padding.small * 2
                            radius: height / 2
                            color: Colours.tPalette.surfaceContainerHigh

                            RowLayout {
                                id: chipRow

                                anchors.centerIn: parent
                                spacing: 4

                                MaterialIcon {
                                    text: "check_circle"
                                    color: root.tint
                                    fontStyle: Tokens.font.icon.small
                                }

                                StyledText {
                                    text: chip.modelData
                                    font: Tokens.font.label.medium
                                }
                            }
                        }
                    }
                }
            }
        }

        // How to use: the same place on every plugin's page, installed or not
        SectionHeader {
            text: Tr.tr("How to use")
        }

        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: true
            implicitHeight: usage.implicitHeight + Tokens.padding.large * 2

            RowLayout {
                id: usage

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.large
                anchors.leftMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.large

                MaterialIcon {
                    Layout.alignment: Qt.AlignTop
                    text: "info"
                    color: root.tint
                    fontStyle: Tokens.font.icon.large
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall

                    StyledText {
                        Layout.fillWidth: true
                        text: root.plugin.usage ?? ""
                        color: Colours.palette.onSurfaceVariant
                        font: Tokens.font.body.small
                        wrapMode: Text.Wrap
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: !root.installed && PluginCatalog.hasSettings(root.plugin.id)
                        text: Tr.tr("Its settings show here once it is installed.")
                        color: Colours.palette.outline
                        font: Tokens.font.label.small
                        wrapMode: Text.Wrap
                    }
                }
            }
        }

        // What it said if one of its files would not load, for whoever is writing it
        PluginOutput {
            error: root.installed ? (Plugins.failures[root.plugin.id] ?? "") : ""
        }

        // Then Status, Settings, Actions and Output, in that order, from the plugin's own page
        Loader {
            readonly property string url: root.installed && root.plugin.external ? Plugins.fileUrl(root.plugin.id, Plugins.find(root.plugin.id).settings ?? "") : ""

            Layout.fillWidth: true
            visible: url !== ""
            source: url
            onStatusChanged: if (status === Loader.Error)
                Plugins.fail(root.plugin.id, Qt.createComponent(url).errorString())
        }

        Loader {
            Layout.fillWidth: true
            active: root.installed && !root.plugin.external

            sourceComponent: {
                switch (root.plugin.id) {
                case "ai":
                    return root.aiComp;
                case "equalizer":
                    return root.equalizerComp;
                case "qrscan":
                    return root.qrComp;
                case "webcam":
                    return root.webcamComp;
                case "builds":
                    return root.buildsComp;
                }
                return null;
            }
        }
    }
}
