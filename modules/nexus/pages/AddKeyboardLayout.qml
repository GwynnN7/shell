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

// NOTE(fork): picks a keyboard layout to add to the ones on the Input page
PageBase {
    id: root

    // There are several hundred with the variants, so those only show up in a search, and only as
    // many as are worth scrolling through
    readonly property int maxResults: 50
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var matches: KeyboardLayouts.available.filter(root.wanted)

    function wanted(layout: var): bool {
        if (KeyboardLayouts.current.includes(layout.id))
            return false;
        if (root.query === "")
            return !layout.id.includes(":");
        return layout.name.toLowerCase().includes(root.query) || layout.id.split(":").includes(root.query);
    }

    title: Tr.tr("Add a keyboard layout")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        StyledTextField {
            id: search

            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.medium
            leadingIcon: "search"
            placeholderText: Tr.tr("Search layouts and variants, such as Dvorak")
        }

        Repeater {
            id: list

            model: root.query === "" ? root.matches : root.matches.slice(0, root.maxResults)

            RowButton {
                required property var modelData
                required property int index

                first: index === 0
                last: index === list.count - 1
                icon: "keyboard"
                text: modelData.name
                subtext: modelData.id.replace(":", " · ")
                trailingIcon: "add"
                disabled: KeyboardLayouts.full
                onClicked: {
                    KeyboardLayouts.add(modelData.id);
                    root.nState.closeSubPage();
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            visible: text
            text: {
                if (root.matches.length === 0)
                    return Tr.tr("No layouts found");
                if (root.matches.length > list.count)
                    return Tr.tr("Showing the first %1 of %2, keep typing to narrow it down").arg(list.count).arg(root.matches.length);
                return "";
            }
            color: Colours.palette.outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }
    }
}
