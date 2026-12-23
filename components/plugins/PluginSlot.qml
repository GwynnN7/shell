pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services

// NOTE(fork): a place plugins can draw in. Everything the installed plugins list under this slot's
// name in their plugin.json is loaded here, filling it, and handed `host`: what the place knows that
// a plugin might need. CONTRIBUTING.md in novae-dots/plugins lists the slots and what each host has.
Item {
    id: root

    required property string slot
    property QtObject host: null
    // The loaded items, for a place that has to look at them
    readonly property list<Item> items: {
        const found = [];
        for (let i = 0; i < loaders.count; i++) {
            const item = (loaders.itemAt(i) as Loader)?.item as Item;
            if (item)
                found.push(item);
        }
        // Counted so that this is worked out again whenever one loads
        return loadedCount >= 0 ? found : [];
    }
    property int loadedCount

    Repeater {
        id: loaders

        model: ScriptModel {
            values: [...Plugins.inSlot(root.slot)]
        }

        Loader {
            id: loader

            required property string modelData
            readonly property string url: Plugins.slotUrl(modelData, root.slot)

            function load(): void {
                if (url)
                    setSource(url, {
                        host: root.host
                    });
            }

            anchors.fill: parent
            asynchronous: true

            Component.onCompleted: load()
            onUrlChanged: load()
            onStatusChanged: if (status === Loader.Error)
                Plugins.fail(modelData, Qt.createComponent(url).errorString())
            onItemChanged: root.loadedCount++
        }
    }
}
