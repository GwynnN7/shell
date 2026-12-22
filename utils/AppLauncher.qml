pragma Singleton

import Quickshell
import Caelestia.Config

// NOTE(fork): central launcher for user applications, supporting an optional launchPrefix.
// Small shell helpers keep calling Quickshell.execDetached directly.
Singleton {
    function exec(command: list<string>, workingDirectory = ""): void {
        if (!command || command.length === 0)
            return;

        const prefix = GlobalConfig.general.apps.launchPrefix;
        const full = prefix.length > 0 ? [...prefix, ...command] : command;

        if (workingDirectory)
            Quickshell.execDetached({
                command: full,
                workingDirectory: workingDirectory
            });
        else
            Quickshell.execDetached(full);
    }

    function openUrl(url: string): void {
        if (!url)
            return;

        const browser = GlobalConfig.general.apps.browser;
        if (browser.length > 0 && /^https?:\/\//i.test(url))
            exec([...browser, url]);
        else
            exec(["xdg-open", url]);
    }
}
