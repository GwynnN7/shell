pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.I18n

// What the selected action is and does, in the middle of the session menu.
// From caelestia-powermenu by DevMagician543.
Item {
    id: root

    required property var actions
    required property var colours
    required property string fontFamily
    property int selected: -1
    property bool immediate: false
    property bool dragging: false
    property bool ready: false
    property int cardsRevision: 0
    property int displayedSelection: -1
    readonly property bool transitioning: {
        const revision = cardsRevision;
        for (let i = 0; i < cards.count; ++i)
            if ((cards.itemAt(i) as Card)?.moving)
                return true;
        return false;
    }

    function show(index: int, animate: bool): void {
        if (!ready)
            return;
        const direction = index < displayedSelection ? -1 : 1;
        if (animate && index === displayedSelection)
            return;
        displayedSelection = index;
        for (let i = 0; i < cards.count; ++i) {
            const card = cards.itemAt(i) as Card;
            if (!card)
                continue;
            if (!animate)
                card.settle(card.actionIndex === index ? 1 : 0);
            else if (card.actionIndex === index)
                card.enter(direction);
            else if (card.alpha > 0 || card.moving)
                card.leave(direction);
        }
    }

    implicitWidth: 620
    implicitHeight: 252

    onSelectedChanged: show(selected, !immediate && visible)
    Component.onCompleted: {
        ready = true;
        show(selected, false);
    }

    Repeater {
        id: cards

        model: root.actions.length + 1
        onItemAdded: (index, item) => {
            root.cardsRevision++;
            if (root.ready) {
                const card = item as Card;
                card.settle(card.actionIndex === root.displayedSelection ? 1 : 0);
            }
        }
        delegate: Card {
            required property int index

            actionIndex: index - 1
            objectName: "powerMenuActionCard" + actionIndex
        }
    }

    component Card: Column {
        id: card

        required property int actionIndex
        readonly property var action: actionIndex >= 0 ? root.actions[actionIndex] ?? null : null
        readonly property bool danger: action?.id === "shutdown"
        readonly property color accent: danger ? root.colours.error : root.colours.primary
        readonly property bool moving: motion.running
        property real alpha: 0
        property real offset: 0
        property real targetOffset: 0
        property real targetAlpha: 1
        property int duration: 260
        property int delay: 0

        // Each action owns stable text and glyphs. Switching actions changes
        // only opacity and position, and reversals retain the current values.
        function settle(value: real): void {
            motion.stop();
            alpha = value;
            offset = 0;
        }

        function enter(direction: int): void {
            motion.stop();
            const fresh = alpha <= 0;
            if (fresh)
                offset = 10 * direction;
            targetOffset = 0;
            targetAlpha = 1;
            delay = fresh ? 24 : 0;
            duration = 260;
            motion.start();
        }

        function leave(direction: int): void {
            motion.stop();
            if (alpha <= 0) {
                settle(0);
                return;
            }
            targetOffset = -6 * direction;
            targetAlpha = 0;
            delay = 0;
            duration = 170;
            motion.start();
        }

        width: root.width
        spacing: 12
        y: offset
        opacity: alpha
        visible: alpha > 0 || moving

        SequentialAnimation {
            id: motion

            PauseAnimation {
                duration: card.delay
            }

            ParallelAnimation {
                NumberAnimation {
                    property: "alpha"

                    target: card
                    to: card.targetAlpha
                    duration: card.duration
                    easing.type: Easing.OutCubic
                }

                NumberAnimation {
                    property: "offset"

                    target: card
                    to: card.targetOffset
                    duration: card.duration
                    easing.type: Easing.OutCubic
                }
            }
        }

        Text {
            renderType: Text.CurveRendering
            width: parent.width
            height: 48
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: card.action ? card.action.icon : "power_settings_new"
            color: card.accent
            font.family: "Material Symbols Rounded"
            font.pixelSize: 40
        }

        Text {
            objectName: "powerMenuActionTitle"
            renderType: Text.CurveRendering
            width: parent.width
            height: 58
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: card.action ? card.action.title : Tr.tr("System Power Hub")
            color: card.danger ? card.accent : root.colours.onSurface
            font.family: root.fontFamily
            font.pixelSize: 44
            font.variableAxes: ({
                    "wght": 850,
                    "ROND": 50
                })
        }

        Text {
            renderType: Text.CurveRendering
            width: parent.width
            height: 86
            horizontalAlignment: Text.AlignHCenter
            text: card.action ? card.action.description : Tr.tr("Move your mouse to preview system actions,\nthen click to execute.")
            color: root.colours.onSurfaceVariant
            font.family: root.fontFamily
            font.pixelSize: 20
            lineHeight: 1.35
        }

        Text {
            renderType: Text.CurveRendering
            width: parent.width
            height: 24
            horizontalAlignment: Text.AlignHCenter
            text: card.action ? (root.dragging ? Tr.tr("RELEASE TO %1") : Tr.tr("CLICK TO %1")).arg(card.action.title.toUpperCase()) : Tr.tr("MOVE TO AN OPTION · CLICK TO EXECUTE")
            color: card.accent
            font.family: root.fontFamily
            font.pixelSize: 16
            font.variableAxes: ({
                    "wght": 800
                })
        }
    }
}
