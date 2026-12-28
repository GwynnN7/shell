pragma Singleton

import Quickshell
import qs.services

// NOTE(fork): the order of the dashboard's tabs, for the dashboard itself (modules/dashboard/Content.qml)
// and the page that sets it (modules/nexus/pages/panels/DashboardPanel.qml). A tab is any object with an
// `id`; the order is Config.dashboard.tabOrder. Whether a tab shows is not kept here
Singleton {
    id: root

    // The ones plugins add. Their ids are marked as a plugin's, so that none is taken for one of the shell's
    readonly property var added: Object.entries(Plugins.dashboardTabs).filter(([, tab]) => tab.enabled ?? true).map(([id, tab]) => ({
                id: `plugin-${id}`,
                name: tab.name,
                icon: tab.icon,
                component: tab.component
            }))

    function parse(order: string): var {
        return order.split(";").map(id => id.trim()).filter(id => id);
    }

    // The tabs as the user ordered them. Ones the order does not mention keep their own order, at the end
    function sorted(tabs: var, order: string): var {
        const ids = root.parse(order);
        const known = tabs.filter(t => ids.includes(t.id)).sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
        return [...known, ...tabs.filter(t => !ids.includes(t.id))];
    }

    // The order after moving one of those tabs to where another is. Ids in it that there is no tab for at
    // the moment, being hidden or a plugin's that is not running, keep their place
    function moved(tabs: var, order: string, from: int, to: int): string {
        const shown = root.sorted(tabs, order).map(t => t.id);
        const ids = [...new Set([...root.parse(order), ...shown])];
        const target = ids.indexOf(shown[to]);
        ids.splice(target, 0, ...ids.splice(ids.indexOf(shown[from]), 1));
        return ids.join(";");
    }
}
