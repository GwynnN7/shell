pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import Caelestia.Scheme
import Caelestia.Services
import qs.components
import qs.components.filedialog
import qs.components.widgets
import qs.services
import qs.utils

Item {
    id: root

    required property ShellScreen screen
    property bool completed
    readonly property bool ready: impl.ready

    Component.onCompleted: completed = true

    Loader {
        asynchronous: true
        anchors.fill: parent

        active: root.completed && !impl.source

        sourceComponent: StyledRect {
            color: Colours.palette.surfaceContainer

            Row {
                anchors.centerIn: parent
                spacing: Tokens.spacing.largeIncreased

                MaterialIcon {
                    text: "sentiment_stressed"
                    color: Colours.palette.onSurfaceVariant
                    fontStyle: Tokens.font.icon.builders.extraLarge.scale(5).build()
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.spacing.small

                    StyledText {
                        text: Tr.tr("Wallpaper missing?")
                        color: Colours.palette.onSurfaceVariant
                        font: Tokens.font.body.builders.large.size(28 * 2).weight(Font.Bold).build()
                    }

                    StyledRect {
                        implicitWidth: selectWallText.implicitWidth + Tokens.padding.extraLargeIncreased
                        implicitHeight: selectWallText.implicitHeight + Tokens.padding.small

                        radius: Tokens.rounding.full
                        color: Colours.palette.primary

                        FileDialog {
                            id: dialog

                            title: Tr.tr("Select a wallpaper")
                            filters: FileSystemModel.Images
                            onAccepted: path => WallpaperSelection.setWallpaper(path, root.screen.name)
                        }

                        StateLayer {
                            radius: parent.radius
                            color: Colours.palette.onPrimary
                            onClicked: dialog.open()
                        }

                        StyledText {
                            id: selectWallText

                            anchors.centerIn: parent

                            text: Tr.tr("Set it now!")
                            color: Colours.palette.onPrimary
                            font: Tokens.font.body.large
                        }
                    }
                }
            }
        }
    }

    WallpaperImpl {
        id: impl

        anchors.fill: parent
        source: WallpaperSelection.displayFor(root.screen.name)
        paused: PowerSaving.pauseWallpaper
        playing: !SessionManager.locked && !Hypr.hasFullscreenWindow(Hypr.monitorFor(root.screen)) && (GlobalConfig.background.liveWallpaperBehindTiled || !Hypr.hasTiledWindow(Hypr.monitorFor(root.screen)))
    }
}
