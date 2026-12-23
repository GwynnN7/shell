import QtQuick
import qs.services
import qs.modules.nexus

// NOTE(fork): a settings page a plugin adds, and the pages that one opens, in the order the plugin
// lists them (see the "page" slot in services/Plugins.qml)
StackPage {
    id: root

    readonly property string pluginId: PageRegistry.pages[nState.currentPageIdx]?.key ?? ""

    // Once, rather than following the page number: this one is on its way out when that changes
    function load(): list<Component> {
        const found = (Plugins.pages[pluginId]?.pages ?? []).map(url => Qt.createComponent(url));
        for (const page of found)
            if (page.status === Component.Error)
                Qt.callLater(Plugins.fail, pluginId, page.errorString());
        return found;
    }

    pages: load()
}
