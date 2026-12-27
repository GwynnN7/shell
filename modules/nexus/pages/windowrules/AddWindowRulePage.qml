pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

// NOTE(fork): picks the app a new window rule is for
PageBase {
    id: root

    readonly property string query: search.text.trim().toLowerCase()
    readonly property var openApps: WindowRules.openApps.map(a => ({
                name: DesktopEntries.heuristicLookup(a.class)?.name ?? a.class,
                detail: a.class,
                class: a.class,
                icon: Icons.getAppIcon(a.class, "image-missing")
            })).filter(root.wanted)
    // The class an installed app's windows will have is only known for sure once one is open. The
    // desktop entry's own word for it is used when it has one, or else its id, which most go by
    readonly property var installedApps: [...DesktopEntries.applications.values].map(a => ({
                name: a.name,
                detail: a.comment || a.genericName || "",
                class: a.startupClass || a.id,
                icon: Quickshell.iconPath(a.icon, "image-missing")
            })).filter(root.wanted).sort((a, b) => a.name.localeCompare(b.name))

    function wanted(app: var): bool {
        return root.query === "" || app.name.toLowerCase().includes(root.query) || app.class.toLowerCase().includes(root.query);
    }

    function add(name: string, windowClass: string): void {
        root.nState.selectedWindowRule = WindowRules.add(name, windowClass);
        // In place of this page, so going back from the rule leads to the list
        root.nState.subPageIdxStack = [2];
        root.nState.reloadPage();
    }

    title: Tr.tr("Add an app")
    isSubPage: true

    Component.onCompleted: Hyprland.refreshToplevels()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        StyledTextField {
            id: search

            Layout.fillWidth: true
            leadingIcon: "search"
            placeholderText: Tr.tr("Search apps, or type a window class")
        }

        RowButton {
            Layout.topMargin: Tokens.spacing.medium
            visible: root.query !== ""
            first: true
            last: true
            icon: "edit"
            text: Tr.tr("Use “%1” as the window class").arg(search.text.trim())
            subtext: Tr.tr("* stands for anything, as in steam_app_*")
            onClicked: root.add("", search.text.trim())
        }

        SectionHeader {
            visible: root.openApps.length > 0
            text: Tr.tr("Open now")
        }

        AppList {
            apps: root.openApps
        }

        SectionHeader {
            visible: root.installedApps.length > 0
            text: Tr.tr("Installed apps")
        }

        AppList {
            apps: root.installedApps
        }
    }

    component AppList: Repeater {
        id: list

        required property var apps

        model: list.apps

        ConnectedRect {
            id: appItem

            required property var modelData
            required property int index

            Layout.fillWidth: true
            first: index === 0
            last: index === list.count - 1
            implicitHeight: appRow.implicitHeight + appRow.anchors.margins * 2

            StateLayer {
                onClicked: root.add(appItem.modelData.name, appItem.modelData.class)
            }

            RowLayout {
                id: appRow

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                IconImage {
                    asynchronous: true
                    implicitSize: Math.round(Tokens.font.icon.large.pointSize * 1.8)
                    source: appItem.modelData.icon
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: appItem.modelData.name
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: text
                        text: appItem.modelData.detail
                        color: Colours.palette.outline
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                MaterialIcon {
                    text: "add"
                    color: Colours.palette.onSurfaceVariant
                    fontStyle: Tokens.font.icon.medium
                }
            }
        }
    }
}
