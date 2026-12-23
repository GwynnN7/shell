pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.services

// NOTE(fork): the bubbles plugins put beside the notch, furthest out on the right: one for each
// activity (services/Plugins.qml) that is going on. The notch asks this what it asks its own
// bubbles: how wide it is, whether one is open, and whether one is calling the notch down
Row {
    id: root

    // Whether the notch is out with room beside it, and whether the workspace under it is empty
    required property bool ready
    required property bool emptyWorkspace
    required property real size

    // One that is calling brings the notch down wherever it is, held open
    readonly property bool called: Object.values(Plugins.activities).some(a => a.shown && a.urgent)
    readonly property bool wanted: called || (emptyWorkspace && Object.values(Plugins.activities).some(a => a.shown))
    readonly property list<Bubble> bubbles: {
        const found = [];
        for (let i = 0; i < repeater.count; i++) {
            const bubble = repeater.itemAt(i) as Bubble;
            if (bubble)
                found.push(bubble);
        }
        return found;
    }
    readonly property real prog: Math.max(0, ...bubbles.map(b => b.prog))
    readonly property bool expanded: bubbles.some(b => b.expanded)
    // How far they reach once they are in
    readonly property real extent: bubbles.reduce((sum, b) => sum + (b.shown ? b.width + b.gap : 0), 0)

    // Whether the notch is the one to show this plugin's activity
    function shows(id: string): bool {
        const activity = Plugins.activities[id];
        return !!activity?.shown && (emptyWorkspace || !!activity.urgent);
    }

    spacing: Tokens.spacing.small

    Repeater {
        id: repeater

        model: ScriptModel {
            values: Object.keys(Plugins.activities)
        }

        Bubble {
            id: bubble

            required property string modelData
            readonly property var activity: Plugins.activities[modelData] ?? null

            shown: root.ready && root.shows(modelData)
            forceExpanded: shown && !!activity?.urgent
            size: root.size
            detailWidth: content.detail?.detailWidth ?? 0

            Loader {
                id: content

                // Whatever the plugin made it from, it has the properties the guide asks for
                readonly property var detail: item

                anchors.fill: parent
                source: bubble.activity?.bubble ?? ""
                onLoaded: {
                    detail.expandProg = Qt.binding(() => bubble.expandProg);
                    detail.mirrored = Qt.binding(() => bubble.mirrored);
                }
                onStatusChanged: if (status === Loader.Error)
                    Plugins.fail(bubble.modelData, Qt.createComponent(source).errorString())
            }
        }
    }
}
