import QtQuick
import qs.components

// NOTE(fork): the session menu covers the whole screen and is drawn over the drawers (Menu.qml), so
// all that is left in the panels is this: no width, and the height of the stretch of the screen's
// edge that it can be dragged open from
Item {
    required property ScreenState screenState
    required property bool sidebarVisible
    readonly property real nonAnimWidth: 0
    readonly property real offsetScale: 1

    visible: false
    implicitWidth: 0
    implicitHeight: 510
}
