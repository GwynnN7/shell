pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.components.widgets.notifs
import qs.services
import qs.utils
import qs.modules.notifpopout as NotifPopout

ColumnLayout {
    id: root

    required property var lock
    // NOTE(fork): the dino game is up in place of the empty dock, and the dock's own store for its best run
    readonly property bool dinoShown: (root.lock?.dinoPlaying ?? false) && Config.lock.dinoGame
    readonly property Props props: Props {}

    anchors.fill: parent
    anchors.margins: Tokens.padding.large

    spacing: Tokens.spacing.medium

    // NOTE(fork): the same batching clear as the sidebar's own clear-all (modules/sidebar/NotifDock.qml):
    // a handful of notifications close instantly, but dozens all vanishing in one frame looks broken
    Timer {
        id: clearTimer

        repeat: true
        triggeredOnStart: true
        interval: Math.max(15, Math.min(80, 69.8 - 12.3 * Math.log(Notifs.list.length)))
        onTriggered: {
            const group = Notifs.groups[0];
            if (!group) {
                stop();
                return;
            }

            let cleared = 0;
            for (const n of [...group.notifs]) {
                n.dismiss();
                cleared++;
                if (cleared > 30) {
                    interval = 5;
                    return;
                }
            }
        }
    }

    // NOTE(fork): a clear-all button beside the heading
    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        StyledText {
            Layout.fillWidth: true
            text: Notifs.list.length > 0 ? Tr.trN("%n notification", "%n notifications", Notifs.list.length) : Tr.tr("Notifications")
            color: Colours.palette.outline
            font: Tokens.font.mono.builders.small.weight(Font.Medium).build()
            elide: Text.ElideRight
        }

        IconButton {
            visible: Notifs.list.length > 0 && !Config.lock.hideNotifs
            type: IconButton.Text
            icon: "clear_all"
            font: Tokens.font.icon.medium
            onClicked: clearTimer.start()
        }
    }

    ClipRect {
        id: clipRect

        Layout.fillWidth: true
        Layout.fillHeight: true

        radius: Tokens.rounding.medium
        color: "transparent"

        Loader {
            asynchronous: true
            anchors.centerIn: parent
            active: opacity > 0
            opacity: (Notifs.list.length > 0 && !Config.lock.hideNotifs) || root.dinoShown ? 0 : 1

            sourceComponent: ColumnLayout {
                spacing: Tokens.spacing.largeIncreased

                Image {
                    Layout.preferredWidth: clipRect.width * 0.8
                    Layout.preferredHeight: Layout.preferredWidth * implicitHeight / Math.max(1, implicitWidth)

                    asynchronous: true
                    source: Paths.absolutePath(Config.paths.lockNoNotifsPic)
                    fillMode: Image.PreserveAspectFit
                    sourceSize.width: clipRect.width * 0.8 * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1)

                    layer.enabled: true
                    layer.effect: Colouriser {
                        colorizationColor: Colours.palette.outlineVariant
                        brightness: 1
                    }
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Config.lock.hideNotifs ? Tr.tr("Unlock for notifications") : Tr.tr("No notifications")
                    color: Colours.palette.outlineVariant
                    font: Tokens.font.mono.builders.large.weight(Font.Medium).build()
                }
            }

            Behavior on opacity {
                Anim {
                    type: Anim.StandardExtraLarge
                }
            }
        }

        StyledListView {
            id: list

            anchors.fill: parent
            visible: !Config.lock.hideNotifs && !root.dinoShown
            spacing: Tokens.spacing.small
            clip: true

            model: ScriptModel {
                values: [...Notifs.groups]
            }

            delegate: NotifGroupCard {
                required property NotifGroup modelData

                group: modelData
                container: list
                expanded: false
                expandable: false
                baseSurface: 1
            }

            add: Transition {
                Anim {
                    type: Anim.DefaultEffects
                    property: "opacity"
                    from: 0
                    to: 1
                }
                Anim {
                    property: "scale"
                    from: 0
                    to: 1
                }
            }

            remove: Transition {
                Anim {
                    type: Anim.DefaultEffects
                    property: "opacity"
                    to: 0
                }
                Anim {
                    property: "scale"
                    to: 0.6
                }
            }

            move: Transition {
                Anim {
                    type: Anim.DefaultEffects
                    properties: "opacity,scale"
                    to: 1
                }
                Anim {
                    property: "y"
                }
            }

            displaced: Transition {
                Anim {
                    type: Anim.DefaultEffects
                    properties: "opacity,scale"
                    to: 1
                }
                Anim {
                    property: "y"
                }
            }
        }

        // NOTE(fork): an empty dock is the way into a run of the dino game: the picture and line
        // that say there is nothing to read are the target
        MouseArea {
            anchors.fill: parent
            enabled: Config.lock.dinoGame && !root.dinoShown && (Notifs.list.length === 0 || Config.lock.hideNotifs)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor

            onClicked: {
                if (root.lock)
                    root.lock.dinoPlaying = true;
            }
        }

        StyledRect {
            anchors.fill: parent
            visible: root.dinoShown
            radius: Tokens.rounding.medium
            color: Colours.tPalette.surfaceContainerLow

            Loader {
                anchors.fill: parent
                active: root.dinoShown

                sourceComponent: NotifPopout.DinoGame {
                    live: root.dinoShown
                    best: root.props.dinoBest ?? 0
                    onBestBeaten: score => root.props.dinoBest = score
                    onExit: root.lock.dinoPlaying = false
                }
            }
        }
    }
}
