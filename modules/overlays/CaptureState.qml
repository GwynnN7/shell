import QtQuick
import Caelestia.Scheme

QtObject {
    id: root

    property bool annotate
    property bool open
    property bool annotating
    // NOTE(fork): whether a window picked by a click is captured with its border and rounded
    // corners; off for the region tools (OCR and the like), which only want what is inside it
    property bool windowFrame: true
    // NOTE(fork): icon shown in RegionToolbar; region tools override the default screenshot icon
    property string icon: "screenshot_region"

    property color customColour: Colours.palette.outline
    property color customBackgroundColour: Colours.palette.outlineVariant

    readonly property alias region: selection.rect
    readonly property RegionState selection: RegionState {
        id: selection

        onCancelled: root.cancelled()
    }

    signal cancelled
}
