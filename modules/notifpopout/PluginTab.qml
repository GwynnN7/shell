import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

// NOTE(fork): a tab a plugin adds to the sidebar. The file it names is told whether its tab is the
// one on show
StyledRect {
    id: root

    required property string pluginId
    required property ScreenState screenState

    readonly property bool open: screenState.notifPopoutTabKey === pluginId
    readonly property string url: Plugins.sidebars[pluginId]?.source ?? ""

    // Only built the first time its tab is opened, and kept afterwards: a music library walks a whole
    // folder, which nobody who never looks at it should pay for
    property bool wanted: open

    function load(): void {
        if (url && wanted)
            loader.setSource(url, {
                open: open,
                screenState: screenState
            });
    }

    radius: Tokens.rounding.large
    color: Colours.tPalette.surfaceContainerLow

    onOpenChanged: if (open)
        wanted = true
    onWantedChanged: load()
    onUrlChanged: load()
    Component.onCompleted: load()

    Loader {
        id: loader

        // Whatever the plugin made it from, it has the properties the guide asks for
        readonly property var tab: item

        anchors.fill: parent
        onLoaded: tab.open = Qt.binding(() => root.open)
        onStatusChanged: if (status === Loader.Error)
            Plugins.fail(root.pluginId, Qt.createComponent(root.url).errorString())
    }
}
