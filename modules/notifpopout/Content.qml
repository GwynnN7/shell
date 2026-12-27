pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.notepadpopout as NotepadPopout
import qs.modules.sidebar as Sidebar
import qs.modules.todopopout as TodoPopout

// Sits on the drawers window's frame (see Wrapper.qml), so there is no background of its own: the panel's
// morphing blob is the surface, and the content rests on it in the same containers the sidebar uses.
//
// Its tabs are moved between with the same swipe that opens the popout: the notification dock,
// the to-do list, the notepad and whatever plugins add, so they all sit in the one panel that swipe already reaches rather than each needing a
// window of its own. The dock is always the first tab; each of the others can be turned off in the
// settings. The dino game is not a tab: with nothing to read, the notification dock turns into it
// on space, and turns back when it is closed.
Item {
    id: root

    required property ScreenState screenState
    required property var props
    // Whether the popout is on screen (or animating out): the local player controls, which follow the playback
    // position many times a second, are only built then
    property bool shown: true

    // The tabs that are turned on, in order. The notification dock is always the first one
    // (see services/SidebarTabs.qml)
    readonly property var tabs: SidebarTabs.keys
    // The current tab's index in that list. Lives on the screen state as a key so turning a tab
    // off doesn't leave the remembered position pointing at its neighbour, and so closing the
    // popout doesn't send it back to the first tab
    readonly property int tab: Math.max(0, root.tabs.indexOf(root.screenState.notifPopoutTabKey))
    // Where the tab switch is, in tabs: follows the tab through an animation, and is what
    // everything that moves between the panes below reads
    property real tabPos: root.tab
    // How many notifications are up, which is what makes the dino game reachable: it is the
    // reward for an empty dock, not something to play over the things waiting to be read
    readonly property int notifCount: Notifs.list.length
    // The dino game is up in place of the empty notification dock, started with space and put
    // away again by its close button. On the screen state so the drawer knows to take the keys
    readonly property bool dinoShown: root.screenState.dinoGame && Config.sidebar.dinoGame

    // A plugin's panel that has taken the card over, such as the phone's storage, so closing it returns
    // to the tab that was on show
    readonly property string pluginPanel: root.screenState.pluginPanel
    readonly property bool panelShown: root.pluginPanel in Plugins.panels

    // The timer, reached from the timer button in the utilities panel: it takes the card over rather than being
    // another tab, since it is not one of the things the tab bar is for
    readonly property bool timerShown: root.screenState.timerPane

    function showTab(index: int): void {
        const key = SidebarTabs.keys[index];
        if (key)
            root.screenState.notifPopoutTabKey = key;
    }

    // Round to the other end past the last one
    function cycleTab(delta: int): void {
        root.showTab((root.tab + delta + root.tabs.length) % root.tabs.length);
    }

    // Turning the tab that is on show off, or a remembered tab left over from before, leaves the
    // tab bar with no tab it can accept
    function closeHiddenTab(): void {
        if (!SidebarTabs.isEnabled(root.screenState.notifPopoutTabKey))
            root.screenState.notifPopoutTabKey = "notifications";
    }

    Component.onCompleted: root.closeHiddenTab()

    // NOTE(fork): a two-finger swipe sideways on the touchpad, with the pointer over the panel, moves
    // between the tabs: right to left for the next one, left to right for the one before. One tab
    // per swipe; the swipe has to pause before it can turn another
    WheelHandler {
        id: tabSwipe

        property real travel
        property bool turned

        acceptedDevices: PointerDevice.TouchPad
        orientation: Qt.Horizontal
        target: null

        onWheel: e => {
            if (Math.abs(e.pixelDelta.x) <= Math.abs(e.pixelDelta.y))
                return;
            swipeRest.restart();
            if (turned)
                return;
            // The way the fingers moved, whichever way round scrolling is set to go
            travel += e.inverted ? e.pixelDelta.x : -e.pixelDelta.x;
            if (Math.abs(travel) < 90)
                return;
            const next = root.tab + (travel < 0 ? 1 : -1);
            turned = true;
            if (next >= 0 && next < root.tabs.length)
                root.showTab(next);
        }
    }

    Timer {
        id: swipeRest

        interval: 220
        onTriggered: {
            tabSwipe.travel = 0;
            tabSwipe.turned = false;
        }
    }

    onTabChanged: {
        if (root.tab !== 0)
            root.screenState.dinoGame = false;
    }

    // Closing the sidebar puts the tabs back, so neither the timer panel nor a run in the
    // notification dock greets the next open
    onShownChanged: {
        if (!root.shown) {
            root.screenState.timerPane = false;
            root.screenState.dinoGame = false;
        }
    }

    Behavior on tabPos {
        Anim {
            type: Anim.DefaultSpatial
        }
    }

    Connections {
        // A tab turned off in the settings while it is on show goes back to the first one
        function onKeysChanged(): void {
            root.closeHiddenTab();
        }

        target: SidebarTabs
    }

    // Space starts the dino game while the dock has nothing to read. A window shortcut rather than
    // a key handler on the dock, because the to-do tab keeps the window's focus item and a key
    // handler on the dock never gets the focus it would need to see the press
    Shortcut {
        enabled: root.Config.sidebar.dinoGame && root.tab === 0 && root.shown && root.notifCount === 0 && !root.dinoShown
        sequence: "Space"

        onActivated: root.screenState.dinoGame = true
    }

    Shortcut {
        enabled: root.shown && !root.panelShown && !root.timerShown
        sequence: "Alt+Right"

        onActivated: root.cycleTab(1)
    }

    Shortcut {
        enabled: root.shown && !root.panelShown && !root.timerShown
        sequence: "Alt+Left"

        onActivated: root.cycleTab(-1)
    }

    StyledRect {
        anchors.fill: parent
        visible: root.panelShown

        radius: Tokens.rounding.large
        color: Colours.tPalette.surfaceContainerLow

        Loader {
            // Whatever the plugin made it from, it has the properties the guide asks for
            readonly property var panel: item

            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            source: Plugins.panels[root.pluginPanel]?.source ?? ""
            onLoaded: {
                panel.screenState = root.screenState;
                panel.argument = root.screenState.pluginPanelArgument;
            }
            onStatusChanged: if (status === Loader.Error)
                Plugins.fail(root.pluginPanel, Qt.createComponent(source).errorString())
        }
    }

    StyledRect {
        anchors.fill: parent
        visible: root.timerShown

        radius: Tokens.rounding.large
        color: Colours.tPalette.surfaceContainerLow

        TimerPane {
            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.medium

        visible: !root.panelShown && !root.timerShown
        enabled: !root.panelShown && !root.timerShown

        SegmentedBar {
            Layout.fillWidth: true
            // Icon-only: the full labels ("Notifications" is a long word) don't fit this
            // panel's width without the icon and text squeezing into each other
            compact: true

            model: root.tabs.map(key => {
                switch (key) {
                case "todo":
                    return {
                        icon: "checklist",
                        text: Tr.tr("To-do")
                    };
                case "notes":
                    return {
                        icon: "edit_note",
                        text: Tr.tr("Notepad")
                    };
                case "notifications":
                    return {
                        icon: "notifications",
                        text: Tr.tr("Notifications")
                    };
                default:
                    return {
                        icon: Plugins.sidebars[key]?.icon ?? "extension",
                        text: Plugins.sidebars[key]?.name ?? ""
                    };
                }
            })
            currentIndex: root.tab
            onActivated: index => root.showTab(index)
        }

        // The panes sit side by side and slide past each other, fading as they go, so switching
        // reads as moving along rather than as one thing replacing another
        Item {
            id: panes

            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            StyledRect {
                id: notifPane

                readonly property real offset: 0 - root.tabPos

                x: offset * panes.width * 0.6
                width: panes.width
                height: panes.height
                opacity: 1 - Math.min(1, Math.abs(offset))
                visible: opacity > 0
                radius: Tokens.rounding.large
                color: Colours.tPalette.surfaceContainerLow

                Sidebar.NotifDock {
                    anchors.fill: parent
                    // Nothing of the dock is left showing behind the game: not its heading, and
                    // not the picture and line that say there is nothing to read
                    visible: !root.dinoShown

                    props: root.props
                    screenState: root.screenState
                }

                // Only built while it is being played, so an idle dock costs nothing and every
                // run starts from the top
                Loader {
                    anchors.fill: parent
                    active: root.dinoShown

                    sourceComponent: DinoGame {
                        live: root.tab === 0 && root.shown
                        best: root.props.dinoBest ?? 0
                        onBestBeaten: score => root.props.dinoBest = score
                        onExit: root.screenState.dinoGame = false
                    }
                }
            }

            StyledRect {
                id: todoPane

                readonly property real offset: root.tabs.indexOf("todo") - root.tabPos

                x: offset * panes.width * 0.6
                width: panes.width
                height: panes.height
                opacity: 1 - Math.min(1, Math.abs(offset))
                visible: opacity > 0
                radius: Tokens.rounding.large
                color: Colours.tPalette.surfaceContainerLow

                TodoPopout.Content {
                    anchors.fill: parent

                    open: root.screenState.notifPopoutTabKey === "todo"
                    screenState: root.screenState
                }
            }

            StyledRect {
                id: notepadPane

                readonly property real offset: root.tabs.indexOf("notes") - root.tabPos

                x: offset * panes.width * 0.6
                width: panes.width
                height: panes.height
                opacity: 1 - Math.min(1, Math.abs(offset))
                visible: opacity > 0
                radius: Tokens.rounding.large
                color: Colours.tPalette.surfaceContainerLow

                NotepadPopout.Content {
                    anchors.fill: parent

                    open: root.screenState.notifPopoutTabKey === "notes"
                    screenState: root.screenState
                }
            }

            // One for each tab a plugin adds
            Repeater {
                model: ScriptModel {
                    values: root.tabs.filter(key => key in Plugins.sidebars)
                }

                PluginTab {
                    required property string modelData
                    readonly property real offset: root.tabs.indexOf(modelData) - root.tabPos

                    pluginId: modelData
                    screenState: root.screenState
                    x: offset * panes.width * 0.6
                    width: panes.width
                    height: panes.height
                    opacity: 1 - Math.min(1, Math.abs(offset))
                    visible: opacity > 0
                }
            }
        }

        // What a plugin's tab keeps under the panes, such as the controls under the music library. They
        // grow in and out with their tab rather than popping the panes' height about
        Repeater {
            model: ScriptModel {
                values: root.tabs.filter(key => Plugins.sidebars[key]?.footer)
            }

            Loader {
                id: footer

                required property string modelData
                readonly property int tabIndex: root.tabs.indexOf(modelData)
                // Right on its tab, fading out towards either neighbour
                readonly property real near: Math.max(0, 1 - Math.abs(root.tabPos - tabIndex))

                Layout.fillWidth: true
                Layout.leftMargin: Tokens.padding.medium
                Layout.rightMargin: Tokens.padding.medium
                Layout.preferredHeight: (implicitHeight || 64) * near
                visible: near > 0.01
                opacity: near
                clip: true
                active: root.shown && (root.tab === tabIndex || near > 0.01)
                source: Plugins.sidebars[modelData]?.footer ?? ""
                onStatusChanged: if (status === Loader.Error)
                    Plugins.fail(modelData, Qt.createComponent(source).errorString())
            }
        }
    }
}
