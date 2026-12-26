pragma Singleton

import Quickshell
import Caelestia.Config
import qs.services

// The sidebar's tabs, in the order its tab bar shows them. The notification dock is always the
// first tab; the others are on unless turned off in the settings
// (see modules/notifpopout/Content.qml)
Singleton {
    id: root

    readonly property var keys: {
        const tabs = ["notifications"];
        // The ones plugins add, each under its plugin's id: some straight after the notifications, and
        // the rest after the shell's own
        const added = Object.keys(Plugins.sidebars).filter(id => Plugins.sidebars[id].enabled ?? true);
        tabs.push(...added.filter(id => Plugins.sidebars[id].leading));
        if (GlobalConfig.sidebar.todo ?? true)
            tabs.push("todo");
        if (GlobalConfig.sidebar.notes ?? true)
            tabs.push("notes");
        tabs.push(...added.filter(id => !Plugins.sidebars[id].leading));
        return tabs;
    }

    function indexOf(key: string): int {
        return root.keys.indexOf(key);
    }

    function isEnabled(key: string): bool {
        return root.indexOf(key) !== -1;
    }
}
