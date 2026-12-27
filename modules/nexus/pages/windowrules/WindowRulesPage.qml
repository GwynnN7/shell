pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services
import qs.utils
import qs.modules.nexus.common

// NOTE(fork): the apps that have window rules of their own. See services/WindowRules.qml
PageBase {
    id: root

    // What a rule does, in a few words
    function summary(rule: var): string {
        if (!rule.enabled)
            return Tr.trCtx("Off", "window rule");
        if (!WindowRules.matches(rule))
            return Tr.tr("Needs a window class or a title");

        const parts = [];
        if (rule.layout === "float")
            parts.push(rule.sized ? Tr.tr("Floating, %1% × %2%").arg(rule.width).arg(rule.height) : Tr.trCtx("Floating", "window layout"));
        else if (rule.layout === "tile")
            parts.push(Tr.trCtx("Tiled", "window layout"));
        else if (rule.layout === "maximize")
            parts.push(Tr.trCtx("Maximised", "window layout"));
        else if (rule.layout === "fullscreen")
            parts.push(Tr.trCtx("Fullscreen", "window layout"));

        if (rule.workspace.startsWith("special:"))
            parts.push(Tr.tr("Special workspace %1").arg(rule.workspace.slice(8)));
        else if (rule.workspace)
            parts.push(Tr.tr("Workspace %1").arg(rule.workspace));
        if (rule.monitor)
            parts.push(rule.monitor);

        if (parts.length === 0)
            return WindowRules.doesAnything(rule) ? Tr.tr("Behaviour and looks only") : Tr.tr("Nothing set yet");
        return parts.join(" · ");
    }

    title: Tr.tr("Window rules")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.medium
            text: Tr.tr("Choose how an app's windows open: floating or tiled, how big, where, and on which workspace. Rules are saved to your hypr-user.lua and win over the ones in your Hyprland config.")
            color: Colours.palette.outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        NavRow {
            first: true
            last: true
            // SEARCH: windowrule float floating size position special workspace hyprland
            icon: "add"
            text: Tr.tr("Add an app")
            subtext: Tr.tr("Pick an open window or an installed app")
            onClicked: root.nState.openSubPage(1)
        }

        SectionHeader {
            visible: WindowRules.rules.length > 0
            text: Tr.tr("Apps")
        }

        Repeater {
            id: list

            model: ScriptModel {
                values: WindowRules.rules
                objectProp: "id"
            }

            ConnectedRect {
                id: ruleRow

                required property var modelData
                required property int index

                Layout.fillWidth: true
                first: index === 0
                last: index === list.count - 1
                implicitHeight: layout.implicitHeight + layout.anchors.margins * 2

                StateLayer {
                    onClicked: {
                        root.nState.selectedWindowRule = ruleRow.modelData.id;
                        root.nState.openSubPage(2);
                    }
                }

                RowLayout {
                    id: layout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.medium
                    opacity: ruleRow.modelData.enabled ? 1 : 0.6

                    IconImage {
                        asynchronous: true
                        implicitSize: Math.round(Tokens.font.icon.large.pointSize * 1.8)
                        source: Icons.getAppIcon(ruleRow.modelData.class || ruleRow.modelData.name, "image-missing")
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                const rule = ruleRow.modelData;
                                const name = rule.name || rule.class || Tr.tr("Any app");
                                return rule.title ? Tr.trCtx("%1: %2", "app name: window title").arg(name).arg(rule.title) : name;
                            }
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.summary(ruleRow.modelData)
                            color: Colours.palette.outline
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                        }
                    }

                    MaterialIcon {
                        text: "chevron_right"
                        color: Colours.palette.onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                    }
                }
            }
        }
    }
}
