import QtQuick
import Quickshell

// NOTE(fork): what the desktop's plugin slots are handed (see modules/background/Background.qml).
// Described in novae-dots/plugins' CONTRIBUTING.md
QtObject {
    required property ShellScreen screen
    // Nobody sees the desktop under tiled windows, or under floating ones that fill the screen
    required property bool covered
    required property Item aboveWidgets
    // The top edges of the widget cards, [{ key, x, y, w }], or null while they are unloaded
    required property var widgetEdges
    required property bool widgetsHidden
    required property real widgetsOpacity
    required property real floorInset
    required property bool pointerActive
    required property point pointer
    // A left drag across the bare wallpaper
    property bool dragging

    signal dragStarted(x: real, y: real)
    signal dragMoved(x: real, y: real)
    signal dragEnded
}
