pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.utils

// The launcher's emoji picker (">emoji"), from caelestia-emoji-picker by DevMagician543, with its
// bundled catalogue (assets/emoji-catalog.json).
// NOTE(fork): the ones picked lately are kept as a category of their own
Item {
    id: root

    required property SearchBar search
    required property ScreenState screenState

    property var catalog: []
    property bool loading: true
    property string category: "all"
    property var hoveredEntry: null
    readonly property int maxRecents: 24
    property list<string> recents: []

    readonly property var categories: [...(recents.length > 0 ? [
                {
                    id: "recent",
                    name: Tr.tr("Recently used"),
                    icon: "history"
                }
            ] : []),
        {
            id: "all",
            name: Tr.tr("All emojis"),
            icon: "apps"
        },
        {
            id: "smileys",
            name: Tr.tr("Smileys & emotion"),
            icon: "sentiment_satisfied"
        },
        {
            id: "people",
            name: Tr.tr("People & body"),
            icon: "person"
        },
        {
            id: "nature",
            name: Tr.tr("Animals & nature"),
            icon: "pets"
        },
        {
            id: "food",
            name: Tr.tr("Food & drink"),
            icon: "restaurant"
        },
        {
            id: "travel",
            name: Tr.tr("Travel & places"),
            icon: "travel_explore"
        },
        {
            id: "activities",
            name: Tr.tr("Activities"),
            icon: "sports_soccer"
        },
        {
            id: "objects",
            name: Tr.tr("Objects"),
            icon: "lightbulb"
        },
        {
            id: "symbols",
            name: Tr.tr("Symbols"),
            icon: "tag"
        },
        {
            id: "flags",
            name: Tr.tr("Flags"),
            icon: "flag"
        },
        {
            id: "components",
            name: Tr.tr("Skin tones & hair"),
            icon: "palette"
        },
        {
            id: "glyphs",
            name: Tr.tr("Extra symbols & glyphs"),
            icon: "font_download"
        }
    ]
    readonly property string query: search.text.slice(GlobalConfig.launcher.actionPrefix.length).replace(/^emojis?\s*/, "").trim().toLowerCase()
    readonly property var filtered: {
        const words = query.split(/\s+/).filter(Boolean);
        const pool = category === "recent" ? recents.map(glyph => catalog.find(entry => entry.glyph === glyph)).filter(Boolean) : catalog;
        const matches = pool.filter(entry => {
            if (category === "recent" ? false : category === "all" ? entry.group === "glyphs" : entry.group !== category)
                return false;
            return words.every(word => entry.glyph.includes(word) || entry.searchWords.some(part => part.startsWith(word)) || (!/^[a-z0-9]/i.test(word) && entry.searchText.includes(word)));
        });
        if (!query)
            return matches;

        // Show exact names and individual word matches before broad keyword matches.
        const rank = entry => {
            const name = entry.name.toLowerCase();
            if (entry.glyph === query || name === query)
                return 0;
            if (name.startsWith(query + " "))
                return 1;
            if (words.every(word => entry.nameWords.includes(word)))
                return 2;
            if (words.every(word => entry.nameWords.some(part => part.startsWith(word))))
                return 3;
            if (words.every(word => entry.searchWords.includes(word)))
                return 4;
            return 5;
        };
        return matches.sort((a, b) => rank(a) - rank(b));
    }
    readonly property int count: filtered.length
    readonly property var currentItem: grid.currentItem
    readonly property var selected: filtered[grid.currentIndex] ?? null
    readonly property var detail: hoveredEntry ?? selected

    function moveSelection(delta: int): void {
        if (!count)
            return;
        grid.currentIndex = Math.max(0, Math.min(count - 1, grid.currentIndex + delta));
        grid.positionViewAtIndex(grid.currentIndex, GridView.Contain);
    }

    function incrementCurrentIndex(): void {
        moveSelection(1);
    }
    function decrementCurrentIndex(): void {
        moveSelection(-1);
    }
    function moveRows(delta: int): void {
        moveSelection(delta * grid.columns);
    }

    function activate(paste: bool): void {
        if (!selected)
            return;
        const glyph = selected.glyph;
        Quickshell.execDetached(["wl-copy", "--", glyph]);
        recents = [glyph, ...recents.filter(g => g !== glyph)].slice(0, maxRecents);
        store.setText(JSON.stringify(recents));
        screenState.launcher = false;
        if (paste)
            Quickshell.execDetached(["sh", "-c", "sleep 0.25 && ydotool key 29:1 47:1 47:0 29:0"]);
    }

    onFilteredChanged: {
        hoveredEntry = null;
        grid.currentIndex = count ? 0 : -1;
        grid.positionViewAtBeginning();
    }

    FileView {
        path: Quickshell.shellPath("assets/emoji-catalog.json")
        onLoaded: {
            try {
                root.catalog = JSON.parse(text()).entries.map(entry => ({
                            glyph: entry.glyph,
                            name: entry.name,
                            group: entry.group,
                            nameWords: entry.name.toLowerCase().split(/[\s,:-]+/),
                            searchWords: `${entry.name} ${entry.keywords}`.toLowerCase().split(/[\s,:-]+/),
                            searchText: `${entry.glyph} ${entry.name} ${entry.keywords}`.toLowerCase()
                        }));
            } catch (error) {
                console.warn("Could not load emoji catalog:", error);
            }
            root.loading = false;
        }
        onLoadFailed: root.loading = false
    }

    FileView {
        id: store

        path: `${Paths.state}/emoji-recents.json`
        printErrors: false
        onLoaded: {
            try {
                const saved = JSON.parse(text());
                root.recents = Array.isArray(saved) ? saved.filter(g => typeof g === "string") : [];
            } catch (error) {
                root.recents = [];
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.rightMargin: Tokens.padding.small
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: "emoji_emotions"
                color: Colours.palette.primary
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Emojis")
                font: Tokens.font.title.small
            }

            StyledText {
                text: Tr.tr("%1 results").arg(root.count)
                font: Tokens.font.label.small
                color: Colours.palette.onSurfaceVariant
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            Repeater {
                model: root.categories

                delegate: IconButton {
                    id: categoryButton

                    required property var modelData

                    Layout.fillWidth: true
                    icon: modelData.icon
                    checked: root.category === modelData.id
                    isRound: true
                    type: IconButton.Filled
                    inactiveColour: Colours.tPalette.surfaceContainer
                    inactiveOnColour: Colours.palette.onSurfaceVariant
                    activeColour: Colours.palette.primary
                    activeOnColour: Colours.palette.onPrimary
                    onClicked: {
                        root.category = modelData.id;
                        root.search.forceActiveFocus();
                    }
                    Accessible.name: modelData.name
                    ToolTip.visible: hovered
                    ToolTip.delay: 450
                    ToolTip.text: modelData.name
                }
            }
        }

        StyledRect {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Tokens.rounding.extraLarge
            color: Colours.tPalette.surfaceContainer

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.padding.small
                    text: root.categories.find(item => item.id === root.category)?.name ?? ""
                    color: Colours.palette.onSurfaceVariant
                    font: Tokens.font.label.medium
                }

                GridView {
                    id: grid

                    readonly property int columns: Math.max(1, Math.floor(width / (Tokens.sizes.launcher.itemHeight + Tokens.spacing.small)))

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    cellWidth: Math.floor(width / columns)
                    cellHeight: cellWidth
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.filtered
                    currentIndex: 0

                    ScrollBar.vertical: StyledScrollBar {
                        flickable: grid
                    }

                    delegate: Item {
                        id: cell

                        required property var modelData
                        required property int index

                        width: grid.cellWidth
                        height: grid.cellHeight

                        StyledRect {
                            anchors.fill: parent
                            anchors.margins: Math.max(2, Tokens.spacing.extraSmall / 2)
                            radius: cell.GridView.isCurrentItem || tileState.pressed ? Tokens.rounding.large : Tokens.rounding.medium
                            color: cell.GridView.isCurrentItem ? Colours.palette.primaryContainer : Colours.tPalette.surfaceContainerHigh

                            Behavior on radius {
                                Anim {
                                    type: Anim.FastSpatial
                                }
                            }

                            StateLayer {
                                id: tileState

                                color: cell.GridView.isCurrentItem ? Colours.palette.onPrimaryContainer : Colours.palette.onSurface
                                onContainsMouseChanged: {
                                    if (containsMouse)
                                        root.hoveredEntry = cell.modelData;
                                    else if (root.hoveredEntry === cell.modelData)
                                        root.hoveredEntry = null;
                                }
                                onClicked: {
                                    grid.currentIndex = cell.index;
                                    root.activate(false);
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: cell.modelData.glyph
                                textFormat: Text.PlainText
                                color: cell.GridView.isCurrentItem ? Colours.palette.onPrimaryContainer : Colours.palette.onSurface
                                font.family: cell.modelData.group === "glyphs" ? Tokens.font.body.small.family : "Noto Color Emoji"
                                font.pixelSize: Math.min(cell.width * 0.53, cell.modelData.group === "glyphs" && cell.modelData.glyph.length > 3 ? 17 : 32)
                            }
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        visible: !root.loading && root.count === 0
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "search_off"
                            color: Colours.palette.onSurfaceVariant
                            fontStyle: Tokens.font.icon.extraLarge
                        }

                        StyledText {
                            text: Tr.tr("No matching emojis")
                            color: Colours.palette.onSurfaceVariant
                            font: Tokens.font.body.small
                        }
                    }

                    LoadingIndicator {
                        anchors.centerIn: parent
                        visible: root.loading
                        animated: root.loading
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.rightMargin: Tokens.padding.small
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.fillWidth: true
                text: root.detail?.name ?? ""
                elide: Text.ElideRight
                font: Tokens.font.body.small
            }

            StyledText {
                text: Tr.tr("↵ Copy  ·  Shift+↵ Paste")
                font: Tokens.font.label.small
                color: Colours.palette.onSurfaceVariant
            }
        }
    }
}
