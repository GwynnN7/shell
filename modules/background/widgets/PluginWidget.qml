import QtQuick
import Caelestia.I18n
import qs.services

// NOTE(fork): a plugin's desktop widget, on the desktop or as a preview. The card itself is the
// plugin's file, a WidgetCard like the ones here. A widget whose plugin has been removed keeps its
// place with a card saying so, rather than leaving a hole nobody can explain
Item {
    id: root

    required property string widgetId
    required property int entryIndex
    property var gridHost: null
    property string variant

    readonly property string source: Plugins.widgets[widgetId]?.source ?? ""

    function load(): void {
        const props = {
            widgetId: root.widgetId,
            entryIndex: root.entryIndex
        };
        // The desktop's cards read their style off the grid, so only a preview is told its own
        if (root.gridHost)
            props.gridHost = root.gridHost;
        else
            props.variant = root.variant;
        if (root.source)
            loader.setSource(root.source, props);
        else
            loader.setSource("MissingCard.qml", props);
    }

    implicitWidth: (loader.item as Item)?.implicitWidth ?? 0
    implicitHeight: (loader.item as Item)?.implicitHeight ?? 0
    // A card picked up goes over the others, which are its neighbours' siblings and not its own
    z: (loader.item as Item)?.z ?? 0

    onSourceChanged: load()
    onVariantChanged: load()
    Component.onCompleted: load()

    Loader {
        id: loader

        // On the desktop the card places itself; in a preview it fills what it is given
        anchors.fill: root.gridHost ? undefined : parent
        onStatusChanged: if (status === Loader.Error && root.source)
            Plugins.fail(root.widgetId, Tr.tr("Its desktop widget could not be loaded"))
    }
}
