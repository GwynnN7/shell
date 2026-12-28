pragma Singleton

import Quickshell

// NOTE(fork): the order of the dashboard's tabs, for the dashboard itself (modules/dashboard/Content.qml)
// and the page that sets it (modules/nexus/pages/panels/DashboardPanel.qml). A tab is any object with an
// `id`; the order is Config.dashboard.tabOrder. Whether a tab shows is not kept here
Singleton {
    id: root

    function parse(order: string): var {
        return order.split(";").map(id => id.trim()).filter(id => id);
    }

    // The tabs as the user ordered them. Ones the order does not mention keep their own order, at the end
    function sorted(tabs: var, order: string): var {
        const ids = root.parse(order);
        const known = tabs.filter(t => ids.includes(t.id)).sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
        return [...known, ...tabs.filter(t => !ids.includes(t.id))];
    }

    // The order after moving one of those tabs. Ids there is no tab for at the moment stay, at the end
    function moved(tabs: var, order: string, from: int, to: int): string {
        const ids = root.sorted(tabs, order).map(t => t.id);
        ids.splice(to, 0, ...ids.splice(from, 1));
        return [...ids, ...root.parse(order).filter(id => !ids.includes(id))].join(";");
    }
}
