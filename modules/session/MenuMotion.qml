import QtQuick
import qs.components as Components

// How far open the session menu is. From caelestia-powermenu by DevMagician543.
Item {
    id: root

    property bool opened: false
    property real panelReveal: 0
    property real contentReveal: 0
    property real dialReveal: 0
    property real spatialReveal: 0
    readonly property real expansion: Math.max(0, Math.min(1, spatialReveal))
    readonly property real cornerReveal: Math.max(0, spatialReveal)
    property bool initialized: false
    readonly property bool animating: enter.running || leave.running
    readonly property bool active: opened || animating || panelReveal > 0 || cornerReveal > 0 || dialReveal > 0

    signal closed

    // Use the same Anim defaults as bar/popouts/ClipWrapper.qml and the same
    // effects animation as bar/popouts/Wrapper.qml. No private timing curve.
    function transition(): void {
        if (opened) {
            leave.stop();
            enter.restart();
        } else {
            enter.stop();
            leave.restart();
        }
    }

    visible: false
    onOpenedChanged: if (initialized)
        transition()
    Component.onCompleted: {
        initialized = true;
        if (opened)
            transition();
    }

    ParallelAnimation {
        id: enter

        Components.Anim {
            property: "panelReveal"

            target: root
            to: 1
            type: Components.Anim.DefaultEffects
        }

        Components.Anim {
            property: "contentReveal"

            target: root
            to: 1
            type: Components.Anim.DefaultEffects
        }

        Components.Anim {
            property: "dialReveal"

            target: root
            to: 1
            type: Components.Anim.DefaultEffects
        }

        Components.Anim {
            property: "spatialReveal"

            target: root
            to: 1
        }
    }

    ParallelAnimation {
        id: leave

        // Like the tray popout's surface, the corner must remain visible while
        // its spatial viewport retracts. Only unload it once that is finished.
        onFinished: {
            if (!root.opened) {
                root.dialReveal = 0;
                root.closed();
            }
        }

        Components.Anim {
            property: "panelReveal"

            target: root
            to: 0
            type: Components.Anim.DefaultEffects
        }

        Components.Anim {
            property: "contentReveal"

            target: root
            to: 0
            type: Components.Anim.DefaultEffects
        }

        Components.Anim {
            property: "spatialReveal"

            target: root
            to: 0
        }
    }
}
