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
import "../../../../utils/windowRules.js" as Rules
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

    // The windows a rule from the Hyprland config is for
    function configName(match: var): string {
        const list = (value, named) => {
            const names = value ? Rules.alternatives(String(value)).map(n => named ? DesktopEntries.heuristicLookup(n)?.name ?? n : n) : [];
            return [...new Set(names)].join(", ");
        };
        const app = list(match.class || match.initial_class, true);
        const windowTitle = list(match.title || match.initial_title, false);

        const only = [];
        for (const key of Object.keys(match).sort()) {
            const value = match[key];
            if (["class", "initial_class", "title", "initial_title"].includes(key))
                continue;
            if (key === "xwayland")
                only.push(value ? Tr.trCtx("XWayland", "kind of window") : Tr.trCtx("not XWayland", "kind of window"));
            else if (key === "float")
                only.push(value ? Tr.trCtx("floating", "kind of window") : Tr.trCtx("tiled", "kind of window"));
            else if (key === "fullscreen")
                only.push(value ? Tr.trCtx("fullscreen", "kind of window") : Tr.trCtx("not fullscreen", "kind of window"));
            else
                only.push(`${key}: ${value}`);
        }
        if (match.class === "" || match.title === "")
            only.push(match.class === "" ? Tr.trCtx("no name", "kind of window") : Tr.trCtx("no title", "kind of window"));

        const name = app && windowTitle ? Tr.trCtx("%1: %2", "app name: window title").arg(app).arg(windowTitle) : app || (windowTitle ? Tr.trCtx("Title: %1", "window title").arg(windowTitle) : Tr.tr("Any app"));
        return only.length > 0 ? Tr.trCtx("%1 (%2)", "app name (kind of window)").arg(name).arg(only.join(", ")) : name;
    }

    // The icon of the first of a rule's apps that is installed, or nothing
    function configIcon(match: var): string {
        for (const name of Rules.alternatives(match.class || match.initial_class || "")) {
            // Looking up no name at all finds an app too
            const icon = name ? DesktopEntries.heuristicLookup(name)?.icon : "";
            const path = icon ? Quickshell.iconPath(icon, true) : "";
            if (path)
                return path;
        }
        return "";
    }

    // Everything a rule from the Hyprland config does. What there are no words for goes by Hyprland's name
    function configSummary(does: var): string {
        const rest = Object.assign({}, does);
        const parts = [];
        const take = (key, words) => {
            if (rest[key] !== true)
                return;
            parts.push(words);
            delete rest[key];
        };

        const size = Rules.screenSize(rest.size ?? "");
        if (rest.float === true && size) {
            parts.push(Tr.tr("Floating, %1% × %2%").arg(size[0]).arg(size[1]));
            delete rest.float;
            delete rest.size;
        }
        take("float", Tr.trCtx("Floating", "window layout"));
        take("tile", Tr.trCtx("Tiled", "window layout"));
        take("maximize", Tr.trCtx("Maximised", "window layout"));
        take("fullscreen", Tr.trCtx("Fullscreen", "window layout"));
        take("center", Tr.trCtx("Centred", "window position"));
        if (rest.move !== undefined) {
            parts.push(Tr.tr("Set position"));
            delete rest.move;
        }
        take("pin", Tr.trCtx("Pinned", "window"));
        take("keep_aspect_ratio", Tr.tr("Keeps its proportions"));

        if (rest.workspace !== undefined) {
            const ws = String(rest.workspace).replace(/ silent$/, "");
            parts.push(ws.startsWith("special:") ? Tr.tr("Special workspace %1").arg(ws.slice(8)) : Tr.tr("Workspace %1").arg(ws));
            delete rest.workspace;
        }
        if (rest.monitor !== undefined) {
            parts.push(String(rest.monitor));
            delete rest.monitor;
        }
        take("no_initial_focus", Tr.tr("Doesn't take focus"));
        if (rest.idle_inhibit !== undefined && rest.idle_inhibit !== "none") {
            parts.push(Tr.tr("Keeps the screen awake"));
            delete rest.idle_inhibit;
        }
        take("no_screen_share", Tr.tr("Hidden from screen sharing"));

        const opacity = String(rest.opacity ?? "").match(/^([\d.]+)( override)?$/);
        if (opacity) {
            parts.push(Tr.tr("Opacity %1%").arg(Math.round(Number(opacity[1]) * 100)));
            delete rest.opacity;
        }
        take("opaque", Tr.trCtx("Opaque", "window"));
        take("no_blur", Tr.tr("No blur"));
        take("no_shadow", Tr.tr("No shadow"));
        take("no_dim", Tr.tr("No dimming"));
        take("no_anim", Tr.tr("No animations"));
        take("immediate", Tr.tr("Allows tearing"));
        if (rest.rounding !== undefined) {
            parts.push(Number(rest.rounding) === 0 ? Tr.tr("Square corners") : Tr.tr("Corner rounding %1").arg(rest.rounding));
            delete rest.rounding;
        }

        for (const key of Object.keys(rest).sort())
            parts.push(rest[key] === true ? key.replace(/_/g, " ") : `${key.replace(/_/g, " ")}: ${rest[key]}`);
        return parts.join(" · ");
    }

    title: Tr.tr("Window rules")

    Component.onCompleted: WindowRules.refreshConfigRules()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Connections {
            function onConfigReloaded(): void {
                WindowRules.refreshConfigRules();
            }

            target: Hypr
        }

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

        SectionHeader {
            visible: WindowRules.configRules.length > 0
            text: Tr.tr("From your Hyprland config")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.bottomMargin: Tokens.spacing.small
            visible: WindowRules.configRules.length > 0
            text: Tr.tr("These are already there. To change what one does to an app, add the app above.")
            color: Colours.palette.outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        Repeater {
            id: configList

            model: ScriptModel {
                values: WindowRules.configRules
                objectProp: "key"
            }

            ConnectedRect {
                id: configRow

                required property var modelData
                required property int index
                readonly property string icon: root.configIcon(modelData.match)

                Layout.fillWidth: true
                first: index === 0
                last: index === configList.count - 1
                implicitHeight: configLayout.implicitHeight + configLayout.anchors.margins * 2

                RowLayout {
                    id: configLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.medium

                    IconImage {
                        asynchronous: true
                        implicitSize: Math.round(Tokens.font.icon.large.pointSize * 1.8)
                        visible: configRow.icon !== ""
                        source: configRow.icon
                    }

                    MaterialIcon {
                        Layout.preferredWidth: Math.round(Tokens.font.icon.large.pointSize * 1.8)
                        horizontalAlignment: Text.AlignHCenter
                        visible: configRow.icon === ""
                        text: "select_window"
                        color: Colours.palette.onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: root.configName(configRow.modelData.match)
                            font: Tokens.font.body.small
                            wrapMode: Text.Wrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.configSummary(configRow.modelData.does)
                            color: Colours.palette.outline
                            font: Tokens.font.label.small
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }
    }
}
