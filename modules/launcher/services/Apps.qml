pragma Singleton

import Quickshell
import Caelestia.Config
import Caelestia.Models
import qs.utils

Searcher {
    id: root

    // Pass the desktop entry's id as foot's initial title rather than overriding the terminal's
    // window class, so user window rules matching the terminal's class continue to apply while the
    // dock can still identify the hosted TUI app. Other terminals are left alone because their
    // --title flags lock the title and stop apps from updating it
    function terminalCommand(entry: DesktopEntry): list<string> {
        const term = [...GlobalConfig.general.apps.terminal];
        const first = term[0] ?? "";
        const bin = first.slice(first.lastIndexOf("/") + 1);
        const title = entry.id || entry.name || "";
        if (title && (bin === "foot" || bin === "footclient") && !term.some(a => a === "-T" || a === "--title" || a.startsWith("--title=")))
            term.splice(1, 0, "-T", title);
        return [...term, `${Quickshell.shellDir}/assets/wrap_term_launch.sh`, ...entry.command];
    }

    function launch(entry: DesktopEntry): void {
        appDb.incrementFrequency(entry.id);

        if (entry.runInTerminal)
            AppLauncher.exec(root.terminalCommand(entry), entry.workingDirectory);
        else if (GlobalConfig.general.apps.launchPrefix.length > 0)
            AppLauncher.exec(entry.command, entry.workingDirectory);
        else
            entry.execute();
    }

    function search(search: string): var {
        const prefix = GlobalConfig.launcher.specialPrefix;

        if (search.startsWith(`${prefix}i `)) {
            keys = ["id", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}c `)) {
            keys = ["categories", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}d `)) {
            keys = ["comment", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}e `)) {
            keys = ["execString", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}w `)) {
            keys = ["startupClass", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}g `)) {
            keys = ["genericName", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}k `)) {
            keys = ["keywords", "name"];
            weights = [0.9, 0.1];
        } else {
            keys = ["name"];
            weights = [1];

            if (!search.startsWith(`${prefix}t `))
                return query(search).map(e => e.entry);
        }

        const results = query(search.slice(prefix.length + 2)).map(e => e.entry);
        if (search.startsWith(`${prefix}t `))
            return results.filter(a => a.runInTerminal);
        return results;
    }

    function selector(item: var): string {
        return keys.map(k => item[k]).join(" ");
    }

    list: appDb.apps
    useFuzzy: GlobalConfig.launcher.useFuzzy.apps

    AppDb {
        id: appDb

        path: `${Paths.state}/apps.sqlite`
        favouriteApps: GlobalConfig.launcher.favouriteApps
        entries: DesktopEntries.applications.values.filter(a => !Strings.testRegexList(GlobalConfig.launcher.hiddenApps, a.id))
    }
}
