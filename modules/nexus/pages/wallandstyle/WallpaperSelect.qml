pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import Caelestia.Scheme
import Caelestia.State
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property bool isAnimatedMode: WallpaperSelection.wallpaperMode === "animated"
    readonly property string animatedRootDir: `${LibConfig.wallpapersDir}/Animated`
    readonly property bool flatAnimatedDir: isAnimatedMode && WallpaperSelection.animatedList.length > 0 && WallpaperSelection.animatedList.every(w => w.parentDir === animatedRootDir)

    title: Tr.tr("Wallpapers")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.small

        SegmentedBar {
            Layout.alignment: Qt.AlignHCenter
            Layout.bottomMargin: Tokens.spacing.small
            currentIndex: WallpaperSelection.wallpaperMode === "animated" ? 1 : 0
            model: [
                {
                    icon: "image",
                    text: Tr.tr("Static")
                },
                {
                    icon: "movie",
                    text: Tr.tr("Animated")
                }
            ]
            onActivated: idx => WallpaperSelection.setWallpaperMode(idx === 1 ? "animated" : "static")
        }

        ButtonRow {
            Layout.bottomMargin: Tokens.spacing.medium
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            IconTextButton {
                icon: "photo_library"
                text: Tr.tr("Browse")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: browseDialog.open()

                FileDialog {
                    id: browseDialog

                    title: Tr.tr("Select a wallpaper")
                    filters: FileSystemModel.Images | FileSystemModel.Videos
                    onAccepted: path => {
                        WallpaperSelection.setWallpaper(path, root.nState.screen?.name ?? "");
                        root.nState.closeSubPage();
                    }
                }
            }

            IconTextButton {
                icon: "shuffle"
                text: Tr.tr("Random")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                type: IconTextButton.Tonal
                onClicked: {
                    WallpaperSelection.setRandom(root.nState.screen?.name ?? "");
                    root.nState.closeSubPage();
                }
            }
        }

        // Rotation
        SectionHeader {
            text: Tr.tr("Rotation")
        }

        ToggleRow {
            first: true
            text: Tr.tr("New random wallpaper at startup")
            subtext: Tr.tr("Pick a random wallpaper each time the shell starts")
            checked: GlobalConfig.background.randomWallpaperOnStart
            onToggled: GlobalConfig.background.randomWallpaperOnStart = checked
        }

        ToggleRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            text: Tr.tr("Cycle wallpapers")
            subtext: Tr.tr("Switch to another random wallpaper on a timer")
            checked: GlobalConfig.background.wallpaperCycle
            onToggled: GlobalConfig.background.wallpaperCycle = checked
        }

        StepperRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            last: true
            enabled: GlobalConfig.background.wallpaperCycle
            label: Tr.tr("Cycle interval")
            // TRANSLATORS: min is the minute unit, leave it untranslated
            subtext: Tr.tr("How often the wallpaper changes (min)")
            value: Math.round(GlobalConfig.background.wallpaperCycleInterval / 60000)
            from: 1
            to: 240
            stepSize: 5
            onMoved: v => GlobalConfig.background.wallpaperCycleInterval = Math.round(v * 60000)
        }

        // Screens
        SectionHeader {
            text: Tr.tr("Screens")
        }

        ToggleRow {
            first: true
            last: true
            // SEARCH: per monitor screen wallpaper different each display
            text: Tr.tr("A wallpaper for each screen")
            subtext: Tr.tr("Pick one on the screen you are using; screens without one follow the wallpaper set for everyone")
            checked: GlobalConfig.background.perScreenWallpapers
            onToggled: GlobalConfig.background.perScreenWallpapers = checked
        }

        StyledText {
            Layout.fillWidth: true
            visible: GlobalConfig.background.perScreenWallpapers
            text: Tr.tr("Picking a wallpaper on this page sets it on %1.").arg(root.nState.screen?.name ?? "")
            color: Colours.palette.outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        // Live wallpaper
        SectionHeader {
            text: Tr.tr("Live wallpaper")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Play live wallpaper")
            subtext: PowerSaving.pauseWallpaper
                ? Tr.tr("Paused automatically while Power Saver is active")
                : Tr.tr("Animate video and animated wallpapers on the desktop")
            checked: PersistentState.wallpaperPlaying
            onToggled: PersistentState.wallpaperPlaying = checked
        }

        StepperRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            enabled: PersistentState.wallpaperPlaying
            label: Tr.tr("Playback speed")
            subtext: Tr.tr("Video wallpaper speed multiplier (0.25x - 2.0x)")
            value: PersistentState.wallpaperSpeed
            from: 0.25
            to: 2.0
            stepSize: 0.25
            decimals: 2
            onMoved: v => PersistentState.wallpaperSpeed = v
        }

        ToggleRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            last: true
            text: Tr.tr("Play behind tiled windows")
            subtext: Tr.tr("Pause playback when non-floating windows are open")
            checked: GlobalConfig.background.liveWallpaperBehindTiled
            onToggled: GlobalConfig.background.liveWallpaperBehindTiled = checked
        }

        WallItem {
            Layout.topMargin: Tokens.spacing.medium
            imgHeight: Math.round(width * 0.3)
            radius: Tokens.rounding.extraLarge
            source: Wallpapers.defaultWallpaper()
            text: Tr.tr("Featured wallpaper")
            fillLabel: false
            onClicked: {
                WallpaperSelection.setWallpaper(Wallpapers.defaultWallpaper(), root.nState.screen?.name ?? "");
                root.nState.closeSubPage();
            }
        }

        StyledText {
            Layout.topMargin: Tokens.spacing.large
            text: Tr.tr("Local wallpapers")
            font: Tokens.font.title.small
        }

        GridLayout {
            Layout.fillWidth: true
            visible: localWalls.count > 0

            columns: Config.nexus.wallpapersPerRow
            rowSpacing: Tokens.spacing.medium
            columnSpacing: Tokens.spacing.large

            Repeater {
                id: localWalls

                model: {
                    const walls = WallpaperSelection.list;
                    const baseDir = LibConfig.wallpapersDir;
                    const categories = {};
                    const list = [];
                    for (const w of walls) {
                        if (!root.flatAnimatedDir && w.parentDir !== baseDir) {
                            const category = Wallpapers.categoryFor(w);
                            if (category && (!(category in categories) || categories[category].name.localeCompare(w.name) > 0))
                                categories[category] = w;
                        } else {
                            list.push(w);
                        }
                    }
                    list.push(...Object.values(categories));
                    list.sort((a, b) => ((a.parentDir === baseDir) - (b.parentDir === baseDir)) || a.name.localeCompare(b.name));
                    if (list.length > 0) {
                        while (list.length < Config.nexus.wallpapersPerRow)
                            list.push(null);
                    }
                    return list;
                }

                WallItem {
                    required property FileSystemEntry modelData

                    // Empty placeholders for sizing
                    opacity: modelData ? 1 : 0
                    enabled: modelData

                    source: String(modelData?.path ?? "")
                    text: {
                        if (!modelData)
                            return "";

                        if (!root.flatAnimatedDir && modelData.parentDir !== LibConfig.wallpapersDir) {
                            const category = Wallpapers.categoryFor(modelData);
                            return category.slice(0, 1).toUpperCase() + category.slice(1);
                        }
                        return modelData.name;
                    }
                    onClicked: {
                        if (!root.flatAnimatedDir && modelData.parentDir !== LibConfig.wallpapersDir) {
                            root.nState.selectedWallpaperCategory = Wallpapers.categoryFor(modelData);
                            root.nState.openSubPage(2); // Category page
                        } else {
                            WallpaperSelection.setWallpaper(modelData.path, root.nState.screen?.name ?? "");
                            root.nState.closeSubPage();
                        }
                    }
                }
            }
        }

        Loader {
            Layout.fillWidth: true

            asynchronous: true
            active: localWalls.count === 0
            visible: active

            sourceComponent: StyledRect {
                color: Colours.tPalette.surfaceContainer
                radius: Tokens.rounding.extraLarge
                implicitHeight: noWallsLayout.implicitHeight + Tokens.padding.extraExtraLarge * 2

                ColumnLayout {
                    id: noWallsLayout

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: WallpaperSelection.wallpaperMode === "animated" ? "movie" : "hide_image"
                        color: Colours.palette.outline
                        fontStyle: Tokens.font.icon.extraLarge
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: WallpaperSelection.wallpaperMode === "animated" ? Tr.tr("No animated wallpapers found") : Tr.tr("No local wallpapers found")
                        color: Colours.palette.outline
                        font: Tokens.font.title.small
                    }
                }
            }
        }
    }
}
