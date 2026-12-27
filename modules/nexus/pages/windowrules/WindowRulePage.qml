pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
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

// NOTE(fork): everything one window rule can do. See services/WindowRules.qml
PageBase {
    id: root

    // Kept for this page's own life: a rule picked later is another page's
    property string ruleId
    // A removed rule stays as it was while the page slides away
    property var rule: ({})
    readonly property var current: WindowRules.rules.find(r => r.id === root.ruleId) ?? null
    readonly property bool floating: root.rule.layout === "float"
    readonly property string workspaceKind: !root.rule.workspace ? "" : root.rule.workspace.startsWith("special:") ? "special" : "number"
    readonly property bool hasWindow: WindowRules.windowFor(root.current) !== null

    function set(fields: var): void {
        WindowRules.set(root.ruleId, fields);
    }

    onCurrentChanged: {
        if (root.current)
            root.rule = root.current;
    }

    title: root.rule.name || root.rule.class || Tr.tr("Window rule")
    isSubPage: true

    Component.onCompleted: {
        root.ruleId = root.nState.selectedWindowRule;
        Hyprland.refreshToplevels();
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.bottomMargin: Tokens.spacing.large
            spacing: Tokens.spacing.large

            IconImage {
                asynchronous: true
                implicitSize: Math.round(Tokens.font.icon.large.pointSize * 3)
                source: Icons.getAppIcon(root.rule.class || root.rule.name || "", "image-missing")
            }

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Used the next time the app opens a window. Anything left at default is up to your Hyprland config.")
                color: Colours.palette.outline
                font: Tokens.font.body.small
                wrapMode: Text.WordWrap
            }

            IconButton {
                icon: "delete"
                type: IconButton.Tonal
                isRound: true
                inactiveColour: Colours.palette.errorContainer
                inactiveOnColour: Colours.palette.onErrorContainer
                font: Tokens.font.icon.medium
                onClicked: {
                    WindowRules.remove(root.ruleId);
                    root.nState.closeSubPage();
                }
            }
        }

        ToggleRow {
            first: true
            last: true
            text: Tr.tr("Use this rule")
            checked: root.rule.enabled ?? true
            onToggled: root.set({
                enabled: checked
            })
        }

        // Which windows
        SectionHeader {
            text: Tr.tr("Which windows")
        }

        TextFieldRow {
            first: true
            label: Tr.tr("Window class")
            subtext: Tr.tr("What the app calls its windows. * stands for anything")
            placeholderText: Tr.trCtx("Class", "window class")
            value: root.rule.class ?? ""
            onEditingFinished: val => root.set({
                    class: val.trim()
                })
        }

        TextFieldRow {
            last: true
            label: Tr.tr("Title contains")
            subtext: Tr.tr("Only the windows with this in their title as they open")
            placeholderText: Tr.trCtx("Title", "window title")
            value: root.rule.title ?? ""
            onEditingFinished: val => root.set({
                    title: val.trim()
                })
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            Layout.leftMargin: Tokens.padding.small
            visible: root.current !== null && !WindowRules.matches(root.current)
            text: Tr.tr("Set a window class or a title, or the rule does nothing.")
            color: Colours.palette.error
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        // How it opens
        SectionHeader {
            text: Tr.tr("How it opens")
        }

        ChoiceRow {
            first: true
            last: !root.hasWindow && !root.floating
            label: Tr.tr("Layout")
            value: root.rule.layout ?? ""
            options: [
                {
                    value: "",
                    text: Tr.tr("Default"),
                    icon: "block"
                },
                {
                    value: "float",
                    text: Tr.trCtx("Floating", "window layout"),
                    icon: "select_window"
                },
                {
                    value: "tile",
                    text: Tr.trCtx("Tiled", "window layout"),
                    icon: "view_column"
                },
                {
                    value: "maximize",
                    text: Tr.trCtx("Maximised", "window layout"),
                    icon: "crop_square"
                },
                {
                    value: "fullscreen",
                    text: Tr.trCtx("Fullscreen", "window layout"),
                    icon: "fullscreen"
                }
            ]
            onChosen: value => root.set({
                    layout: value
                })
        }

        RowButton {
            visible: root.hasWindow
            last: !root.floating
            icon: "ink_pen"
            text: Tr.tr("Copy from the open window")
            subtext: Tr.tr("Float it at the size and position its window has now")
            onClicked: WindowRules.copyWindow(root.ruleId)
        }

        ToggleRow {
            visible: root.floating
            text: Tr.tr("Set the size")
            checked: root.rule.sized ?? false
            onToggled: root.set({
                sized: checked
            })
        }

        StepperRow {
            visible: root.floating && root.rule.sized
            label: Tr.trCtx("Width", "window size")
            subtext: Tr.tr("Percent of the screen")
            from: 5
            to: 100
            value: root.rule.width ?? 50
            onMoved: value => root.set({
                    width: value
                })
        }

        StepperRow {
            visible: root.floating && root.rule.sized
            label: Tr.trCtx("Height", "window size")
            subtext: Tr.tr("Percent of the screen")
            from: 5
            to: 100
            value: root.rule.height ?? 60
            onMoved: value => root.set({
                    height: value
                })
        }

        ChoiceRow {
            visible: root.floating
            label: Tr.trCtx("Position", "window position")
            value: root.rule.position ?? ""
            options: [
                {
                    value: "",
                    text: Tr.tr("Default"),
                    icon: "block"
                },
                {
                    value: "center",
                    text: Tr.trCtx("Centre", "window position"),
                    icon: "filter_center_focus"
                },
                {
                    value: "top-left",
                    text: Tr.tr("Top left"),
                    icon: "north_west"
                },
                {
                    value: "top",
                    text: Tr.trCtx("Top", "window position"),
                    icon: "north"
                },
                {
                    value: "top-right",
                    text: Tr.tr("Top right"),
                    icon: "north_east"
                },
                {
                    value: "left",
                    text: Tr.trCtx("Left", "window position"),
                    icon: "west"
                },
                {
                    value: "right",
                    text: Tr.trCtx("Right", "window position"),
                    icon: "east"
                },
                {
                    value: "bottom-left",
                    text: Tr.tr("Bottom left"),
                    icon: "south_west"
                },
                {
                    value: "bottom",
                    text: Tr.trCtx("Bottom", "window position"),
                    icon: "south"
                },
                {
                    value: "bottom-right",
                    text: Tr.tr("Bottom right"),
                    icon: "south_east"
                },
                {
                    value: "custom",
                    text: Tr.trCtx("Custom", "window position"),
                    icon: "tune"
                }
            ]
            onChosen: value => root.set({
                    position: value
                })
        }

        StepperRow {
            visible: root.floating && root.rule.position === "custom"
            label: Tr.tr("From the left")
            subtext: Tr.tr("Percent of the screen")
            to: 100
            value: root.rule.x ?? 10
            onMoved: value => root.set({
                    x: value
                })
        }

        StepperRow {
            visible: root.floating && root.rule.position === "custom"
            label: Tr.tr("From the top")
            subtext: Tr.tr("Percent of the screen")
            to: 100
            value: root.rule.y ?? 10
            onMoved: value => root.set({
                    y: value
                })
        }

        ToggleRow {
            visible: root.floating
            last: true
            text: Tr.tr("Pin")
            subtext: Tr.tr("Keep it in view on every workspace")
            checked: root.rule.pin ?? false
            onToggled: root.set({
                pin: checked
            })
        }

        // Where it opens
        SectionHeader {
            text: Tr.tr("Where it opens")
        }

        ChoiceRow {
            first: true
            label: Tr.tr("Workspace")
            value: root.workspaceKind
            options: [
                {
                    value: "",
                    text: Tr.tr("Default"),
                    icon: "block"
                },
                {
                    value: "number",
                    text: Tr.trCtx("Numbered", "kind of workspace"),
                    icon: "tag"
                },
                {
                    value: "special",
                    text: Tr.trCtx("Special", "kind of workspace"),
                    icon: "star"
                }
            ]
            onChosen: value => root.set({
                    workspace: value === "number" ? "1" : value === "special" ? "special:special" : ""
                })
        }

        StepperRow {
            visible: root.workspaceKind === "number"
            label: Tr.tr("Workspace number")
            from: 1
            to: 99
            value: root.workspaceKind === "number" ? Number(root.rule.workspace) : 1
            onMoved: value => root.set({
                    workspace: String(value)
                })
        }

        Loader {
            Layout.fillWidth: true
            // Its text is only right for a special workspace, so it isn't there for the others
            active: root.workspaceKind === "special"
            visible: active
            z: item?.z ?? 0 // qmllint disable missing-property

            sourceComponent: ComboBoxRow {
                label: Tr.tr("Special workspace")
                subtext: Tr.tr("Pick one, or type a name of your own")
                suggestions: WindowRules.specialNames
                suggestionIcon: "star"
                value: root.workspaceKind === "special" ? root.rule.workspace.slice(8) : ""
                onEditingFinished: val => {
                    const name = val.trim().replace(/[^\w-]+/g, "-");
                    if (name && root.workspaceKind === "special")
                        root.set({
                            workspace: `special:${name}`
                        });
                }
            }
        }

        ToggleRow {
            visible: root.workspaceKind !== ""
            text: Tr.tr("Open in the background")
            subtext: Tr.tr("Stay on the workspace you are on")
            checked: root.rule.silent ?? false
            onToggled: root.set({
                silent: checked
            })
        }

        ChoiceRow {
            label: Tr.tr("Screen")
            value: root.rule.monitor ?? ""
            options: {
                const names = Hypr.monitors.values.map(m => m.name);
                // One that is unplugged is still what was chosen
                if (root.rule.monitor && !names.includes(root.rule.monitor))
                    names.push(root.rule.monitor);
                return [
                    {
                        value: "",
                        text: Tr.tr("Default"),
                        icon: "block"
                    },
                    ...names.map(name => ({
                                value: name,
                                text: name,
                                icon: "monitor"
                            }))
                ];
            }
            onChosen: value => root.set({
                    monitor: value
                })
        }

        ToggleRow {
            last: true
            text: Tr.tr("Don't take focus")
            subtext: Tr.tr("Leave the keyboard with the window you are in")
            checked: root.rule.noFocus ?? false
            onToggled: root.set({
                noFocus: checked
            })
        }

        // While it is open
        SectionHeader {
            text: Tr.tr("While it is open")
        }

        ChoiceRow {
            first: true
            label: Tr.tr("Keep the screen awake")
            value: root.rule.awake ?? ""
            options: [
                {
                    value: "",
                    text: Tr.tr("Default"),
                    icon: "block"
                },
                {
                    value: "focus",
                    text: Tr.tr("While focused"),
                    icon: "center_focus_strong"
                },
                {
                    value: "fullscreen",
                    text: Tr.tr("While fullscreen"),
                    icon: "fullscreen"
                },
                {
                    value: "always",
                    text: Tr.trCtx("Always", "keep the screen awake"),
                    icon: "coffee"
                }
            ]
            onChosen: value => root.set({
                    awake: value
                })
        }

        ToggleRow {
            last: true
            text: Tr.tr("Hide from screen sharing")
            subtext: Tr.tr("Blacked out in screenshots, recordings and calls")
            checked: root.rule.noShare ?? false
            onToggled: root.set({
                noShare: checked
            })
        }

        // Looks
        SectionHeader {
            text: Tr.trCtx("Looks", "window appearance")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Set the opacity")
            checked: (root.rule.opacity ?? -1) >= 0
            onToggled: root.set({
                opacity: checked ? 100 : -1
            })
        }

        StepperRow {
            visible: (root.rule.opacity ?? -1) >= 0
            label: Tr.tr("Opacity")
            subtext: Tr.trCtx("Percent", "window opacity")
            from: 10
            to: 100
            stepSize: 5
            value: Math.max(10, root.rule.opacity ?? 100)
            onMoved: value => root.set({
                    opacity: value
                })
        }

        ToggleRow {
            text: Tr.tr("No blur")
            checked: root.rule.noBlur ?? false
            onToggled: root.set({
                noBlur: checked
            })
        }

        ToggleRow {
            text: Tr.tr("No shadow")
            checked: root.rule.noShadow ?? false
            onToggled: root.set({
                noShadow: checked
            })
        }

        ToggleRow {
            text: Tr.tr("No animations")
            checked: root.rule.noAnim ?? false
            onToggled: root.set({
                noAnim: checked
            })
        }

        ToggleRow {
            last: true
            text: Tr.tr("Square corners")
            checked: root.rule.square ?? false
            onToggled: root.set({
                square: checked
            })
        }
    }

    // One choice out of a few, by value: [{ value, text, icon }]
    component ChoiceRow: SelectRow {
        id: choice

        property var options: []
        property string value
        // Made again only when what is offered changes, not with every change to the rule
        readonly property string optionsKey: JSON.stringify(choice.options)
        readonly property Component itemComp: Component {
            MenuItem {}
        }

        signal chosen(value: string)

        function rebuild(): void {
            const old = [...choice.menuItems];
            choice.menuItems = choice.options.map(o => choice.itemComp.createObject(choice, o));
            for (const item of old)
                item.destroy();
        }

        active: [...choice.menuItems].find(i => i.value === choice.value) ?? null
        onOptionsKeyChanged: choice.rebuild()
        onSelected: item => choice.chosen(item.value)
    }
}
