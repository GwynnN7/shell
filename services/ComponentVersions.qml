pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.services
import qs.utils

// What the shell, library and CLI are each built from, and how far that is behind GitHub. They are
// installed separately, so any one of them can fall behind the others. Only looked up when asked
// (see refresh), which the About page does as it opens.
Singleton {
    id: root

    readonly property string org: "novae-dots"

    readonly property Part shell: Part {
        repo: "shell"
        branch: ShellUpdater.branch
    }
    readonly property Part lib: Part {
        repo: "lib"
    }
    readonly property Part cli: Part {
        repo: "cli"
    }

    // GitHub allows 60 requests an hour without an account, so an answer is kept for a while, on disk so
    // that restarting the shell does not ask again. A build GitHub did not have is most likely about to
    // be pushed, so that one is asked about again sooner.
    readonly property int maxAge: 10 * 60 * 1000
    readonly property int maxLocalAge: 60 * 1000
    property var saved: ({})

    // When the hourly requests come back, once they have run out
    property date limitedUntil: new Date(0)

    function refresh(): void {
        if (!versionProc.running)
            versionProc.running = true;
    }

    function save(repo: string, answer: var): void {
        saved = Object.assign({}, saved, {
            [repo]: answer
        });
        storage.setText(JSON.stringify(saved));
    }

    // onError is given the state the failure leaves a component in
    function get(path: string, onDone: var, onError: var): void {
        const headers = {
            "User-Agent": `caelestia-shell/${CUtils.version} (+https://github.com/${org}/shell)`,
            "Accept": "application/vnd.github+json"
        };

        Requests.get(`https://api.github.com/repos/${org}/${path}`, text => {
            let json;
            try {
                json = JSON.parse(text);
            } catch (error) {
                console.warn(lc, `Unable to parse GitHub response for ${path}: ${error}`);
                onError("error");
                return;
            }
            onDone(json);
        }, (error, meta) => {
            console.warn(lc, `GitHub check failed for ${path}: ${error}`);
            const status = meta?.statusCode ?? 0;
            const resetsAt = Number(meta?.headers?.["x-ratelimit-reset"] ?? 0) * 1000;
            if ((status === 403 || status === 429) && meta?.headers?.["x-ratelimit-remaining"] === "0" && resetsAt > Date.now()) {
                // On to the next full minute, as it is shown without the seconds
                root.limitedUntil = new Date(Math.ceil(resetsAt / 60000) * 60000);
                onError("limited");
            } else {
                onError(status === 404 ? "local" : "error");
            }
        }, headers);
    }

    // The CLI is optional; the sh wrapper avoids a warning when it isn't installed. One line each, e.g.
    // "caelestia-lib 1.0.0 (revision 47fe9c0..., distributed by AUR (package: novae-lib))"
    Process {
        id: versionProc

        command: ["sh", "-c", "caelestia --version 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const part of [root.shell, root.lib, root.cli]) {
                    const m = new RegExp(`^caelestia-${part.repo} (\\S+)(?: \\(revision ([0-9a-f]+), distributed by (.*)\\))?`, "m").exec(text);
                    part.update(m?.[1] ?? "", m?.[2] ?? "", /\(package: ([^\s)]+)\)/.exec(m?.[3] ?? "")?.[1] ?? "");
                }
            }
        }
    }

    FileView {
        id: storage

        path: `${Paths.cache}/component-versions.json`
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                root.saved = JSON.parse(text()) ?? {};
            } catch (error) {
                root.saved = {};
            }
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.services.componentversions"
        defaultLogLevel: LoggingCategory.Info
    }

    component Part: QtObject {
        id: part

        required property string repo
        property string branch: "main"

        property string version
        property string revision
        property string packageName
        // Version of the newest release
        property string latest
        // Commits this build is missing: up to the newest release for a package, which gets nothing
        // sooner, and up to the branch for a build from source
        property int behind
        // "idle" | "checking" | "current" | "behind" | "local" (a commit GitHub does not have) |
        // "limited" (out of requests, see limitedUntil) | "error"
        property string state: "idle"

        // What an answer is about; any other build or branch needs a new one
        readonly property string build: `${revision} ${packageName} ${branch}`

        function update(newVersion: string, newRevision: string, newPackage: string): void {
            version = newVersion;
            revision = newRevision;
            packageName = newPackage;

            if (state === "checking" || !revision)
                return;

            const last = root.saved[repo];
            const age = Date.now() - (last?.checkedAt ?? 0);
            if (last?.build === build && age >= 0 && age < (last.state === "local" ? root.maxLocalAge : root.maxAge)) {
                latest = last.latest;
                behind = last.behind;
                state = last.state;
                return;
            }

            if (Date.now() < root.limitedUntil.getTime()) {
                state = "limited";
                return;
            }

            state = "checking";
            root.get(`${repo}/releases/latest`, json => {
                part.latest = (json.tag_name ?? "").replace(/^v/, "");
                part.compare(part.packageName && json.tag_name ? json.tag_name : part.branch);
            }, failure => part.state = failure === "limited" ? "limited" : "error");
        }

        function compare(target: string): void {
            // The changed files only come with the first page, and are most of the response
            const asked = build;
            root.get(`${repo}/compare/${revision}...${encodeURIComponent(target)}?per_page=1&page=2`, json => {
                part.behind = json.ahead_by ?? 0;
                part.finish(asked, part.behind > 0 ? "behind" : "current");
            }, failure => {
                part.behind = 0;
                part.finish(asked, failure);
            });
        }

        function finish(asked: string, result: string): void {
            state = result;
            if (result === "error" || result === "limited")
                return;
            root.save(repo, {
                build: asked,
                latest,
                behind,
                state,
                checkedAt: Date.now()
            });
        }
    }
}
