pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.Services
import qs.components
import qs.services
import qs.utils
import qs.modules.bar.components as BarComponents
import "Dial.js" as Dial

// The session menu: a dial in the corner the bar's power button is in, over a panel that covers the
// screen. From caelestia-powermenu by DevMagician543.
//
// It is drawn inside each screen's drawers window (modules/drawers/ContentWindow.qml), over
// everything else in it, so the power button can turn into the dial's badge where it stands.
//
// NOTE(fork): what is on the dial is Config.session.entries, in that order and evenly spaced, with the
// user's own icons and commands. The corner follows the power button, so the bar can be on any edge;
// with no button to go by it takes the bar's end of the screen. CAELESTIA_POWER_DRY_RUN=1 in the
// shell's environment logs the action that would have run instead of running it
Item {
    id: root

    required property ScreenState screenState
    required property ShellScreen screen
    // The screen's BarWrapper
    required property var bar
    // The frame's as it is drawn now, so gone in fullscreen
    required property real borderThickness
    required property real borderRounding

    readonly property bool opened: screenState.session && Config.session.enabled
    readonly property alias popoutPanel: popoutPanel
    readonly property alias reveal: motion.panelReveal
    // NOTE(fork): the desktop shows through, blurred by the compositor (daemons/BlurController.qml).
    // Solid while blur is off, to save power or for game mode, when it would only be hard to read
    readonly property bool translucent: Colours.blurAvailable && Tokens.transparency.blurEnabled
    readonly property bool flipDialX: powerOrigin.x > width / 2
    readonly property bool flipDialY: powerOrigin.y < height / 2
    property matrix4x4 deformMatrix: Qt.matrix4x4(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)

    // Everything an entry id can map to
    readonly property var builtinActions: ({
            lock: {
                icon: "lock",
                title: Tr.tr("Lock"),
                description: Tr.tr("Locks the screen and leaves everything\nrunning behind it.")
            },
            logout: {
                icon: Config.session.icons.logout,
                title: Tr.tr("Log out"),
                description: Tr.tr("Ends your current session and closes all\nopen applications."),
                command: Config.session.commands.logout
            },
            shutdown: {
                icon: Config.session.icons.shutdown,
                title: Tr.tr("Shut down"),
                description: Tr.tr("Closes all open applications and safely\npowers off the machine."),
                command: Config.session.commands.shutdown
            },
            sleep: {
                icon: Config.session.icons.sleep,
                title: Tr.tr("Sleep"),
                description: Tr.tr("Keeps your session in memory and powers down\neverything else until you wake it."),
                command: Config.session.commands.sleep
            },
            hibernate: {
                icon: Config.session.icons.hibernate,
                title: Tr.tr("Hibernate"),
                description: Tr.tr("Snapshots your current memory state to disk\nand powers down to consume zero battery."),
                command: Config.session.commands.hibernate
            },
            reboot: {
                icon: Config.session.icons.reboot,
                title: Tr.tr("Reboot"),
                description: Tr.tr("Terminates all running services and cleanly\nrestarts the system kernel and display manager."),
                command: Config.session.commands.reboot
            }
        })
    readonly property var actions: {
        const ids = Config.session.entries.values.filter(e => e.enabled && root.builtinActions[e.id]).map(e => e.id);
        const angles = Dial.anglesFor(ids.length, root.flipDialY);
        return ids.map((id, i) => Object.assign({
                id: id,
                angle: angles[i]
            }, root.builtinActions[id]));
    }

    // Where the bar has what the menu takes the place of, and stands in for while it is up
    readonly property Item barContent: bar.barContent
    readonly property Item logoSource: barContent ? CUtils.findChild(barContent, "taskbarLogo") : null
    readonly property Item titleSource: barContent ? CUtils.findChild(barContent, "taskbarActiveWindow") : null
    readonly property Item powerSource: barContent ? CUtils.findChild(barContent, "taskbarPowerButton") : null
    readonly property Item powerGlyph: (powerSource as BarComponents.Power)?.glyph ?? null
    readonly property real railWidth: barContent ? bar.contentThickness : Config.border.thickness
    readonly property real unit: Math.min(width / 1920, height / 1200)
    readonly property real edgeInset: Math.max(railWidth / 2, 28 * unit)

    // mapToItem doesn't notify when something above the item moves, so where these are is read again
    // each time this goes up (see refreshGeometry)
    property int geometryRevision: 0
    readonly property rect logoGeometry: geometryOf(logoSource)
    readonly property rect titleGeometry: geometryOf(titleSource)
    readonly property point powerOrigin: {
        const button = root.geometryOf(root.powerSource);
        if (button.width > 0)
            return Qt.point(button.x + button.width / 2, button.y + button.height / 2);
        return Qt.point(root.bar.onRight ? root.width - root.edgeInset : root.edgeInset, root.bar.onTop ? root.edgeInset : root.height - root.edgeInset);
    }

    readonly property var selectedAction: (view.item as PowerView)?.action ?? null
    readonly property string actionTitle: selectedAction?.title ?? Tr.tr("Power menu")
    readonly property string actionIcon: selectedAction?.icon ?? "power_settings_new"
    readonly property color actionColour: (view.item as PowerView)?.accent ?? Colours.palette.primary

    // Opening waits for where the pointer is, so the dial comes up already pointing at it
    property bool prepared: false
    property bool presenting: false
    property bool cursorReady: false
    property point openingPointer
    property int openGeneration: 0
    property int queryGeneration: -1
    property string pendingAction

    function geometryOf(source: Item): rect {
        root.geometryRevision;
        if (!source)
            return Qt.rect(0, 0, 0, 0);
        const position = source.mapToItem(root, 0, 0);
        return Qt.rect(position.x, position.y, source.width, source.height);
    }

    function refreshGeometry(): void {
        geometryRevision++;
        if (opened && cursorReady && !prepared)
            Qt.callLater(preparePointer);
    }

    function requestCursor(): void {
        if (!opened || cursorQuery.running)
            return;
        queryGeneration = openGeneration;
        cursorQuery.running = true;
    }

    function preparePointer(): void {
        if (!opened || prepared || !cursorReady)
            return;
        const content = view.item as PowerView;
        if (!content || content.width <= 0 || content.height <= 0)
            return;
        geometryRevision++;
        content.initializePointer(openingPointer.x, openingPointer.y);
        prepared = true;
        presenting = true;
    }

    function dismiss(): void {
        screenState.session = false;
    }

    function activate(action: string): void {
        if (!opened || !prepared || motion.animating || pendingAction !== "")
            return;
        pendingAction = action;
        dismiss();
    }

    function execute(id: string): void {
        if (Quickshell.env("CAELESTIA_POWER_DRY_RUN") === "1") {
            console.info("Session menu dry run:", id, JSON.stringify(root.builtinActions[id]?.command ?? []));
            return;
        }

        // Locks in-process, like the lock shortcut
        if (id === "lock") {
            ShellState.lockSession();
            return;
        }

        const command = root.builtinActions[id]?.command ?? [];
        if (command.length > 0 && !SessionManager.exec(command))
            Quickshell.execDetached(command);
    }

    Config.screen: screen.name
    Tokens.screen: screen.name

    visible: motion.active

    onWidthChanged: Qt.callLater(refreshGeometry)
    onHeightChanged: Qt.callLater(refreshGeometry)
    onBarContentChanged: Qt.callLater(refreshGeometry)

    onOpenedChanged: {
        openGeneration++;
        prepared = false;
        cursorReady = false;
        if (!opened) {
            presenting = false;
            return;
        }

        Qt.callLater(refreshGeometry);
        screenState.launcher = false;
        screenState.sidebar = false;
        screenState.dashboard = false;
        executeAfterClose.stop();
        pendingAction = "";
        requestCursor();
    }

    // The bar sliding in (it is shown for the menu if it was hidden) takes the button with it
    Connections {
        function onThicknessChanged(): void {
            root.geometryRevision++;
        }

        target: root.bar
        enabled: root.opened || root.visible
    }

    // The menu draws the button's own glyph as it turns into the badge, so the one underneath is
    // hidden until it has turned back
    Binding {
        property: "opacity"

        target: root.powerGlyph
        value: 0
        when: root.visible && root.powerGlyph !== null
        restoreMode: Binding.RestoreBindingOrValue
    }

    Binding {
        target: root.screenState
        property: "sessionBlur"
        value: root.translucent && (root.opened || root.visible)
    }

    MenuMotion {
        id: motion

        opened: root.presenting
        onClosed: {
            if (root.pendingAction !== "")
                executeAfterClose.restart();
        }
    }

    // An answer to an earlier opening is thrown away, and the pointer asked for again
    Process {
        id: cursorQuery

        command: ["hyprctl", "cursorpos", "-j"]
        stdout: StdioCollector {
            id: cursorOutput
        }
        onExited: exitCode => {
            if (!root.opened)
                return;
            if (root.queryGeneration !== root.openGeneration) {
                Qt.callLater(root.requestCursor);
                return;
            }
            try {
                const position = JSON.parse(cursorOutput.text);
                if (exitCode !== 0 || !Number.isFinite(position.x) || !Number.isFinite(position.y))
                    throw new Error("Invalid cursor position");
                root.openingPointer = Qt.point(position.x - root.screen.x, position.y - root.screen.y);
            } catch (e) {
                root.openingPointer = root.powerOrigin;
                console.warn("Session menu: couldn't read the pointer's position");
            }
            root.cursorReady = true;
            root.preparePointer();
        }
    }

    // The corner's shape among the drawers' blobs, for the way it stretches as it opens
    Item {
        id: popoutPanel

        readonly property real radius: 450 * root.unit
        readonly property real railX: root.bar.vertical ? root.railWidth : 0
        readonly property real railY: root.bar.vertical ? 0 : root.railWidth
        readonly property real cornerX: root.flipDialX ? root.width - root.powerOrigin.x : root.powerOrigin.x
        readonly property real cornerY: root.flipDialY ? root.powerOrigin.y : root.height - root.powerOrigin.y

        x: root.flipDialX ? root.width - railX - width : railX
        y: root.flipDialY ? railY : root.height - railY - height
        width: Math.max(0, cornerX + radius - railX) * motion.expansion
        height: Math.max(0, cornerY + radius - railY) * motion.expansion
        visible: root.visible && width > 0
    }

    Loader {
        id: view

        anchors.fill: parent
        // Built ahead of time and kept, so opening doesn't wait for the font and shapes. Nothing in it
        // runs while it is hidden
        active: Config.session.enabled
        asynchronous: true
        onLoaded: Qt.callLater(root.preparePointer)

        sourceComponent: PowerView {
            actions: root.actions
            colours: Colours.palette
            baseColour: Colours.palette.surfaceContainerLowest
            panelColour: Colours.palette.surface
            panelEdgeColour: Colours.palette.surfaceContainerHigh
            panelOpacity: !root.translucent ? 1 : Colours.mode === Colours.Light ? 0.72 : 0.6
            optionColour: Colours.palette.surfaceContainerHigh
            twelveHour: Units.twelveHourClock
            vimKeybinds: Config.session.vimKeybinds
            mascot: Config.paths.sessionGif.trim() === "" ? "" : Paths.absolutePath(Config.paths.sessionGif)
            mascotSpeed: Config.general.sessionGifSpeed
            railWidth: root.railWidth
            borderThickness: root.borderThickness
            borderRounding: root.borderRounding
            horizontalBar: !root.bar.vertical
            flipDialX: root.flipDialX
            flipDialY: root.flipDialY
            dialOrigin: root.powerOrigin
            dialExpansion: motion.expansion
            dialDeformMatrix: root.deformMatrix
            handleMorph: motion.expansion
            normalPowerFont: (root.powerGlyph as MaterialIcon)?.font ?? Tokens.font.icon.small
            normalPowerColour: Colours.palette.error
            reveal: motion.panelReveal
            contentReveal: motion.contentReveal
            dialReveal: motion.dialReveal
            cornerReveal: motion.cornerReveal
            acceptingInput: root.opened && root.prepared && motion.expansion === 1 && !motion.animating
            trackingPointer: root.opened
            onDismissed: root.dismiss()
            onActionRequested: action => root.activate(action)
        }
    }

    // The bar's logo again, over the panel where the bar's own is under it
    BarComponents.OsIcon {
        enabled: false
        visible: root.logoSource !== null
        opacity: motion.panelReveal
        x: root.logoGeometry.x
        y: root.logoGeometry.y
        width: root.logoGeometry.width
        height: root.logoGeometry.height
    }

    // And its window title, saying what is selected instead
    Loader {
        id: title

        // Where there is no title showing on an empty desktop, the middle of the bar
        readonly property bool shown: root.titleSource?.visible ?? false
        // Room for the title, for the components' own sums (they leave the bar's other items space)
        readonly property var room: ({
                children: [],
                width: root.width / 3,
                height: root.height / 3,
                spacing: 0,
                vPadding: 0,
                hPadding: 0
            })

        active: root.titleSource !== null
        enabled: false
        opacity: motion.panelReveal
        x: (shown || root.bar.vertical ? root.titleGeometry.x + root.titleGeometry.width / 2 : root.width / 2) - width / 2
        y: (shown || !root.bar.vertical ? root.titleGeometry.y + root.titleGeometry.height / 2 : root.height / 2) - height / 2
        sourceComponent: root.bar.vertical ? verticalTitle : horizontalTitle
    }

    Component {
        id: verticalTitle

        BarComponents.ActiveWindow {
            bar: title.room
            monitor: Brightness.getMonitorForScreen(root.screen)
            titleOverride: root.actionTitle
            iconOverride: root.actionIcon
            colour: root.actionColour
        }
    }

    Component {
        id: horizontalTitle

        BarComponents.HActiveWindow {
            bar: title.room
            monitor: Brightness.getMonitorForScreen(root.screen)
            titleOverride: root.actionTitle
            iconOverride: root.actionIcon
            colour: root.actionColour
        }
    }

    // A frame after the menu has gone, so it isn't still on screen behind the lock or in a snapshot
    Timer {
        id: executeAfterClose

        interval: 16
        onTriggered: {
            const action = root.pendingAction;
            root.pendingAction = "";
            root.execute(action);
        }
    }
}
