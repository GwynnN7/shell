pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.modules.nexus
import qs.modules.nexus.common
import qs.modules.nexus.pages.assets
import qs.modules.nexus.pages.panels

// NOTE(fork): a page of Nexus's settings, hosted in the desktop editor's drawer (DeskEditor.qml): the
// line along the bottom of the screen ("text"), the lyrics on the wallpaper together with the
// visualizer ("music"), the session menu ("session") and where the parts of the shell sit ("layout"), whose
// map is the desktop in the editor's card. Each has the settings Nexus has, with a NexusState
// of its own, the same way DeskPanel.qml hosts the panel pages - only these are a single page each,
// with no short page and no stack above them
Item {
    id: root

    required property ShellScreen screen
    // Which page to show, one of `order`
    required property string kind

    // The editor's own, which its map over the desktop is drawn from
    required property LayoutSlots slots

    // As their buttons sit in the toolbar
    readonly property list<string> order: ["layout", "text", "music", "session"]

    NexusState {
        id: nState

        screen: root.screen
    }

    // The drawer has nowhere to go back to, so the pages open without their back arrow
    Page {
        key: "layout"
        sourceComponent: PageBase {
            id: layout

            nState: nState
            title: Tr.tr("Layout")

            LayoutControls {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                width: layout.cappedWidth
                slots: root.slots
            }
        }
    }

    Page {
        key: "text"
        sourceComponent: BottomTextsPage {
            nState: nState
            isSubPage: false
        }
    }

    Page {
        key: "music"
        sourceComponent: PageBase {
            id: music

            nState: nState
            title: Tr.tr("Lyrics & visualizer")

            ColumnLayout {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                width: music.cappedWidth
                spacing: Tokens.spacing.extraSmall / 2

                LyricsRows {
                    Layout.fillWidth: true
                }

                EqualizerRows {
                    Layout.fillWidth: true
                    first: false
                }
            }
        }
    }

    Page {
        key: "session"
        sourceComponent: SessionPanel {
            nState: nState
            isSubPage: false
        }
    }

    // NOTE(fork): the pages slide past each other when switching, in the order their buttons sit in
    // the toolbar, rather than one blinking into the other's place
    component Page: Loader {
        required property string key
        readonly property bool current: root.kind === key

        x: current ? 0 : (root.order.indexOf(key) < root.order.indexOf(root.kind) ? -1 : 1) * root.width * 0.15
        width: root.width
        height: root.height
        active: current || opacity > 0
        opacity: current ? 1 : 0
        visible: opacity > 0
        enabled: current

        Behavior on x {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }
}
