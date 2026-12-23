pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.modules.nexus.common

// What the session menu (the dial that opens from the bar's power button, or with the session keybind)
// offers. The animation beside it is set under Shell assets instead.
PageBase {
    id: root

    readonly property var builtinEntries: ({
            lock: Tr.tr("Lock"),
            logout: Tr.tr("Log out"),
            shutdown: Tr.tr("Shut down"),
            sleep: Tr.tr("Sleep"),
            hibernate: Tr.tr("Hibernate"),
            reboot: Tr.tr("Reboot")
        })

    readonly property list<MenuItem> sideItems: [
        MenuItem {
            text: Tr.tr("Left")
            icon: "align_horizontal_left"
        },
        MenuItem {
            text: Tr.tr("Right")
            icon: "align_horizontal_right"
        }
    ]

    title: Tr.tr("Session menu")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Actions")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("What is on the dial, from the top down. Switch one off to keep it from showing. Hibernating needs swap set up for it.")
            color: Colours.palette.outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        ListEditor {
            function labelFor(item: var): string {
                return root.builtinEntries[item.id] ?? item.id;
            }

            function toggledFor(item: var): bool {
                return item.enabled;
            }

            z: 1
            first: true
            values: Config.session.entries.values
            onItemMoved: (from, to) => GlobalConfig.session.entries.move(from, to)
            onItemRemoved: index => GlobalConfig.session.entries.remove(index)
            onItemToggled: (index, checked) => GlobalConfig.session.entries.at(index).enabled = checked
        }

        DialogSelectButton {
            id: addItemContainer

            rootParent: root.flickable
            icon: "add"
            label: Tr.tr("Add entry")
            header: Tr.tr("Add new entry")
            acceptLabel: Tr.trCtx("Add", "button")

            model: Object.keys(root.builtinEntries).map(k => ({
                        id: k,
                        label: root.builtinEntries[k]
                    }))

            onAccepted: {
                if (!selectedItem)
                    return;

                GlobalConfig.session.entries.insert({
                    id: selectedItem,
                    enabled: true
                });
            }
        }

        SectionHeader {
            text: Tr.tr("Behaviour")
        }

        SelectRow {
            first: true
            label: Tr.tr("Drag open from")
            subtext: Tr.tr("The edge of the screen it can be pulled out from. It always opens in the power button's corner")
            menuItems: root.sideItems
            active: root.sideItems[Config.session.side]
            onSelected: item => GlobalConfig.session.side = root.sideItems.indexOf(item)
        }

        ToggleRow {
            text: Tr.tr("Vim keybinds")
            subtext: Tr.tr("Move between the actions with Ctrl+N/P as well as the arrows and H/J/K/L")
            checked: Config.session.vimKeybinds
            onToggled: GlobalConfig.session.vimKeybinds = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Enabled")
            subtext: Tr.tr("Show the session menu at all")
            checked: Config.session.enabled
            onToggled: GlobalConfig.session.enabled = checked
        }
    }
}
