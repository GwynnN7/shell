import QtQuick
import qs.components
import qs.services

// NOTE(fork): a card a plugin adds to the utilities panel
Loader {
    id: root

    required property ScreenState screenState
    property string pluginId

    readonly property string url: Plugins.cards[pluginId]?.source ?? ""
    // Whatever the plugin made it from: how tall it will end up, where it says so
    readonly property var card: item
    readonly property real nonAnimHeight: card?.nonAnimHeight ?? implicitHeight

    function load(): void {
        if (url)
            setSource(url, {
                screenState: screenState
            });
    }

    onUrlChanged: load()
    onStatusChanged: if (status === Loader.Error)
        Plugins.fail(pluginId, Qt.createComponent(url).errorString())
}
