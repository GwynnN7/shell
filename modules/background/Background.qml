pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Multimedia
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.effects
import qs.components.plugins
import qs.services
import qs.utils
import qs.modules.nexus

Variants {
    model: Screens.screens.filter(s => GlobalConfig.forScreen(s.name).background.enabled)

    StyledWindow {
        id: win

        required property ShellScreen modelData

        // NOTE(fork): where the desk editor has put the desktop, published for the splash text
        // overlay (modules/bottomtext). It sits in a window of its own, so this is how it follows
        // the desktop into the editor's card instead of staying at the bottom of the screen. At
        // rest they are no offset and no scale
        readonly property alias deskCardX: deskEditor.cardX
        readonly property alias deskCardY: deskEditor.cardY
        readonly property alias deskCardScale: deskEditor.cardScale
        // How far the editor has the desktop covered, which the line has to go out of sight for
        readonly property alias deskCover: deskEditor.sessionCover

        screen: modelData
        name: "background"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: contentItem.Config.background.wallpaperEnabled ? WlrLayer.Background : WlrLayer.Bottom
        // The sticky note needs keys to be typed into, and move mode needs them for Escape. Anywhere
        // else a click on the desktop should leave the focused window alone
        WlrLayershell.keyboardFocus: (widgetsLoader.item?.wantsKeyboard ?? false) || (widgetsLoader.rearranging ?? false) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: contentItem.Config.background.wallpaperEnabled ? "black" : "transparent"
        surfaceFormat.opaque: false

        // NOTE(fork): the desktop's arrival when the shell starts or restarts. The wallpaper fades up
        // out of the black and settles from a slight zoom once its picture is decoded, rather than
        // snapping in whenever it happens to be ready; a beat later the clock, the shortcuts and the
        // widget cards rise in over it. Gives up waiting after a couple of seconds, so a slow or
        // missing wallpaper never leaves the desktop dark
        property real intro: 0
        property real introFront: 0
        readonly property bool wallReady: !contentItem.Config.background.wallpaperEnabled || (wallpaper.item?.ready ?? false)

        function startIntro(): void {
            if (win.intro === 0 && !introAnim.running)
                introAnim.start();
        }

        onWallReadyChanged: if (wallReady)
            startIntro()

        Timer {
            running: true
            interval: 2500
            onTriggered: win.startIntro()
        }

        ParallelAnimation {
            id: introAnim

            NumberAnimation {
                target: win
                property: "intro"
                to: 1
                duration: 1100 * Tokens.anim.durations.scale
                easing.type: Easing.OutCubic
            }

            SequentialAnimation {
                PauseAnimation {
                    duration: 300 * Tokens.anim.durations.scale
                }

                NumberAnimation {
                    target: win
                    property: "introFront"
                    to: 1
                    duration: 800 * Tokens.anim.durations.scale
                    easing.type: Easing.OutCubic
                }
            }
        }

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        // NOTE(fork): where the pointer is over the desktop, for plugins that follow it (the snow is brushed off with it).
        // On the window's root so it sees the pointer over the cards and the clock as well as the
        // wallpaper; it only watches, so every click still goes where it went before
        HoverHandler {
            id: deskHover

            blocking: false
        }

        // NOTE(fork): on an empty workspace the drawers window takes the pointer for its drag-to-open
        // strip below the border, which is right over the top row of cards. Its
        // Interactions area tracks the pointer over the whole screen in the same coordinates as this
        // window, so that is borrowed while the desktop itself can't see the pointer - unless
        // a panel is open on top, where sweeping it shouldn't touch what is hidden behind
        readonly property var drawersPointer: ShellState.componentsFor(modelData)?.interactionWrapper ?? null
        readonly property bool pointerFromDrawers: !deskHover.hovered && (drawersPointer?.containsMouse ?? false) && !(widgetsLoader.screenState?.dashboard ?? false) && !(widgetsLoader.screenState?.launcher ?? false)

        // NOTE(fork): what the desktop's plugin slots are handed, here so the overlay above windows
        // can read it as well (see modules/plugins). Described in novae-dots/plugins' CONTRIBUTING.md
        readonly property DesktopHost pluginHost: DesktopHost {
            screen: win.modelData
            covered: insets.hidden || PowerSaving.pausePlugins
            aboveWidgets: aboveWidgetsLayer
            widgetEdges: (widgetsLoader.item as DesktopWidgets)?.topEdges ?? null
            widgetsHidden: !widgetsLoader.item || ((widgetsLoader.item as DesktopWidgets)?.rearranging ?? false) || !widgetsLoader.visible
            widgetsOpacity: widgetsLoader.opacity
            floorInset: insets.barBottom
            pointerActive: deskHover.hovered || win.pointerFromDrawers
            pointer: win.pointerFromDrawers ? Qt.point(win.drawersPointer.mouseX, win.drawersPointer.mouseY) : deskHover.point.position
        }

        // Move mode is a mode, not a saved preference: it shouldn't survive the shell restarting
        Component.onCompleted: {
            if (widgetsLoader.screenState) {
                widgetsLoader.screenState.widgetEdit = false;
                widgetsLoader.screenState.deskEdit = false;
            }
            if (win.wallReady)
                win.startIntro();
        }

        ShellState.ComponentRef {
            screen: win.screen
            slot: "background"
            component: win
        }

        Item {
            id: insets

            // Space the bar takes on each edge (border thickness on edges without the bar)
            readonly property var barRef: ShellState.componentsFor(win.screen)?.bar
            readonly property real barLeft: (barRef?.onLeft ? barRef.contentThickness : Config.border.thickness)
            readonly property real barRight: (barRef?.onRight ? barRef.contentThickness : Config.border.thickness)
            readonly property real barTop: (barRef?.onTop ? barRef.contentThickness : Config.border.thickness)
            readonly property real barBottom: (barRef?.onBottom ? barRef.contentThickness : Config.border.thickness)

            // Whether tiled (non-floating) windows are covering this monitor's desktop; floating ones leave it visible
            readonly property var monitor: Hypr.monitorFor(win.screen)
            readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(monitor)
            readonly property bool occupied: !(monitor?.activeWorkspace?.toplevels?.values.every(t => t.lastIpcObject?.floating) ?? true)
            // Debounced fullscreen occlusion and Game mode suspension when windows cover this monitor
            property bool occluded: false
            readonly property bool deskSuspended: occluded || (PowerSaving.gameMode && occupied)

            // NOTE(fork): floating windows can hide the desktop just as well when they are big enough.
            // Sampled on a coarse grid across the monitor: true once nine points in ten are under a
            // window. Only things that cost something to run while nobody sees them (a plugin's snow) use
            // this; the widgets and icons still follow `occupied`
            readonly property bool hidden: {
                if (occupied)
                    return true;
                const mon = monitor;
                const wins = mon?.activeWorkspace?.toplevels?.values ?? [];
                if (!mon || wins.length === 0)
                    return false;
                const w = mon.width / mon.scale;
                const h = mon.height / mon.scale;
                const rects = wins.map(t => t.lastIpcObject).filter(o => o?.at && o?.size && !o.hidden).map(o => [o.at[0] - mon.x, o.at[1] - mon.y, o.size[0], o.size[1]]);
                let hit = 0;
                for (let i = 0; i < 16; i++) {
                    for (let j = 0; j < 10; j++) {
                        const x = (i + 0.5) * w / 16;
                        const y = (j + 0.5) * h / 10;
                        if (rects.some(r => x >= r[0] && x < r[0] + r[2] && y >= r[1] && y < r[1] + r[3]))
                            hit++;
                    }
                }
                return hit >= 144;
            }

            // Smoothed 0..1 visibility, shared so icons and widgets animate in sync
            property real occupiedProg: occupied ? 1 : 0
            // How far into rearranging the widgets the desktop is, so the soft blur behind the grid
            // comes and goes with the grid instead of popping in on one frame
            property real editProg: (widgetsLoader.screenState?.widgetEdit ?? false) ? 1 : 0

            function revealFor(hideWithWindows: bool): real {
                return hideWithWindows ? 1 - occupiedProg : 1;
            }

            onHasFullscreenChanged: {
                if (!hasFullscreen) {
                    occludeTimer.stop();
                    occluded = false;
                } else {
                    occludeTimer.restart();
                }
            }

            // Rearranging only makes sense on a desktop that can be seen. The surface sits under
            // every window, so a window opening over it would otherwise leave the mode running
            // unseen behind it, still holding the keyboard for its Escape
            onOccupiedChanged: {
                const state = widgetsLoader.screenState;
                // Swiped off the desk editor's workspace: the editor puts the monitor back itself
                const strayed = deskEditor.open && deskEditor.editorWorkspace >= 0 && (Hypr.monitorFor(win.screen)?.activeWorkspace?.id ?? -1) !== deskEditor.editorWorkspace;
                if (occupied && state?.widgetEdit && !strayed)
                    state.widgetEdit = false;
            }

            Behavior on occupiedProg {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            Behavior on editProg {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            Timer {
                id: occludeTimer

                interval: 750
                onTriggered: {
                    if (insets.hasFullscreen) {
                        insets.occluded = true;
                        Qt.callLater(() => {
                            MediaUtils.purgePixmapCache();
                            CUtils.releaseWindowResources(win);
                        });
                    }
                }
            }
        }

        // The same from the other side: asked for (from the launcher) while windows cover the
        // desktop, the mode is turned straight back down rather than opened where nobody can see it
        Connections {
            function onWidgetEditChanged(): void {
                const state = widgetsLoader.screenState;
                if (!state?.widgetEdit || !insets.occupied)
                    return;

                state.widgetEdit = false;
                Toaster.toast(Tr.tr("Desktop is covered"), Tr.tr("Clear the windows off this workspace to rearrange widgets"), "widgets", Toast.Info);
            }

            target: widgetsLoader.screenState
            ignoreUnknownSignals: true
        }

        // NOTE(fork): what is left round the desktop while the editor has it pulled back into a card
        StyledRect {
            anchors.fill: parent
            visible: deskEditor.progress > 0
            opacity: deskEditor.progress
            color: Colours.palette.surfaceContainerLowest
        }

        Elevation {
            x: deskEditor.cardX
            y: deskEditor.cardY
            width: win.width * deskEditor.cardScale
            height: win.height * deskEditor.cardScale
            radius: deskEditor.cardRadius
            visible: PowerSaving.shadows && deskEditor.progress > 0
            opacity: deskEditor.progress
            level: 3
        }

        // NOTE(fork): everything drawn on the desktop, in one layer the desktop editor can scale back
        // into a card (DeskEditor.qml). Untouched outside the editor: at progress 0 the transform is
        // the identity and the layer that rounds the card's corners is off
        Item {
            id: desk

            anchors.fill: parent
            transform: [
                Scale {
                    xScale: deskEditor.cardScale
                    yScale: deskEditor.cardScale
                },
                Translate {
                    x: deskEditor.cardX
                    y: deskEditor.cardY
                }
            ]
            layer.enabled: deskEditor.progress > 0
            layer.effect: Mask {
                maskSource: deskMask
            }

            Item {
                id: behindClock

                anchors.fill: parent
                // The start-up reveal (see `intro` on the window)
                opacity: win.intro
                scale: 1.06 - 0.06 * win.intro

                // Press and hold the bare wallpaper to change it, so the switcher is reachable from the
                // desktop itself rather than only through the launcher's command. Lowest of the window's
                // children, so a hold on the clock, an icon or a widget belongs to that instead, and only
                // while the desktop is uncovered: with windows over it there is no wallpaper to press on
                MouseArea {
                    property point pressedAt

                    // NOTE(fork): a left drag is handed to the plugins in the desktop's slots
                    function endDrag(): void {
                        if (!win.pluginHost.dragging)
                            return;
                        win.pluginHost.dragging = false;
                        win.pluginHost.dragEnded();
                    }

                    anchors.fill: parent
                    enabled: !insets.occupied && !deskEditor.open
                    acceptedButtons: Qt.LeftButton | Qt.RightButton

                    onPressed: mouse => pressedAt = Qt.point(mouse.x, mouse.y)
                    onPositionChanged: mouse => {
                        const host = win.pluginHost;
                        if (!(mouse.buttons & Qt.LeftButton))
                            return;
                        // Past the drag threshold before it counts, so a plain click or a hold still
                        // does what it did
                        if (!host.dragging) {
                            if (desktopSlot.items.length === 0 || Math.hypot(mouse.x - pressedAt.x, mouse.y - pressedAt.y) <= Qt.styleHints.startDragDistance)
                                return;
                            host.dragging = true;
                            host.dragStarted(pressedAt.x, pressedAt.y);
                        }
                        host.dragMoved(mouse.x, mouse.y);
                    }
                    onReleased: endDrag()
                    onCanceled: endDrag()
                    // NOTE(fork): a right-click is the desktop's menu, which opens the desktop editor
                    // (DeskMenu.qml). Mapped to the window, since this sits in the layer the editor scales
                    onClicked: mouse => {
                        if (mouse.button !== Qt.RightButton)
                            return;
                        const p = mapToItem(win.contentItem, mouse.x, mouse.y);
                        deskMenu.popup(p.x, p.y);
                    }
                    onPressAndHold: mouse => {
                        if (mouse.button !== Qt.LeftButton || win.pluginHost.dragging)
                            return;
                        const state = ShellState.forScreen(win.modelData);
                        if (!state)
                            return;

                        state.launcherSearchRequest = `${GlobalConfig.launcher.actionPrefix}wallpaper `;
                        state.launcher = true;
                    }
                }

                Loader {
                    id: wallpaper

                    asynchronous: true

                    anchors.fill: parent
                    active: Config.background.wallpaperEnabled

                    sourceComponent: Wallpaper {
                        screen: win.screen
                    }
                }

                Visualiser {
                    anchors.fill: parent
                    screen: win.modelData
                    wallpaper: wallpaper
                }
            }

            // NOTE(fork): the desktop softens while the widget layout is being rearranged, so the snapping
            // grid and the cards have something quiet behind them. The whole wallpaper layer is captured
            // rather than just the image, so the visualiser goes soft with it instead of staying sharp
            // over it; it only exists for as long as the mode does, and is skipped where blur is off
            Loader {
                id: editBlur

                anchors.fill: parent
                active: insets.editProg > 0 && PowerSaving.blur && deskEditor.progress < 1
                opacity: insets.editProg * (1 - deskEditor.progress)

                sourceComponent: MultiEffect {
                    source: capture

                    blurEnabled: true
                    blur: 0.6
                    blurMax: 32
                    autoPaddingEnabled: false

                    // A child, so it lets go of the window. In place under `source` it never did once unloaded, and
                    // the shell crashed when the monitor went away
                    ShaderEffectSource {
                        id: capture

                        anchors.fill: parent
                        visible: false
                        sourceItem: behindClock
                        live: true
                        textureSize: Qt.size(Math.max(1, Math.round(behindClock.width * 0.25)), Math.max(1, Math.round(behindClock.height * 0.25)))
                    }
                }
            }

            // Shared 0.25x blurred wallpaper backdrop for DesktopClock and glass DesktopCards
            Loader {
                id: blurredBackdrop

                readonly property bool clockWantsBlur: clockLoader.active && Config.background.desktopClock.background.enabled && Config.background.desktopClock.background.blur
                readonly property bool widgetsWantBlur: {
                    if (!widgetsLoader.active)
                        return false;
                    const dw = GlobalConfig.background.desktopWidgets;
                    if (dw.blur || dw.surfaceStyle === "blur" || dw.surfaceStyle === "frosted")
                        return true;
                    return dw.entries.values.some(e => e.enabled && (e.screen === "" || e.screen === win.modelData?.name) && (e.style === "blur" || e.style === "frosted"));
                }

                // Size the MultiEffect at 0.25x so its internal blur pyramid scales down too
                width: Math.max(1, Math.round(parent.width * 0.25))
                height: Math.max(1, Math.round(parent.height * 0.25))
                active: PowerSaving.blur && PowerSaving.transparency && (clockWantsBlur || widgetsWantBlur)

                sourceComponent: MultiEffect {
                    anchors.fill: parent
                    visible: false
                    source: capture
                    blurEnabled: true
                    blur: 0.9
                    blurMax: 32
                    autoPaddingEnabled: false
                    layer.enabled: true
                    layer.smooth: true

                    // A child, so it lets go of the window. In place under `source` it never did once unloaded, and
                    // the shell crashed when the monitor went away
                    ShaderEffectSource {
                        id: capture

                        anchors.fill: parent
                        visible: false
                        sourceItem: behindClock
                        live: true
                        textureSize: Qt.size(Math.max(1, Math.round(behindClock.width * 0.25)), Math.max(1, Math.round(behindClock.height * 0.25)))
                    }
                }
            }

            // NOTE(fork): the floor equalizer sits above the wallpaper but under the clock, the
            // shortcuts and the widget cards, so they still read over it
            Loader {
                id: floorEqualizer

                // Only as tall as the strip itself: a full-screen loader would resize the item to the
                // whole screen and stretch the bars to the top edge
                readonly property bool ceiling: (Config.background.floorEqualizer.position ?? "floor") === "ceiling"
                readonly property real reveal: insets.revealFor(Config.background.floorEqualizer.hideWithWindows ?? false)

                anchors.left: parent.left
                anchors.right: parent.right
                // On the ceiling it hangs from just under the top bar, which would otherwise cover it
                // Placed by y: swapping its top and bottom anchors left it stretched between the two
                y: ceiling ? insets.barTop : parent.height - height
                height: item ? item.maxBarHeight : 0
                asynchronous: true
                active: Config.background.floorEqualizer.enabled && !PowerSaving.pauseVisualisers && !insets.deskSuspended
                opacity: reveal
                visible: opacity > 0

                sourceComponent: FloorEqualizer {
                    screen: win.modelData
                    splitWidth: lyricsLoader.parting ? lyricsLoader.width + Tokens.padding.extraLarge * 2 : 0
                    splitCentre: lyricsLoader.x + lyricsLoader.width / 2
                }
            }

            // NOTE(fork): plugins that draw on the wallpaper, under the clock, the cards and every window
            PluginSlot {
                anchors.fill: parent
                slot: "background"
                host: win.pluginHost
            }

            Loader {
                id: clockLoader

                asynchronous: true
                opacity: win.introFront
                active: Config.background.desktopClock.enabled && !insets.deskSuspended

                anchors.leftMargin: Tokens.padding.extraLargeIncreased + insets.barLeft
                anchors.rightMargin: Tokens.padding.extraLargeIncreased + insets.barRight
                anchors.topMargin: Tokens.padding.extraLargeIncreased + insets.barTop
                anchors.bottomMargin: Tokens.padding.extraLargeIncreased + insets.barBottom

                state: Config.background.desktopClock.position
                states: [
                    State {
                        name: "top-left"

                        AnchorChanges {
                            target: clockLoader
                            anchors.top: parent.top
                            anchors.left: parent.left
                        }
                    },
                    State {
                        name: "top-center"

                        AnchorChanges {
                            target: clockLoader
                            anchors.top: parent.top
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    },
                    State {
                        name: "top-right"

                        AnchorChanges {
                            target: clockLoader
                            anchors.top: parent.top
                            anchors.right: parent.right
                        }
                    },
                    State {
                        name: "middle-left"

                        AnchorChanges {
                            target: clockLoader
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                        }
                    },
                    State {
                        name: "middle-center"

                        AnchorChanges {
                            target: clockLoader
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    },
                    State {
                        name: "middle-right"

                        AnchorChanges {
                            target: clockLoader
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                        }
                    },
                    State {
                        name: "bottom-left"

                        AnchorChanges {
                            target: clockLoader
                            anchors.bottom: parent.bottom
                            anchors.left: parent.left
                        }
                    },
                    State {
                        name: "bottom-center"

                        AnchorChanges {
                            target: clockLoader
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    },
                    State {
                        name: "bottom-right"

                        AnchorChanges {
                            target: clockLoader
                            anchors.bottom: parent.bottom
                            anchors.right: parent.right
                        }
                    }
                ]

                transitions: Transition {
                    AnchorAnim {}
                }

                sourceComponent: DesktopClock {
                    wallpaper: behindClock
                    blurredWallpaper: blurredBackdrop.item
                    absX: clockLoader.x
                    absY: clockLoader.y
                }
            }

            // Desktop app shortcuts
            Loader {
                id: iconsLoader

                readonly property string pos: Config.background.desktopIcons.position
                readonly property real reveal: insets.revealFor(Config.background.desktopIcons.hideWithWindows)

                // Unloaded outright while hidden behind windows, so it costs nothing (no timers, no services, no redraws)
                active: Config.background.desktopIcons.enabled && !insets.deskSuspended && reveal > 0
                visible: reveal > 0
                opacity: reveal * win.introFront
                scale: 0.94 + 0.06 * reveal * win.introFront
                transformOrigin: pos.endsWith("right") ? Item.Right : Item.Left
                transform: Translate {
                    x: (iconsLoader.pos.endsWith("right") ? 1 : -1) * 32 * (1 - iconsLoader.reveal)
                }
                height: parent.height - marginTop - marginBottom

                // Plain x/y bindings rather than anchors, so changing the position live can't leave stale anchors
                readonly property real marginLeft: Tokens.padding.extraLargeIncreased + insets.barLeft

                readonly property real marginRight: Tokens.padding.extraLargeIncreased + insets.barRight

                readonly property real marginTop: Tokens.padding.extraLargeIncreased + insets.barTop

                readonly property real marginBottom: Tokens.padding.extraLargeIncreased + insets.barBottom
                x: pos.endsWith("right") ? parent.width - width - marginRight : marginLeft
                y: pos.startsWith("bottom") ? parent.height - height - marginBottom : marginTop

                sourceComponent: DesktopIcons {
                    height: iconsLoader.height
                }
            }

            // Desktop widget stack
            Loader {
                id: widgetsLoader

                readonly property real reveal: insets.revealFor(GlobalConfig.background.desktopWidgets.hideWithWindows)
                readonly property var screenState: ShellState.forScreen(win.modelData)
                // Move mode holds the cards on screen, whether or not they would normally be faded out
                readonly property bool rearranging: screenState?.widgetEdit ?? false

                // Unloaded outright while hidden behind windows: the cards keep timers and system readings running,
                // and with windows open (most of the time) nobody can see them
                // NOTE(fork): kept loaded while the desktop editor is open, even with widgets switched off, so its
                // Widgets page and the Add widgets entry in the right-click menu have a picker to open
                active: (GlobalConfig.background.desktopWidgets.enabled && !insets.deskSuspended && (rearranging || reveal > 0)) || deskEditor.open
                visible: rearranging || reveal > 0
                opacity: rearranging ? 1 : reveal * win.introFront
                scale: 0.97 + 0.03 * reveal * win.introFront

                // The widgets' snapping grid spans the whole screen, so their cells mean the same thing everywhere
                x: 0
                y: 0
                width: parent.width
                height: parent.height

                // Brings the widgets' shared data cache up as the shell starts rather than when the first card
                // mounts, so its readings and GitHub calendar are already gathered the first time the desktop is
                // uncovered (see services/WidgetData.qml)
                Component.onCompleted: WidgetData.prime()

                sourceComponent: DesktopWidgets {
                    wallpaper: behindClock
                    blurredWallpaper: blurredBackdrop.item as Item
                    screenState: widgetsLoader.screenState
                    screenName: win.modelData?.name ?? ""
                    deskClear: !insets.occupied
                    // The notch centres on the screen minus the bar insets (see modules/drawers/Panels.qml), while the
                    // widget grid covers the whole screen, so the editor's button needs the same shift to sit under it
                    notchOffset: (insets.barLeft - insets.barRight) / 2
                    framed: deskEditor.open
                    pickerHost: deskEditor.pickerHost
                }
            }

            // Synced lyrics on the wallpaper (DesktopLyrics.qml)
            Loader {
                id: lyricsLoader

                readonly property real reveal: insets.revealFor(Config.background.desktopLyrics.hideWithWindows ?? true)
                readonly property string pos: Config.background.desktopLyrics.position ?? "bottom"
                readonly property real scaleFactor: Math.max(0.8, Math.min(1.8, Config.background.desktopLyrics.scale ?? 1))
                readonly property real boxHeight: Math.round(136 * scaleFactor)
                readonly property var notchItem: ShellState.componentsFor(win.screen)?.panels?.notch
                readonly property real notchH: notchItem ? Math.max(notchItem.height ?? 0, notchItem.implicitHeight ?? 0) : 0
                readonly property real topNotch: (Config.notch.edge ?? "top") === "top" ? notchH : 0
                readonly property real bottomNotch: (Config.notch.edge ?? "top") === "bottom" ? notchH : 0
                // NOTE(fork): with the visualiser along the same edge, the lyrics either sit in a gap it opens
                // for them or clear of the whole of it (background.desktopLyrics.visualiserLayout)
                readonly property bool sharesEdge: floorEqualizer.active && pos === (floorEqualizer.ceiling ? "top" : "bottom")
                readonly property bool split: sharesEdge && Config.background.desktopLyrics.visualiserLayout !== "above"
                // Whether there are lyrics on show to part for
                readonly property bool parting: split && reveal > 0.5 && ((item as DesktopLyrics)?.active ?? false)
                property real eqHeight: sharesEdge && !split && floorEqualizer.visible ? floorEqualizer.height : 0
                // The dock while it is up, following it as it slides in and out
                readonly property var dockItem: ShellState.componentsFor(win.screen)?.panels?.dock
                readonly property real dockHeight: dockItem?.visible ? dockItem.shownHeight * Math.max(0, 1 - dockItem.offsetScale) : 0
                // The splash text's line (modules/bottomtext), which is in a window of its own
                readonly property real splashHeight: GlobalConfig.utilities.bottomText.enabled ? splashMetrics.height + Tokens.padding.medium + Tokens.padding.large : 0
                readonly property real topInset: insets.barTop + topNotch + eqHeight + 24
                readonly property real bottomInset: insets.barBottom + Math.max(bottomNotch + eqHeight, dockHeight, splashHeight) + 24
                readonly property real room: parent.width - insets.barLeft - insets.barRight - 96

                asynchronous: true
                active: Config.background.desktopLyrics.enabled && (!PowerSaving.pauseLyrics || deskEditor.lyricsPreview) && !insets.deskSuspended && reveal > 0

                // Longer lines than half the screen wrap rather than push the visualiser off its sides
                width: split && item ? Math.min(room / 2, Math.max(240, (item as DesktopLyrics).widestLine)) : room
                x: insets.barLeft + 48 + (room - width) / 2
                y: pos === "top" ? topInset : pos === "center" ? Math.round((parent.height - boxHeight) / 2) : parent.height - boxHeight - bottomInset
                height: boxHeight

                sourceComponent: DesktopLyrics {
                    anchors.fill: parent
                    screen: win.modelData
                    // NOTE(fork): comes in with the rest of the desktop as the shell starts
                    reveal: lyricsLoader.reveal * win.introFront
                    preview: deskEditor.lyricsPreview
                }

                Behavior on eqHeight {
                    Anim {
                        type: Anim.DefaultSpatial
                    }
                }

                FontMetrics {
                    id: splashMetrics

                    font: Tokens.font.body.small
                }
            }

            // Where a plugin in the background slot can put what belongs on top of the widget cards
            Item {
                id: aboveWidgetsLayer

                anchors.fill: parent
            }

            // NOTE(fork): plugins that draw over the icons and widgets. Same coordinates as the
            // wallpaper's MouseArea that reports the drags, both filling the desk
            PluginSlot {
                id: desktopSlot

                anchors.fill: parent
                slot: "desktop"
                host: win.pluginHost
            }
        }

        // The card's shape, in the desk's own (unscaled) coordinates, so its corner comes out at the
        // editor's radius once the desk is scaled down
        Rectangle {
            id: deskMask

            width: desk.width
            height: desk.height
            radius: deskEditor.cardRadius / Math.max(0.01, deskEditor.cardScale)
            visible: false
            layer.enabled: deskEditor.progress > 0
        }

        DeskEditor {
            id: deskEditor

            anchors.fill: parent
            screen: win.modelData
            screenState: widgetsLoader.screenState
            widgets: widgetsLoader.item as DesktopWidgets
            occupied: (insets.monitor?.activeWorkspace?.toplevels?.values.length ?? 0) > 0
            insetLeft: insets.barLeft
            insetRight: insets.barRight
            insetTop: insets.barTop
            insetBottom: insets.barBottom
            notchOffset: (insets.barLeft - insets.barRight) / 2
        }

        DeskMenu {
            id: deskMenu

            anchors.fill: parent
            // NOTE(fork): carries out the entry picked, by its id in utils/DeskMenuCatalog.qml
            onChosen: entryId => {
                const shell = ShellState.forScreen(win.modelData);
                const apps = GlobalConfig.general.apps;
                const action = Plugins.actions[entryId];
                if (action) {
                    action.run(win.modelData.name);
                    return;
                }
                switch (entryId) {
                // Wallpapers stay with the launcher's switcher, as a press and hold opens it
                case "wallpaper":
                    if (!shell)
                        return;
                    shell.launcherSearchRequest = `${GlobalConfig.launcher.actionPrefix}wallpaper `;
                    shell.launcher = true;
                    return;
                case "randomWallpaper":
                    WallpaperSelection.setRandom(win.modelData.name);
                    return;
                case "screenshot":
                    ShellState.openScreenshot(false);
                    return;
                case "ocr":
                    ShellState.runRegionTool("ocr", []);
                    return;
                case "lens":
                    ShellState.runRegionTool("lens", apps.browser);
                    return;
                case "colourPicker":
                    Quickshell.execDetached(["bash", `${Quickshell.shellDir}/assets/colourpicker.sh`]);
                    return;
                case "terminal":
                    AppLauncher.exec([...apps.terminal], Paths.home);
                    return;
                case "files":
                    AppLauncher.exec([...apps.explorer, Paths.home]);
                    return;
                case "launcher":
                    if (!shell)
                        return;
                    shell.launcherSearchRequest = "";
                    shell.launcher = true;
                    return;
                case "clipboard":
                    if (!shell || !GlobalConfig.launcher.enableClipboard)
                        return;
                    shell.launcherSearchRequest = "";
                    shell.launcherClipboardMode = true;
                    shell.launcher = true;
                    return;
                case "overview":
                    if (shell)
                        shell.overview = true;
                    return;
                case "nexus":
                    WindowFactory.create();
                    return;
                case "customiseMenu":
                    WindowFactory.create(null, {
                        startPage: "panels",
                        startSubPages: [26]
                    });
                    return;
                case "lock":
                    ShellState.lockSession();
                    return;
                case "session":
                    if (shell)
                        shell.session = true;
                    return;
                }

                // The rest open the desktop editor on the page that does the job
                const pages = {
                    editDesktop: "",
                    addWidgets: "widgets",
                    splashText: "text"
                };
                const state = widgetsLoader.screenState;
                if (!state)
                    return;
                state.deskEditPage = pages[entryId] ?? entryId;
                state.deskEdit = true;
            }
        }
    }
}
