pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.services
import qs.utils

// NOTE(fork): the website's GitHub Actions runs, for the build watcher - the notch's build bubble
// and the desktop builds card. Read through `gh`, so it sees whatever the signed-in account can,
// private repositories included, and needs nothing set up beyond `gh auth login`.
//
// Polled: once a minute while nothing is running, every ten seconds while something is. A run in
// progress also has its jobs read, for the step it is on. Which repositories are watched are kept
// in the state folder (builds.json) and can be changed with the settings page or by IPC
// (`addRepo`, `removeRepo`, `setRepo`).
//
// A site built somewhere other than GitHub Actions (Cloudflare Pages, Vercel, Netlify and the like)
// has no runs to list: those hosts report each build back as a check on the commit instead. So a
// repository with no Actions runs is read through its commits' checks - the latest commits on the
// default branch, each with the check runs on it - and shown the same way (see applyChecks)
//
// One push can start several workflows (or be built by several hosts), and each is a run of its own
// to GitHub. They are put together into one build per commit, which is only done once all of them
// are and has only passed if none of them failed (see combine)
//
// All of it is the build watcher plugin (Nexus -> Plugins), and nothing here runs while that is off
Singleton {
    id: root

    readonly property bool enabled: GlobalConfig.plugins.builds.enabled

    // Whether the saved state below has been read, and whether the bar has been given its entry
    property bool storeRead
    property bool placedInBar

    // Watched repositories, in the order they were added. An empty list stops polling
    property var repos: []
    // Kept for anything that still asks for "the" repository: the first one tracked
    readonly property string repo: root.repos.length > 0 ? root.repos[0] : ""

    // Per repository state, keyed by owner/name:
    // { runs, source, fetchedAt, error, seenRunningKey }
    property var repoStates: ({})

    // Notices for runs that have just finished, each { key, until }. They are shown one at a time
    // and are dropped once dismissed or their timer runs out
    property var notices: []
    // Runs whose bubble was put away, so each stays away until the next run
    property var dismissedKeys: ({})

    // Newest first across all watched repositories, with each run carrying its repo and source
    readonly property var allRuns: {
        const out = [];
        for (const repo of root.repos) {
            const runs = root.repoStates[repo]?.runs ?? [];
            for (const run of runs)
                out.push(run);
        }
        return out;
    }

    // All runs newest first, for the card's history list
    readonly property var runs: root.allRuns.slice().sort((a, b) => root.runTime(b) - root.runTime(a))

    // A finished run that was seen running, so the notch can show it briefly (or until dismissed)
    readonly property var activeNotice: {
        if (root.notices.length === 0)
            return null;
        const byKey = {};
        for (const run of root.allRuns)
            byKey[run.key] = run;
        const active = [];
        for (const notice of root.notices) {
            const run = byKey[notice.key];
            if (run && !root.dismissedKeys[run.key])
                active.push(run);
        }
        if (active.length === 0)
            return null;
        active.sort((a, b) => root.runTime(b) - root.runTime(a));
        return active[0];
    }

    // What the notch and card show: a just-finished build first, then a running one, then the newest
    // run. With several tracked repositories this is still one at a time
    readonly property var latest: {
        if (root.activeNotice)
            return root.activeNotice;
        const running = root.allRuns.filter(r => root.isRunning(r));
        if (running.length > 0) {
            running.sort((a, b) => root.runTime(b) - root.runTime(a));
            return running[0];
        }
        return root.runs.length > 0 ? root.runs[0] : null;
    }

    readonly property bool running: root.isRunning(root.latest)
    readonly property bool anyRunning: root.allRuns.some(r => root.isRunning(r))
    readonly property bool loaded: root.fetchedAt > 0
    readonly property real fetchedAt: {
        let latest = 0;
        for (const repo of root.repos) {
            const at = root.repoStates[repo]?.fetchedAt ?? 0;
            if (at > latest)
                latest = at;
        }
        return latest;
    }
    // "", or why there is nothing fresh: "missing" (no `gh` installed), "auth", "repo", "network"
    readonly property string error: {
        for (const repo of root.repos) {
            const err = root.stateFor(repo).error;
            if (err === "missing" || err === "auth")
                return err;
        }
        if (!root.loaded) {
            for (const repo of root.repos) {
                const err = root.stateFor(repo).error;
                if (err)
                    return err;
            }
        }
        return "";
    }
    // NOTE(fork): where the shown run came from: "actions", or "checks" for a host reporting on commits
    readonly property string source: root.latest?.source ?? "actions"
    // Where to look, set in Settings > Services: "auto" reads Actions and only falls back to the
    // commits' checks for a repository with no runs at all, so a repository that builds on Actions
    // sees no change; "actions" never falls back; "checks" goes straight to the checks
    property string mode: "auto"

    // While a run is going: the job and step it is on, and how many of its steps are done
    property string currentStep
    property int stepsDone
    property int stepsTotal

    // How long a successful run usually takes, from the recent ones, in ms; 0 with none to go on.
    // What the notch's ring fills against while a run is in progress
    readonly property real typicalDuration: {
        const repo = root.latest?.repo;
        const done = root.allRuns.filter(r => (!repo || r.repo === repo) && r.status === "completed" && r.conclusion === "success" && r.startedAt && r.updatedAt).slice(0, 5);
        if (done.length === 0)
            return 0;
        return done.reduce((a, r) => a + (r.updatedAt - r.startedAt), 0) / done.length;
    }

    // How far the running build has likely got, 0-1, or -1 with nothing to judge it by. Never
    // quite full: a slow run should not sit at 100% looking finished
    readonly property real progress: {
        if (!root.running || !root.latest?.startedAt || root.typicalDuration <= 0)
            return -1;
        return Math.min(0.97, Math.max(0, (Time.date - root.latest.startedAt) / root.typicalDuration));
    }

    // The notch's moment with a run that has just finished: a pass is shown for a little while, a
    // failure until it is dismissed (or for long enough that it has surely been seen)
    readonly property bool flashing: root.activeNotice !== null
    readonly property bool notchWanted: root.latest !== null && !root.dismissedKeys[root.latest.key] && (root.running || root.flashing)

    // The ring and the elapsed time count in seconds while a run is going, which the clock only
    // ticks in while somebody has asked it to
    property bool holdsSeconds

    // NOTE(fork): a refresh asked for while one is still out (the saved repositories loading while
    // the default one is being read, a repository or source changed in settings) waits for that to
    // finish and goes again, and an answer for a repository or source no longer watched is thrown away
    property var refreshQueue: []
    property bool refreshPending: false
    property bool jobsPending: false

    function isRunning(run: var): bool {
        return !!run && run.status !== "completed";
    }

    function runTime(run: var): real {
        if (!run)
            return 0;
        const date = root.isRunning(run) ? (run.startedAt ?? run.createdAt) : (run.updatedAt ?? run.startedAt ?? run.createdAt);
        return date ? date.getTime() : 0;
    }

    function normalizeRepos(list: var): var {
        const out = [];
        for (const item of list ?? []) {
            if (typeof item !== "string")
                continue;
            const repo = item.trim();
            if (/^[\w.-]+\/[\w.-]+$/.test(repo) && !out.includes(repo))
                out.push(repo);
        }
        return out;
    }

    function stateFor(repo: string): var {
        return root.repoStates[repo] ?? {
            runs: [],
            source: "actions",
            fetchedAt: 0,
            error: "",
            seenRunningKey: ""
        };
    }

    function latestOf(repo: string): var {
        const runs = root.stateFor(repo).runs ?? [];
        return runs.length > 0 ? runs[0] : null;
    }

    function setRepoError(repo: string, error: string): void {
        if (!root.repos.includes(repo))
            return;
        const state = root.stateFor(repo);
        root.repoStates = Object.assign({}, root.repoStates, {
            [repo]: Object.assign({}, state, {
                error: error
            })
        });
    }

    // NOTE(fork): `gh` with the given arguments, run through sh so that a machine without it says so.
    // Started directly, a missing program fails to launch with nothing on stderr, which left the
    // card and the notch waiting on builds that would never come, with no error anywhere
    function gh(args: list<string>): list<string> {
        return ["sh", "-c", 'command -v gh >/dev/null 2>&1 || { echo "caelestia: gh not installed" >&2; exit 127; }; exec gh "$@"', "gh", ...args];
    }

    // What went wrong, from what `gh` (or the wrapper above) said on stderr
    function errorFor(err: string): string {
        if (err.includes("caelestia: gh not installed"))
            return "missing";
        if (err.includes("auth login") || err.includes("authentication"))
            return "auth";
        if (err.includes("Could not resolve to a Repository") || err.includes("HTTP 404") || err.includes("NOT_FOUND"))
            return "repo";
        return "network";
    }

    function refresh(): void {
        if (!root.enabled)
            return;
        if (listProc.running || checksProc.running) {
            root.refreshPending = true;
            return;
        }
        root.refreshQueue = root.repos.slice();
        root.advanceRefresh();
    }

    function advanceRefresh(): void {
        if (listProc.running || checksProc.running)
            return;
        if (root.refreshQueue.length > 0) {
            root.fetchRepo(root.refreshQueue.shift());
            return;
        }
        if (root.refreshPending) {
            root.refreshPending = false;
            root.refresh();
        }
    }

    function fetchRepo(repo: string): void {
        if (!root.enabled)
            return;
        if (!root.repos.includes(repo)) {
            root.advanceRefresh();
            return;
        }
        if (root.mode === "checks") {
            root.fetchChecks(repo, root.mode);
            return;
        }
        listProc.forRepo = repo;
        listProc.forMode = root.mode;
        listProc.command = root.gh(["run", "list", "-R", repo, "-L", "30", "--json", "databaseId,headSha,number,status,conclusion,displayTitle,headBranch,event,workflowName,createdAt,startedAt,updatedAt,url"]);
        listProc.running = true;
    }

    // NOTE(fork): the latest commits on the default branch with the checks reported on them, for a
    // repository with no Actions runs (see the note at the top)
    function fetchChecks(repo: string, mode: string): void {
        if (!root.repos.includes(repo))
            return;
        checksProc.forRepo = repo;
        checksProc.forMode = mode;
        const [owner, name] = repo.split("/");
        checksProc.command = root.gh(["api", "graphql", "-F", `owner=${owner}`, "-F", `name=${name}`, "-f", "query=query($owner:String!,$name:String!){repository(owner:$owner,name:$name){defaultBranchRef{name target{... on Commit{history(first:8){nodes{oid messageHeadline committedDate checkSuites(first:20){nodes{app{slug} checkRuns(first:20){nodes{databaseId name status conclusion startedAt completedAt detailsUrl}}}}}}}}}}}"]);
        checksProc.running = true;
    }

    function scheduleNoticeTimer(): void {
        const now = Date.now();
        const active = root.notices.filter(n => n.until > now);
        if (active.length !== root.notices.length)
            root.notices = active;
        if (active.length === 0) {
            flashTimer.stop();
            return;
        }
        const nextExpiry = Math.min(...active.map(n => n.until));
        flashTimer.interval = Math.max(1, nextExpiry - now);
        flashTimer.restart();
    }

    function addNotice(key: string, failed: bool): void {
        const until = Date.now() + (failed ? 10 * 60 * 1000 : 20 * 1000);
        const next = root.notices.filter(n => n.key !== key);
        next.push({
            key: key,
            until: until
        });
        root.notices = next;
        root.scheduleNoticeTimer();
    }

    function removeNoticesForRepo(repo: string): void {
        const next = root.notices.filter(n => !n.key.startsWith(`${repo}:`));
        if (next.length === root.notices.length)
            return;
        root.notices = next;
        root.scheduleNoticeTimer();
    }

    function dismiss(): void {
        const r = root.latest;
        if (!r)
            return;
        const dismissed = Object.assign({}, root.dismissedKeys);
        dismissed[r.key] = true;
        root.dismissedKeys = dismissed;
        root.notices = root.notices.filter(n => n.key !== r.key);
        root.scheduleNoticeTimer();
    }

    function open(run: var): void {
        const r = run ?? root.latest;
        const repo = r?.repo || root.repo;
        if (r?.url)
            AppLauncher.openUrl(r.url);
        else if (repo)
            AppLauncher.openUrl(`https://github.com/${repo}/${r?.source === "checks" ? "commits" : "actions"}`);
    }

    function setRepos(list: var): void {
        const next = root.normalizeRepos(list);
        const states = {};
        for (const repo of next) {
            if (root.repoStates[repo])
                states[repo] = root.repoStates[repo];
        }
        const changed = next.length !== root.repos.length || next.some((r, i) => r !== root.repos[i]);
        root.repos = next;
        root.repoStates = states;
        root.notices = root.notices.filter(n => next.some(r => n.key.startsWith(`${r}:`)));
        root.scheduleNoticeTimer();
        if (!changed)
            return;
        root.refreshQueue = [];
        root.refreshPending = false;
        root.save();
        root.refresh();
    }

    function addRepo(repo: string): bool {
        const clean = String(repo ?? "").trim();
        if (!/^[\w.-]+\/[\w.-]+$/.test(clean) || root.repos.includes(clean))
            return false;
        root.setRepos([...root.repos, clean]);
        return true;
    }

    function removeRepo(repo: string): void {
        if (!root.repos.includes(repo))
            return;
        root.setRepos(root.repos.filter(r => r !== repo));
    }

    function setRepo(repo: string): void {
        const clean = String(repo ?? "").trim();
        if (!/^[\w.-]+\/[\w.-]+$/.test(clean))
            return;
        root.setRepos([clean]);
    }

    function setMode(mode: string): void {
        if (!["auto", "actions", "checks"].includes(mode) || mode === root.mode)
            return;
        root.mode = mode;
        root.repoStates = {};
        root.notices = [];
        root.dismissedKeys = {};
        root.currentStep = "";
        root.stepsDone = 0;
        root.stepsTotal = 0;
        root.refreshQueue = [];
        root.refreshPending = false;
        root.scheduleNoticeTimer();
        root.save();
        root.refresh();
    }

    function save(): void {
        store.setText(JSON.stringify({
            repos: root.repos,
            mode: root.mode,
            placedInBar: root.placedInBar
        }));
    }

    // NOTE(fork): a bar layout saved before the build ring existed has no entry for it, so it gets
    // one, by the download ring. Only the once: after that taking it out of the bar is a choice
    function placeInBar(): void {
        if (!root.enabled || !root.storeRead || root.placedInBar)
            return;

        const entries = GlobalConfig.bar.entries;
        const ids = entries.values.map(e => e.id);
        if (!ids.includes("builds")) {
            const entry = {
                id: "builds",
                enabled: true
            };
            const before = ["downloads", "timer", "tray", "clock", "statusIcons", "power"].map(id => ids.indexOf(id)).find(i => i >= 0);
            if (before === undefined)
                entries.insert(entry);
            else
                entries.insert(entry, before);
        }
        root.placedInBar = true;
        root.save();
    }

    // A pass, a failure, a run still going: one word each, for the cards and the notch
    function statusLabel(run: var): string {
        if (!run)
            return Tr.tr("No builds yet");
        if (run.status === "queued" || run.status === "waiting" || run.status === "pending" || run.status === "requested")
            return Tr.tr("Queued");
        if (run.status !== "completed")
            return Tr.tr("Building");
        switch (run.conclusion) {
        case "success":
            return Tr.tr("Passed");
        case "failure":
        case "startup_failure":
            return Tr.tr("Failed");
        case "cancelled":
            return Tr.tr("Cancelled");
        case "skipped":
            return Tr.tr("Skipped");
        case "timed_out":
            return Tr.tr("Timed out");
        default:
            return run.conclusion || Tr.tr("Finished");
        }
    }

    function statusIcon(run: var): string {
        if (!run)
            return "rocket_launch";
        if (run.status !== "completed")
            return "progress_activity";
        switch (run.conclusion) {
        case "success":
            return "check_circle";
        case "failure":
        case "startup_failure":
        case "timed_out":
            return "cancel";
        case "cancelled":
            return "block";
        default:
            return "radio_button_unchecked";
        }
    }

    function failed(run: var): bool {
        return !!run && run.status === "completed" && ["failure", "startup_failure", "timed_out"].includes(run.conclusion);
    }

    // "4 min 12 s", "38 s": how long a run took, or has been going
    function durationLabel(run: var): string {
        if (!run?.startedAt)
            return "";
        const end = run.status === "completed" && run.updatedAt ? run.updatedAt : Time.date;
        const secs = Math.max(0, Math.round((end - run.startedAt) / 1000));
        if (secs < 60)
            return Tr.tr("%1 s").arg(secs);
        const m = Math.floor(secs / 60);
        return secs % 60 === 0 ? Tr.tr("%1 min").arg(m) : Tr.tr("%1 min %2 s").arg(m).arg(secs % 60);
    }

    // "just now", "5 min ago", "3 h ago", "2 d ago"
    function agoLabel(run: var): string {
        const d = run?.updatedAt ?? run?.createdAt;
        if (!d)
            return "";
        const mins = Math.max(0, Math.round((Time.date - d) / 60000));
        if (mins < 1)
            return Tr.tr("just now");
        if (mins < 60)
            return Tr.tr("%1 min ago").arg(mins);
        const h = Math.floor(mins / 60);
        if (h < 24)
            return Tr.tr("%1 h ago").arg(h);
        return Tr.tr("%1 d ago").arg(Math.floor(h / 24));
    }

    function parseDate(s: var): var {
        if (!s || (typeof s === "string" && s.startsWith("0001")))
            return null;
        const d = new Date(s);
        return isNaN(d.getTime()) ? null : d;
    }

    // NOTE(fork): the check runs on each commit as runs: the commit's headline for the title, the
    // host's check for the workflow. GitHub Actions' own are left out (a repository with any of those
    // is read through its runs instead). A host that only says when it finished gives the same start
    // and end, so a finished build has no length to go on
    function applyChecks(data: var, repo: string): void {
        const ref = data?.data?.repository?.defaultBranchRef;
        const runs = [];
        for (const commit of ref?.target?.history?.nodes ?? []) {
            for (const suite of commit.checkSuites?.nodes ?? []) {
                if (suite.app?.slug === "github-actions")
                    continue;
                for (const check of suite.checkRuns?.nodes ?? []) {
                    const started = root.parseDate(check.startedAt);
                    const completed = root.parseDate(check.completedAt);
                    const status = (check.status ?? "").toLowerCase();
                    runs.push({
                        databaseId: check.databaseId,
                        headSha: commit.oid,
                        number: runs.length + 1,
                        displayTitle: commit.messageHeadline ?? "",
                        headBranch: ref.name ?? "",
                        event: "push",
                        workflowName: check.name ?? "",
                        status: status === "completed" ? "completed" : status === "in_progress" ? "in_progress" : "queued",
                        conclusion: (check.conclusion ?? "").toLowerCase(),
                        url: check.detailsUrl ?? "",
                        createdAt: commit.committedDate,
                        startedAt: started && completed && started.getTime() === completed.getTime() ? null : check.startedAt,
                        updatedAt: check.completedAt ?? check.startedAt
                    });
                }
            }
        }
        root.apply(repo, "checks", runs);
    }

    // NOTE(fork): every run one push started, as the one build shown for it. It goes on until the last
    // of them is done, and then has the worst of their results, the way GitHub marks the commit: a
    // lint that failed early is not forgotten because the build after it passed. A workflow run more
    // than once on the same commit counts by its newest run
    function combine(repo: string, all: var): var {
        const byWorkflow = {};
        for (const run of all) {
            const other = byWorkflow[run.workflow];
            if (!other || (run.createdAt ?? 0) > (other.createdAt ?? 0) || (+run.createdAt === +other.createdAt && (run.startedAt ?? 0) > (other.startedAt ?? 0)))
                byWorkflow[run.workflow] = run;
        }
        const runs = Object.values(byWorkflow);
        const going = runs.filter(r => r.status !== "completed");
        const active = going.find(r => r.status === "in_progress") ?? going[0];
        const order = ["failure", "startup_failure", "timed_out", "action_required", "cancelled", "stale", "success", "neutral", "skipped"];
        const rank = r => {
            const at = order.indexOf(r.conclusion);
            return at < 0 ? order.length : at;
        };
        const worst = runs.reduce((a, b) => rank(b) < rank(a) ? b : a);
        const shown = active ?? worst;
        const starts = runs.map(r => r.startedAt).filter(Boolean);
        const ends = runs.map(r => r.updatedAt).filter(Boolean);
        const started = starts.length > 0 ? new Date(Math.min(...starts)) : null;

        return Object.assign({}, shown, {
            key: `${repo}:${shown.sha}:${shown.event}`,
            // What went wrong, when only some of it did
            failedIn: active || runs.length < 2 ? "" : runs.filter(r => root.failed(r)).map(r => r.workflow).join(", "),
            // Queued only while none of it has begun: between two of its runs it is still going
            status: active ? (runs.some(r => r.status === "in_progress" || r.status === "completed") ? "in_progress" : active.status) : "completed",
            conclusion: active ? "" : worst.conclusion,
            startedAt: started,
            updatedAt: ends.length > 0 ? new Date(Math.max(...ends)) : null
        });
    }

    function apply(repo: string, source: string, list: var): void {
        if (!root.enabled || !root.repos.includes(repo))
            return;

        // Grouped by the push they came from, in the order they came in (newest first)
        const groups = new Map();
        for (const r of list) {
            const started = root.parseDate(r.startedAt);
            const created = root.parseDate(r.createdAt);
            const run = {
                id: r.databaseId,
                sha: r.headSha || String(r.databaseId),
                repo: repo,
                number: r.number,
                title: r.displayTitle ?? "",
                branch: r.headBranch ?? "",
                event: r.event ?? "",
                workflow: r.workflowName ?? "",
                status: r.status ?? "",
                conclusion: r.conclusion ?? "",
                url: r.url ?? "",
                source: source,
                createdAt: created,
                startedAt: source === "checks" ? started : started ?? created,
                updatedAt: root.parseDate(r.updatedAt)
            };
            const group = `${run.sha}:${run.event}`;
            if (!groups.has(group))
                groups.set(group, []);
            groups.get(group).push(run);
        }
        const runs = [...groups.values()].slice(0, 8).map(g => root.combine(repo, g));

        const old = root.stateFor(repo);
        const next = runs[0] ?? null;
        let seen = old.seenRunningKey ?? "";

        if (next && root.isRunning(next)) {
            if (seen !== next.key) {
                // A new run takes over from whatever the last one was showing for this repository
                root.removeNoticesForRepo(repo);
            }
            seen = next.key;
        } else if (seen !== "") {
            const seenRun = runs.find(r => r.key === seen);
            if (seenRun && !root.isRunning(seenRun)) {
                seen = "";
                root.addNotice(seenRun.key, root.failed(seenRun));
            } else if (!seenRun) {
                seen = "";
            }
        }

        root.repoStates = Object.assign({}, root.repoStates, {
            [repo]: {
                runs: runs,
                source: source,
                fetchedAt: Date.now(),
                error: "",
                seenRunningKey: seen
            }
        });
        root.syncJobs();
    }

    function applyJobs(jobs: var): void {
        let done = 0;
        let total = 0;
        let step = "";
        for (const job of jobs) {
            for (const s of job.steps ?? []) {
                total++;
                if (s.status === "completed")
                    done++;
                else if (!step && s.status === "in_progress")
                    step = s.name;
            }
            if (!step && job.status === "in_progress")
                step = job.name;
        }
        root.stepsDone = done;
        root.stepsTotal = total;
        root.currentStep = step;
    }

    function syncJobs(): void {
        const run = root.latest;
        if (!run || !root.isRunning(run) || run.source !== "actions" || !run.repo)
            return;
        if (jobsProc.running) {
            if (jobsProc.forKey !== run.key)
                root.jobsPending = true;
            return;
        }
        jobsProc.forKey = run.key;
        jobsProc.command = root.gh(["run", "view", String(run.id), "-R", run.repo, "--json", "jobs"]);
        jobsProc.running = true;
    }

    onLatestChanged: {
        const run = root.latest;
        if (!run || !root.isRunning(run) || run.source !== "actions") {
            if (!root.isRunning(run)) {
                root.currentStep = "";
                root.stepsDone = 0;
                root.stepsTotal = 0;
            }
        } else if (jobsProc.forKey !== run.key) {
            root.currentStep = "";
            root.stepsDone = 0;
            root.stepsTotal = 0;
        }
        root.syncJobs();
    }

    onAnyRunningChanged: {
        if (root.anyRunning !== root.holdsSeconds) {
            Time.secondsUsers += root.anyRunning ? 1 : -1;
            root.holdsSeconds = root.anyRunning;
        }
    }

    // Switched off: nothing is left showing in the notch or on the card
    onEnabledChanged: {
        if (root.enabled) {
            root.placeInBar();
            root.refresh();
            return;
        }
        root.refreshQueue = [];
        root.refreshPending = false;
        root.repoStates = {};
        root.notices = [];
        root.scheduleNoticeTimer();
    }

    Component.onCompleted: root.refresh()

    Process {
        id: listProc

        property string forRepo
        property string forMode
        readonly property bool current: forRepo !== "" && root.repos.includes(forRepo) && forMode === root.mode

        onExited: root.advanceRefresh()

        stdout: StdioCollector {
            onStreamFinished: {
                if (!listProc.current)
                    return;
                const out = text.trim();
                if (!out.startsWith("["))
                    return;
                try {
                    const list = JSON.parse(out);
                    // NOTE(fork): no Actions runs at all: the site is built elsewhere, and its host's
                    // checks on the commits are what there is to show
                    if (list.length === 0 && listProc.forMode === "auto") {
                        root.fetchChecks(listProc.forRepo, listProc.forMode);
                        return;
                    }
                    root.apply(listProc.forRepo, "actions", list);
                } catch (e) {
                    root.setRepoError(listProc.forRepo, "network");
                }
            }
        }

        // `gh` says what went wrong on stderr, and says nothing there when all is well
        stderr: StdioCollector {
            onStreamFinished: {
                const err = text;
                if (!err.trim() || !listProc.current)
                    return;
                root.setRepoError(listProc.forRepo, root.errorFor(err));
            }
        }
    }

    Process {
        id: checksProc

        property string forRepo
        property string forMode
        readonly property bool current: forRepo !== "" && root.repos.includes(forRepo) && forMode === root.mode

        onExited: root.advanceRefresh()

        stdout: StdioCollector {
            onStreamFinished: {
                if (!checksProc.current)
                    return;
                try {
                    root.applyChecks(JSON.parse(text), checksProc.forRepo);
                } catch (e) {
                    root.setRepoError(checksProc.forRepo, "network");
                }
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                const err = text;
                if (!err.trim() || !checksProc.current)
                    return;
                root.setRepoError(checksProc.forRepo, root.errorFor(err));
            }
        }
    }

    Process {
        id: jobsProc

        property string forKey

        onExited: {
            if (root.jobsPending) {
                root.jobsPending = false;
                root.syncJobs();
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                if (jobsProc.forKey !== root.latest?.key || !root.running)
                    return;
                try {
                    root.applyJobs(JSON.parse(text).jobs ?? []);
                } catch (e) {
                    // Keep whatever step was last known
                }
            }
        }
    }

    Timer {
        running: root.enabled && root.repos.length > 0
        repeat: true
        interval: root.anyRunning ? 10000 : 60000
        onTriggered: root.refresh()
    }

    Timer {
        id: flashTimer

        onTriggered: {
            const now = Date.now();
            root.notices = root.notices.filter(n => n.until > now);
            root.scheduleNoticeTimer();
        }
    }

    FileView {
        id: store

        path: `${Paths.state}/builds.json`
        printErrors: false
        onLoaded: {
            try {
                const saved = JSON.parse(text());
                root.placedInBar = saved.placedInBar === true;
                let changed = false;
                let nextRepos = null;
                if (Array.isArray(saved.repos))
                    nextRepos = root.normalizeRepos(saved.repos);
                else if (typeof saved.repo === "string")
                    nextRepos = root.normalizeRepos([saved.repo]);
                if (nextRepos && (nextRepos.length !== root.repos.length || nextRepos.some((r, i) => r !== root.repos[i]))) {
                    root.repos = nextRepos;
                    root.repoStates = {};
                    changed = true;
                }
                if (["auto", "actions", "checks"].includes(saved.mode) && saved.mode !== root.mode) {
                    root.mode = saved.mode;
                    root.repoStates = {};
                    root.notices = [];
                    changed = true;
                }
                if (changed) {
                    root.refreshQueue = [];
                    root.refreshPending = false;
                    root.refresh();
                }
            } catch (e) {
                // Nothing saved: no repositories yet
            }
            root.storeRead = true;
            root.placeInBar();
        }
        // No file yet, which is as good as an empty one
        onLoadFailed: {
            root.storeRead = true;
            root.placeInBar();
        }
    }

    IpcHandler {
        function refresh(): void {
            root.refresh();
        }

        function setRepo(repo: string): void {
            root.setRepo(repo);
        }

        function addRepo(repo: string): void {
            root.addRepo(repo);
        }

        function removeRepo(repo: string): void {
            root.removeRepo(repo);
        }

        function getRepo(): string {
            return root.repo;
        }

        function getRepos(): string {
            return root.repos.join(", ");
        }

        function setMode(mode: string): void {
            root.setMode(mode);
        }

        function dismiss(): void {
            root.dismiss();
        }

        target: "builds"
    }
}
