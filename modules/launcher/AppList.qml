pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.items
import qs.modules.launcher.services

StyledListView {
    id: root

    required property SearchBar search
    required property ScreenState screenState

    property string displayText
    // Latch clip mode while closing so the list does not flip back to apps mid-animation
    property bool closingClip
    property int savedClipIndex: 0

    readonly property int maxVisibleRows: Config.launcher.maxShown
    readonly property string requestedState: stateForText(search.text)
    readonly property string displayState: stateForText(displayText)

    // The plugin whose command is in the list now, which may draw its results itself
    readonly property var shownPlugin: pluginFor(displayText)

    function delegateForState(st: string): Component {
        switch (st) {
        case "actions":
            return actionItem;
        case "calc":
            return calcItem;
        case "plugin":
            return root.shownPlugin?.item ?? actionItem;
        case "ssh":
            return sshItem;
        case "clip":
            return clipItem;
        case "browser":
            return browserItem;
        case "reopen":
            return closedWindowItem;
        default:
            return appItem;
        }
    }

    function applyMode(nextText: string): void {
        const nextState = stateForText(nextText);
        const nextModel = nextState === "clip" ? Clipboard.model : scriptModel;
        // Clear delegate before changing model so ListView never instantiates ClipItem against ScriptModel
        root.delegate = null;
        root.displayText = nextText;
        root.closingClip = false;
        root.model = nextModel;
        root.delegate = nextState === "plugin" ? Qt.binding(() => root.shownPlugin?.item ?? actionItem) : delegateForState(nextState);
        // currentIndex is already 0 by the time there are items to select, so on its own it never creates currentItem
        if (root.count > 0 && !root.currentItem) {
            root.currentIndex = -1;
            root.currentIndex = 0;
        }
    }

    function syncDisplayText(): void {
        if (screenState.launcher && requestedState === displayState)
            displayText = search.text;
    }

    function isClipPrefixText(text: string): bool {
        if (!GlobalConfig.launcher.enableClipboard)
            return false;

        const prefix = `${GlobalConfig.launcher.actionPrefix}clip`;
        return text === prefix || text.startsWith(`${prefix} `);
    }

    function pluginFor(text: string): var {
        const prefix = GlobalConfig.launcher.actionPrefix;
        return text.startsWith(prefix) ? Plugins.launcherFor(text.slice(prefix.length).split(" ")[0]) : null;
    }

    function stateForText(text: string): string {
        if (screenState.launcherClipboardMode || root.closingClip || isClipPrefixText(text))
            return "clip";

        const prefix = GlobalConfig.launcher.actionPrefix;
        if (text.startsWith(prefix)) {
            if (text.startsWith(`${prefix}calc `))
                return "calc";

            // NOTE(fork): a command a plugin adds, which stays an ordinary search without the plugin
            if (pluginFor(text))
                return "plugin";

            if (text === `${prefix}ssh` || text.startsWith(`${prefix}ssh `))
                return "ssh";

            if (text === `${prefix}b` || text.startsWith(`${prefix}b `))
                return "browser";

            if (text === `${prefix}reopen` || text.startsWith(`${prefix}reopen `))
                return "reopen";

            return "actions";
        }

        return "apps";
    }

    function resultsForText(text: string): var {
        switch (stateForText(text)) {
        case "actions":
            return Actions.query(text);
        case "calc":
            return [0];
        case "plugin":
            return pluginFor(text)?.results(text.slice(text.indexOf(" ") + 1 || text.length)) ?? [];
        case "ssh":
            return SSH.search(text);
        case "browser":
            return [0];
        case "reopen":
            return ClosedWindows.search(text.slice(`${GlobalConfig.launcher.actionPrefix}reopen`.length));
        case "clip": {
            if (screenState.launcherClipboardMode) {
                Clipboard.search = text;
            } else {
                const prefix = `${GlobalConfig.launcher.actionPrefix}clip`;
                Clipboard.search = text.startsWith(`${prefix} `) ? text.slice(prefix.length + 1) : "";
            }
            return [];
        }
        default:
            return Apps.search(text);
        }
    }

    model: null
    delegate: null

    spacing: Tokens.spacing.small
    orientation: Qt.Vertical
    implicitHeight: state === "plugin" && shownPlugin?.item ? contentHeight : state === "clip" ? Math.min(contentHeight, (Tokens.sizes.launcher.itemHeight + spacing) * maxVisibleRows - spacing) : (Tokens.sizes.launcher.itemHeight + spacing) * Math.min(maxVisibleRows, count) - spacing

    preferredHighlightBegin: 0
    preferredHighlightEnd: height
    highlightRangeMode: ListView.ApplyRange

    highlightFollowsCurrentItem: false
    highlight: StyledRect {
        radius: Tokens.rounding.large
        color: Colours.palette.onSurface
        opacity: 0.08

        y: root.currentItem?.y ?? 0
        implicitWidth: root.width
        implicitHeight: root.currentItem?.implicitHeight ?? 0

        Behavior on y {
            Anim {}
        }
    }

    state: screenState.launcher ? requestedState : displayState

    onStateChanged: {
        if (state === "plugin")
            pluginFor(search.text)?.opened?.();
        else if (state === "ssh")
            SSH.reload();
        else if (state === "clip")
            root.currentIndex = 0;
    }

    Component.onCompleted: applyMode(search.text)

    states: [
        State {
            name: "apps"
        },
        State {
            name: "actions"
        },
        State {
            name: "calc"
        },
        State {
            name: "plugin"
        },
        State {
            name: "ssh"
        },
        State {
            name: "clip"
        },
        State {
            name: "browser"
        },
        State {
            name: "reopen"
        }
    ]

    transitions: Transition {
        SequentialAnimation {
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 1
                    to: 0
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 1
                    to: 0.9
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
            }
            ScriptAction {
                script: root.applyMode(root.search.text)
            }
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 0.9
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
            }
            PropertyAction {
                targets: [root.add, root.remove]
                property: "enabled"
                value: true
            }
        }
    }

    StyledScrollBar.vertical: StyledScrollBar {
        flickable: root
    }

    add: Transition {
        enabled: !root.state

        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            from: 0
            to: 1
        }
    }

    remove: Transition {
        enabled: !root.state

        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            from: 1
            to: 0
        }
    }

    move: Transition {
        Anim {
            property: "y"
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    addDisplaced: Transition {
        Anim {
            property: "y"
            type: Anim.StandardSmall
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    displaced: Transition {
        Anim {
            property: "y"
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    ScriptModel {
        id: scriptModel

        values: {
            SSH.hostRevision;
            return root.resultsForText(root.displayText);
        }
        onValuesChanged: root.currentIndex = 0
    }

    Component {
        id: appItem

        AppItem {
            screenState: root.screenState
        }
    }

    Component {
        id: actionItem

        ActionItem {
            list: root
        }
    }

    Component {
        id: calcItem

        CalcItem {
            list: root
        }
    }

    Component {
        id: sshItem

        ActionItem {
            list: root
        }
    }

    Component {
        id: clipItem

        ClipItem {
            list: root
        }
    }

    Component {
        id: browserItem

        BrowserItem {
            list: root
        }
    }

    Component {
        id: closedWindowItem

        ClosedWindowItem {
            list: root
        }
    }

    Connections {
        function onModelAboutToBeReset() {
            root.savedClipIndex = Math.max(0, root.currentIndex);
        }

        function onModelReset() {
            if (root.count > 0)
                root.currentIndex = Math.min(root.savedClipIndex, root.count - 1);
        }

        enabled: root.state === "clip"
        target: Clipboard.model
    }

    Connections {
        function onTextChanged() {
            root.syncDisplayText();
        }

        target: root.search
    }

    Connections {
        function onLauncherChanged() {
            if (!root.screenState.launcher && root.state === "clip")
                root.closingClip = true;
            root.syncDisplayText();
        }

        target: root.screenState
    }
}
