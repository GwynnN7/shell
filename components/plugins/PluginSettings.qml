import QtQuick
import Quickshell.Io
import qs.utils

// NOTE(fork): a plugin's own settings, kept in ~/.config/caelestia/plugins/<plugin>.json. A plugin
// makes one singleton out of this, with its settings and their defaults in the JsonAdapter:
//
//     pragma Singleton
//     PluginSettings {
//         property alias values: values
//         plugin: "snow"
//         JsonAdapter {
//             id: values
//             property int amount: 150
//         }
//     }
//
// Setting one saves it, and an edit to the file shows straight away.
FileView {
    id: root

    required property string plugin

    path: `${Paths.config}/plugins/${plugin}.json`
    blockLoading: true
    watchChanges: true
    // No file yet only means nothing has been changed from the defaults
    printErrors: false
    onFileChanged: reload()
    onAdapterUpdated: writeAdapter()
}
