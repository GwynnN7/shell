pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.modules.nexus.common

// A miniature screen showing where every part of the shell sits. Drag a tile to move it: it snaps to the
// places that element supports and writes the matching options (LayoutSlots.qml). Only the tiles are drawn
// here; what is behind them is up to whoever shows it
Item {
    id: root

    required property LayoutSlots slots

    // Where the dragged tile's centre is
    property point dragCentre

    readonly property string barSlot: root.slots.currentSlot("bar")

    readonly property real barThickness: root.height * 0.075
    // The part of the screen the bar doesn't cover
    readonly property var inner: {
        const t = barThickness;
        const w = root.width;
        const h = root.height;
        const left = barSlot === "left" ? t : 0;
        const top = barSlot === "top" ? t : 0;
        return {
            x: left,
            y: top,
            w: w - left - (barSlot === "right" ? t : 0),
            h: h - top - (barSlot === "bottom" ? t : 0)
        };
    }

    // Tile size in the preview
    function sizeOf(id: string): size {
        const w = root.width;
        const h = root.height;
        const r = inner;
        switch (id) {
        case "launcher":
            return Qt.size(w * 0.30, h * 0.20);
        case "dashboard":
            return Qt.size(w * 0.36, h * 0.26);
        case "notch":
            return Qt.size(w * 0.14, h * 0.07);
        case "osd":
            return Qt.size(w * 0.045, h * 0.26);
        case "sidebar":
            return Qt.size(w * 0.15, r.h - 12);
        case "notifs":
            return Qt.size(w * 0.13, h * 0.26);
        case "toasts":
            return Qt.size(w * 0.13, h * 0.12);
        case "widgets":
            return Qt.size(w * 0.26, h * 0.42);
        case "icons":
            return Qt.size(w * 0.07, h * 0.30);
        }
        return Qt.size(0, 0);
    }

    // Where a tile sits for a given slot, in preview coordinates
    function slotRect(id: string, slot: string): rect {
        const w = root.width;
        const h = root.height;
        const t = barThickness;

        if (id === "bar") {
            switch (slot) {
            case "right":
                return Qt.rect(w - t, 0, t, h);
            case "top":
                return Qt.rect(0, 0, w, t);
            case "bottom":
                return Qt.rect(0, h - t, w, t);
            }
            return Qt.rect(0, 0, t, h);
        }

        const m = 6;
        const r = inner;
        const sz = sizeOf(id);
        const parts = slot.split("-");
        let x = r.x + m;
        let y = r.y + (r.h - sz.height) / 2;

        if (parts.length === 1) {
            // Side panels: left or right, centred vertically (the tall ones fill the height). Ones sharing an
            // edge sit in columns, nearest the edge first, so none hides another.
            const order = ["sidebar", "osd"];
            let inset = m;
            for (const other of order) {
                if (other === id)
                    break;
                if (root.slots.currentSlot(other) === slot && !(other === root.slots.dragId))
                    inset += sizeOf(other).width + 4;
            }
            x = parts[0] === "left" ? r.x + inset : r.x + r.w - sz.width - inset;
            if (id === "sidebar" || id === "notifs")
                y = r.y + m;
        } else {
            const horizontal = parts[1];
            x = (horizontal === "start" || horizontal === "left") ? r.x + m : horizontal === "center" ? r.x + (r.w - sz.width) / 2 : r.x + r.w - sz.width - m;
            y = parts[0] === "top" ? r.y + (id === "notch" ? 0 : m) : r.y + r.h - sz.height - m;

            // Popups and toasts in the same corner are one column: at the top the popups come first, at the bottom
            // the toasts sit in the corner and the popups above them
            if (id === "toasts" && root.slots.currentSlot("notifs") === slot && parts[0] === "top")
                y += sizeOf("notifs").height + 4;
            else if (id === "notifs" && root.slots.currentSlot("toasts") === slot && parts[0] === "bottom")
                y -= sizeOf("toasts").height + 4;
        }
        return Qt.rect(x, y, sz.width, sz.height);
    }

    function nearestSlot(id: string, centre: point): string {
        let best = "";
        let bestDist = Infinity;
        for (const slot of root.slots.slotsFor(id)) {
            const r = slotRect(id, slot);
            const dx = centre.x - (r.x + r.width / 2);
            const dy = centre.y - (r.y + r.height / 2);
            const d = dx * dx + dy * dy;
            if (d < bestDist) {
                bestDist = d;
                best = slot;
            }
        }
        return best;
    }

    // Slots the dragged tile can land on
    Repeater {
        model: root.slots.dragId ? root.slots.slotsFor(root.slots.dragId) : []

        Rectangle {
            id: ghost

            required property string modelData

            readonly property rect r: root.slotRect(root.slots.dragId, modelData)
            readonly property bool hot: root.nearestSlot(root.slots.dragId, root.dragCentre) === modelData

            x: r.x
            y: r.y
            width: r.width
            height: r.height
            radius: Tokens.rounding.small
            color: ghost.hot ? Qt.alpha(Colours.palette.primary, 0.25) : "transparent"
            border.color: ghost.hot ? Colours.palette.primary : Colours.palette.outline
            border.width: ghost.hot ? 2 : 1
            opacity: ghost.hot ? 1 : 0.5
            z: 50
        }
    }

    Repeater {
        model: root.slots.elements

        Item {
            id: tile

            required property var modelData
            required property int index

            readonly property string elementId: modelData.id
            readonly property string slot: root.slots.currentSlot(elementId)
            readonly property rect rest: root.slotRect(elementId, slot)
            property bool dragging
            property real dragDX
            property real dragDY

            readonly property color fill: modelData.kind === "bar" ? Colours.palette.primary : modelData.kind === "panel" ? Colours.palette.secondaryContainer : modelData.kind === "side" ? Colours.palette.tertiaryContainer : Colours.palette.surfaceContainerHighest
            readonly property color ink: modelData.kind === "bar" ? Colours.palette.onPrimary : modelData.kind === "panel" ? Colours.palette.onSecondaryContainer : modelData.kind === "side" ? Colours.palette.onTertiaryContainer : Colours.palette.onSurface

            readonly property bool active: root.slots.inActiveLayer(modelData.kind)

            opacity: active ? 1 : 0.18
            enabled: modelData.kind === "bar" ? root.slots.editLayer === "shell" : active

            x: rest.x + (dragging ? dragDX : 0)

            y: rest.y + (dragging ? dragDY : 0)

            width: rest.width

            height: rest.height

            z: dragging ? 100 : (active ? 20 + index + (elementId === "notch" ? 40 : elementId === "notifs" || elementId === "toasts" ? 15 : 0) : modelData.kind === "desktop" ? 2 : 5 + index + (elementId === "notch" ? 40 : 0))

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            Behavior on x {
                enabled: !tile.dragging

                Anim {}
            }

            Behavior on y {
                enabled: !tile.dragging

                Anim {}
            }

            Behavior on width {
                enabled: !tile.dragging

                Anim {}
            }

            Behavior on height {
                enabled: !tile.dragging

                Anim {}
            }

            StyledRect {
                anchors.fill: parent
                radius: tile.modelData.kind === "bar" ? Tokens.rounding.small : Tokens.rounding.medium
                color: Qt.alpha(tile.fill, tile.dragging ? 1 : 0.85)
                border.width: tile.dragging ? 2 : 1
                border.color: tile.dragging ? Colours.palette.primary : Qt.alpha(tile.ink, 0.3)
            }

            RowLayout {
                anchors.centerIn: parent
                spacing: Tokens.spacing.extraSmall
                // Vertical strips only have room for the icon
                visible: tile.width > 18 && tile.height > 18

                MaterialIcon {
                    text: tile.modelData.icon
                    color: tile.ink
                    fontStyle: Tokens.font.icon.small
                }

                StyledText {
                    visible: tile.width > 110 && tile.height > 30
                    Layout.maximumWidth: tile.width - 40
                    text: tile.modelData.label
                    color: tile.ink
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }

            MouseArea {
                id: mouse

                property point start

                anchors.fill: parent
                // Without this the page's scroll area takes over as soon as the pointer moves
                preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                onPressed: event => {
                    start = mapToItem(root, event.x, event.y);
                    tile.dragDX = 0;
                    tile.dragDY = 0;
                    tile.dragging = true;
                    root.slots.dragId = tile.elementId;
                    root.dragCentre = Qt.point(tile.rest.x + tile.rest.width / 2, tile.rest.y + tile.rest.height / 2);
                }

                onPositionChanged: event => {
                    if (!pressed)
                        return;
                    const p = mapToItem(root, event.x, event.y);
                    tile.dragDX = p.x - start.x;
                    tile.dragDY = p.y - start.y;
                    root.dragCentre = Qt.point(tile.rest.x + tile.rest.width / 2 + tile.dragDX, tile.rest.y + tile.rest.height / 2 + tile.dragDY);
                }

                onReleased: {
                    const target = root.nearestSlot(tile.elementId, root.dragCentre);
                    tile.dragging = false;
                    tile.dragDX = 0;
                    tile.dragDY = 0;
                    root.slots.dragId = "";
                    if (target && target !== tile.slot)
                        root.slots.applySlot(tile.elementId, target);
                }

                onCanceled: {
                    tile.dragging = false;
                    root.slots.dragId = "";
                }
            }
        }
    }
}
