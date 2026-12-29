import QtQuick
import QtQuick.Layouts
import Quickshell
import M3Shapes
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.dashboard.media

// NOTE(fork): one media tab for both the external MPRIS players and the in-shell local
// player. The player keeps the original layout: browsing the music and picking what to play
// lives in the notification popout's library tab, so this tab is only about controlling
// whatever is playing.
Item {
    id: root

    required property ScreenState screenState
    // Whether this is the dashboard tab on show
    property bool current: true

    // Whether the tab is controlling the in-shell player instead of an MPRIS player
    property bool useLocal
    // The plugin whose panel the user switched the tab over to, such as the equalizer. Only until the
    // dashboard closes: it always opens on the player
    property string panelToggled
    // Whether the user opened the per-app volume drawer under the player
    property bool appVolumesToggled

    readonly property MediaSource localSource: MediaSource {
        local: true
    }
    readonly property MediaSource mprisSource: MediaSource {
        mpris: Players.active
        trackVolume: true
    }
    // Nothing external means the in-shell player is the only thing to control
    readonly property bool localActive: root.useLocal || !Players.active
    readonly property MediaSource source: root.localActive ? root.localSource : root.mprisSource

    // It takes the whole tab over from the player, and only stays up while its plugin is installed
    readonly property bool panelOpen: root.panelToggled in Plugins.mediaPanels

    // Per-app volumes need no switch of their own: there is always something to list once an app
    // is playing
    readonly property bool appVolumesOpen: root.appVolumesToggled
    // The tab grows by the drawer, rather than the drawer eating into the player
    readonly property bool drawerOpen: root.appVolumesOpen
    // How much the drawer adds to the tab (and so to the dashboard) while it is open
    readonly property real drawerHeight: root.drawerOpen ? 320 : 0
    // Breathing room between the player and the drawer, on top of the layout's own spacing, so the
    // drawer opens clear of the controls instead of on top of them
    readonly property real drawerGap: Tokens.spacing.large
    // Room the fixed tab height leaves for the player, and the height the player actually needs.
    // A track with a volume row, or the placeholder, is taller than that room; the tab grows to
    // match rather than cutting the bottom off the controls.
    readonly property real playerRoom: Tokens.sizes.dashboard.mediaTabHeight - Tokens.padding.large * 2 - header.height - Tokens.spacing.small * 2
    readonly property real playerHeight: Math.max(root.playerRoom, content.implicitHeight, noMedia.implicitHeight)

    // External players plus the in-shell player, for the source picker. Only players that actually
    // have a track are offered (see Players.hasMedia), so one sitting there with nothing loaded
    // cannot be picked only to show an empty player
    readonly property var sourceOptions: {
        const options = [];
        for (const player of Players.mediaPlayers)
            options.push({
                kind: "mpris",
                player: player,
                label: Players.getIdentity(player)
            });
        if (Music.available)
            options.push({
                kind: "local",
                player: null,
                label: Tr.tr("Novae player")
            });
        return options;
    }

    function selectSource(option): void {
        if (option.kind === "local") {
            root.useLocal = true;
            return;
        }
        root.useLocal = false;
        Players.pick(option.player);
    }

    implicitWidth: Tokens.sizes.dashboard.mediaTabWidth
    // The player and the drawer both grow the tab rather than eating into each other, so the
    // controls keep the height they have while the drawer is closed and the drawer stays below
    // whatever the player is showing
    implicitHeight: root.panelOpen ? Math.max(Tokens.sizes.dashboard.mediaTabHeight, pluginPanel.implicitHeight) : Tokens.sizes.dashboard.mediaTabHeight + (root.drawerOpen ? root.drawerHeight + root.drawerGap : 0) + Math.max(0, root.playerHeight - root.playerRoom)

    onPanelToggledChanged: if (panelToggled)
        pluginPanel.lastPanel = panelToggled

    // The dashboard is unloaded as it closes, which forgets the panel, but not if it is opened again
    // before it has finished closing
    Connections {
        function onDashboardChanged(): void {
            if (root.screenState.dashboard)
                root.panelToggled = "";
        }

        target: root.screenState
    }

    // The tab follows the audio: when the active player switches on its own, leave the local player
    Connections {
        function onAutoSwitched(): void {
            // Not away from the local player while it is what is playing and was chosen
            if (!(root.useLocal && Music.playing))
                root.useLocal = false;
        }

        target: Players
    }

    // The other direction: the local player starting on its own (picked in the sidebar's library,
    // not through this tab's own selector) should switch the tab to it the same way an MPRIS
    // player taking over switches the tab away from it
    Connections {
        function onPlayingChanged(): void {
            if (Music.playing)
                root.useLocal = true;
        }

        target: Music
    }

    Connections {
        function onClosed(): void {
            root.panelToggled = "";
        }

        target: pluginPanel.item
        ignoreUnknownSignals: true
    }

    BackgroundShapes {
        anchors.fill: parent
        opacity: player.opacity
        visible: opacity > 0
        playing: root.current && !root.panelOpen && root.source.isPlaying
    }

    // In place of the player while it is toggled on. Its own button sits where the player's does, so
    // the same spot switches back and forth
    Loader {
        id: pluginPanel

        // The one on show, or the one fading out. Whatever the plugin made it from, it has the
        // properties the guide asks for
        property string lastPanel
        readonly property var panel: item

        anchors.fill: parent
        active: root.panelOpen || opacity > 0
        visible: opacity > 0
        enabled: root.panelOpen
        opacity: root.panelOpen ? 1 : 0

        source: Plugins.mediaPanels[lastPanel]?.source ?? ""
        onLoaded: panel.controlsActive = Qt.binding(() => root.current && root.panelOpen)
        onStatusChanged: if (status === Loader.Error)
            Plugins.fail(lastPanel, Qt.createComponent(source).errorString())

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    ColumnLayout {
        id: player

        // Derive height from the base player height plus the drawer's integer animated height/margin
        // so the upper row (cover, controls, lyrics) keeps a constant height with no sub-pixel jitter
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.large
        height: Math.round(Tokens.sizes.dashboard.mediaTabHeight + Math.max(0, root.playerHeight - root.playerRoom) - anchors.topMargin - anchors.bottomMargin) + drawer.animHeight + drawer.animMargin
        spacing: Tokens.spacing.small
        opacity: root.panelOpen ? 0 : 1
        visible: opacity > 0
        enabled: !root.panelOpen

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Tokens.spacing.extraLarge

            // The player's own column. The header belongs over the cover and details rather than
            // across the whole tab, which is what lets the lyrics column beside it run the full
            // height of the tab instead of starting below the header
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Tokens.spacing.small

                RowLayout {
                    id: header

                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall

                    Repeater {
                        model: ScriptModel {
                            values: Object.keys(Plugins.mediaPanels)
                        }

                        IconButton {
                            required property string modelData

                            icon: Plugins.mediaPanels[modelData]?.icon ?? "extension"
                            type: IconButton.Tonal
                            isToggle: true
                            checked: root.panelToggled === modelData
                            onClicked: root.panelToggled = modelData
                        }
                    }

                    IconButton {
                        icon: "tune"
                        type: root.appVolumesOpen ? IconButton.Filled : IconButton.Tonal
                        isToggle: true
                        checked: root.appVolumesOpen
                        onClicked: root.appVolumesToggled = !root.appVolumesToggled
                    }

                    // Sits just right of the drawer toggles rather than out at the right hand end,
                    // so the menu that comes out of it drops over the cover and details and leaves
                    // the lyrics column clear
                    SplitButton {
                        id: sourcePicker

                        readonly property MenuItem currentOption: {
                            const local = root.localActive;
                            const activePlayer = Players.active;
                            return sourceItems.instances.find(i => local ? i.modelData.kind === "local" : i.modelData.player === activePlayer) ?? null;
                        }

                        // Dropdown arrow leading, ahead of the name of the media system being
                        // controlled
                        expandOnLeft: true
                        menuItems: sourceItems.instances
                        // Drops down rather than up: the header sits at the top of the tab, so
                        // there is far more room below the button than above it, and Menu still
                        // flips it back up by itself if one ever grows too tall to fit (see
                        // Menu.effectiveAbove). With the arrow leading, SplitButton lays the menu
                        // out under it, so the menu starts at the left edge of the selector
                        // rather than out at the far end of the label
                        menu.onItemSelected: item => root.selectSource((item as SourceItem).modelData)
                        fallbackIcon: "music_note"
                        fallbackText: Tr.trCtx("No players", "no media players active")

                        // Keep active synced even after Menu's click handler assigns active imperatively
                        Binding {
                            target: sourcePicker
                            property: "active"
                            value: sourcePicker.currentOption
                            restoreMode: Binding.RestoreNone
                        }

                        WheelHandler {
                            property real accum: 0

                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            orientation: Qt.Vertical
                            onWheel: event => {
                                const opts = root.sourceOptions;
                                if (opts.length < 2 || event.angleDelta.y === 0)
                                    return;
                                if ((accum > 0 && event.angleDelta.y < 0) || (accum < 0 && event.angleDelta.y > 0))
                                    accum = 0;
                                accum += event.angleDelta.y;
                                if (Math.abs(accum) < 120) {
                                    event.accepted = true;
                                    return;
                                }
                                const step = accum > 0 ? -1 : 1;
                                accum = 0;
                                const idx = opts.findIndex(o => root.localActive ? o.kind === "local" : o.player === Players.active);
                                const next = (Math.max(0, idx) + step + opts.length) % opts.length;
                                root.selectSource(opts[next]);
                                event.accepted = true;
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Tokens.spacing.extraLarge

                    CoverVisualiser {
                        Layout.fillHeight: true
                        implicitWidth: Tokens.sizes.dashboard.mediaSectionWidth
                        source: root.source
                        active: root.current && !root.panelOpen
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        state: root.source.available ? "" : "noMedia"

                        states: State {
                            name: "noMedia"

                            PropertyChanges {
                                noMedia.opacity: 1
                                content.opacity: 0
                            }
                        }

                        transitions: [
                            Transition {
                                from: ""

                                SequentialAnimation {
                                    Anim {
                                        target: content
                                        property: "opacity"
                                        type: Anim.DefaultEffects
                                    }
                                    Anim {
                                        target: noMedia
                                        property: "opacity"
                                        type: Anim.SlowEffects
                                    }
                                }
                            },
                            Transition {
                                to: ""

                                SequentialAnimation {
                                    Anim {
                                        target: noMedia
                                        property: "opacity"
                                        type: Anim.DefaultEffects
                                    }
                                    Anim {
                                        target: content
                                        property: "opacity"
                                        type: Anim.SlowEffects
                                    }
                                }
                            }
                        ]

                        Loader {
                            id: noMedia

                            anchors.centerIn: parent
                            asynchronous: true
                            active: opacity > 0
                            opacity: 0

                            sourceComponent: ColumnLayout {
                                spacing: Tokens.spacing.small

                                MaterialShape {
                                    Layout.topMargin: (pathBounds().height - implicitSize) / 2
                                    Layout.bottomMargin: (pathBounds().height - implicitSize) / 2 + Tokens.spacing.small
                                    Layout.alignment: Qt.AlignHCenter
                                    color: Colours.palette.primaryContainer
                                    implicitSize: icon.implicitHeight + Tokens.padding.extraLarge * 2
                                    shape: MaterialShape.ClamShell

                                    Behavior on color {
                                        CAnim {}
                                    }

                                    MaterialIcon {
                                        id: icon

                                        anchors.centerIn: parent
                                        text: "queue_music"
                                        fontStyle: Tokens.font.icon.builders.large.scale(2).build()
                                        color: Colours.palette.onPrimaryContainer
                                    }
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: Tr.tr("Nothing playing")
                                    font: Tokens.font.headline.medium
                                }

                                StyledText {
                                    text: Tr.tr("Pick something in the sidebar to play it here")
                                    color: Colours.palette.onSurfaceVariant
                                    font: Tokens.font.body.large
                                }
                            }
                        }

                        Loader {
                            id: content

                            anchors.fill: parent
                            asynchronous: true
                            active: opacity > 0

                            // Still in a layout of its own, so the details keep to their own height
                            // and stay centred in the column rather than being stretched by the
                            // loader
                            sourceComponent: RowLayout {
                                id: detailsRow

                                property bool active: true

                                Details {
                                    Layout.fillWidth: true
                                    source: root.source
                                    active: detailsRow.active
                                }
                            }
                        }

                        Binding {
                            target: content.item
                            property: "active"
                            value: root.current && !root.panelOpen
                            when: content.item !== null
                        }
                    }
                }
            }

            // Spans the tab beside the player, since the header above only covers the player's own
            // column: the lyrics are as tall as the two of them together
            LyricsPane {
                Layout.fillHeight: true
                implicitWidth: Tokens.sizes.dashboard.mediaSectionWidth
                source: root.source
                active: root.current && !root.panelOpen
            }
        }

        // The drawer under the player, so the tab grows rather than the player shrinking
        Item {
            id: drawer

            property real reveal: root.drawerOpen ? 1 : 0
            readonly property int animMargin: Math.round(reveal * root.drawerGap)
            readonly property int animHeight: Math.round(reveal * root.drawerHeight)

            Layout.fillWidth: true
            Layout.topMargin: animMargin
            Layout.preferredHeight: animHeight
            Layout.minimumHeight: 0
            clip: true

            Behavior on reveal {
                Anim {}
            }

            AppVolumesPanel {
                anchors.fill: parent
                opacity: root.appVolumesOpen ? 1 : 0
                enabled: root.appVolumesOpen

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }
    }

    Variants {
        id: sourceItems

        model: root.sourceOptions

        SourceItem {}
    }

    component SourceItem: MenuItem {
        required property var modelData

        text: modelData.label
        icon: modelData.kind === "local" ? "library_music" : "music_note"
        activeIcon: modelData.kind === "local" ? "library_music" : "animated_images"
    }
}
