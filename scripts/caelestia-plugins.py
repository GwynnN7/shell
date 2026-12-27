#!/usr/bin/env python3
"""Fetches, installs and removes the shell's plugins (services/Plugins.qml runs it).

Plugins live in novae-dots/plugins, one folder each under plugins/, described by a plugin.json.
Installing one copies that folder, as committed, into the shell's data folder:

    ~/.local/share/caelestia/plugins/<id>/<revision>/     the files
    ~/.local/share/caelestia/plugins/<id>/current         which revision is in use

Every revision has a path of its own because the shell keeps QML it has loaded by path, so an
update in place would go on showing the old one. A plugin being worked on goes in
~/.local/share/caelestia/plugins-local/<id>/ instead (a link is fine) and wins over an installed
one. Settings are in ~/.config/caelestia/plugins/<id>.json and outlive the plugin.

A plugin can also come from anyone's public git repository. Nobody here has read those, so adding one
is in two steps: probe downloads the repository and says what is in it, and add installs one of those
as it was when it was shown. Where it came from is kept beside it in source.json, and it is only ever
updated from there. The repositories are kept in .sources, with nothing checked out.

    list            print what is installed and what is on offer
    refresh         bring the copy of novae-dots/plugins up to date, then list
    install <id>    install a plugin, or update it
    remove <id>     delete a plugin, keeping its settings
    probe <url>     download a repository and list the plugins in it, as "found"
    add <id> <url> <commit>
                    install a plugin probe found, if the repository is still at that commit
    migrate         once: install the plugins that were switched on back when they shipped with
                    the shell, with their settings

Each prints one JSON object on its last line. A failure has an "error" in it and exits 1.
"""

import fcntl
import hashlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HOME = Path.home()
DATA_HOME = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share")
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config") / "caelestia"
STORE = DATA_HOME / "caelestia/plugins"
LOCAL = DATA_HOME / "caelestia/plugins-local"
SETTINGS = CONFIG / "plugins"
MIGRATED = STORE / ".migrated"
SOURCES = STORE / ".sources"
REPO_URL = os.environ.get("CAELESTIA_PLUGINS_URL", "https://github.com/novae-dots/plugins.git")

ID_RE = re.compile(r"[a-z][a-z0-9-]{1,31}")
REV_RE = re.compile(r"[0-9a-f]{12}")
REQUIRED = ("name", "icon", "category", "summary", "description")
OPTIONAL = ("author", "tint", "usage", "service", "settings")

# https only, and nothing in it git could take for an option, a helper to run or a password
URL_RE = re.compile(r"https://[a-z0-9][a-z0-9.-]*(:[0-9]{1,5})?(/[A-Za-z0-9_~][A-Za-z0-9._~-]*)+")
COMMIT_RE = re.compile(r"[0-9a-f]{40,64}")
# Where a repository can keep its plugins: as the repository itself, a folder each, or as ours does
MANIFEST_RE = re.compile(r"(?:(?:plugins/)?[^/]+/)?plugin\.json")
LATEST = "refs/novae/latest"
MAX_SIZE = 64 * 1024 * 1024
MAX_FOUND = 50

# The plugins that used to ship with the shell, by the name their settings had in shell.json
FORMER = {"snow": "snow", "lights": "lights", "dragselect": "dragSelect", "supergfxctl": "supergfxctl"}
# ...and the ones that were on when what they put on the system was there
FORMER_FILES = {
    "scheduling": ["/etc/ananicy.d/99-novae.rules", "/etc/ananicy.d/99-cykler-caelestia.rules"],
    "wormhole": [str(HOME / ".local/bin/wormhole")],
    "loginscreen": [
        "/usr/share/sddm/themes/novae/Main.qml",
        "/usr/share/sddm/themes/cykler-caelestia/Main.qml",
    ],
}


class PluginError(Exception):
    pass


def checkout() -> Path:
    """The same copy of the repo the dotfiles installer and the login screen use."""
    new, old = DATA_HOME / "novae/plugins", DATA_HOME / "cykler-caelestia/plugins"
    return old if not (new / ".git").exists() and (old / ".git").exists() else new


def git(*args: str, binary: bool = False, extra_env: dict | None = None, timeout: int = 120):
    env = os.environ | {"GIT_TERMINAL_PROMPT": "0"} | (extra_env or {})
    try:
        done = subprocess.run(["git", *args], capture_output=True, env=env, timeout=timeout)
    except FileNotFoundError:
        raise PluginError("git is needed to fetch plugins") from None
    except subprocess.TimeoutExpired:
        raise PluginError("Fetching the plugins took too long") from None
    if done.returncode:
        raise PluginError(done.stderr.decode(errors="replace").strip() or f"git {args[0]} failed")
    return done.stdout if binary else done.stdout.decode().strip()


def fetch() -> None:
    repo = checkout()
    if (repo / ".git").exists():
        git("-C", str(repo), "pull", "--ff-only", "--quiet")
    else:
        repo.parent.mkdir(parents=True, exist_ok=True)
        git("clone", "--depth", "1", "--quiet", REPO_URL, str(repo))


def inside(name: object) -> bool:
    """Whether a file a manifest names stays in the plugin's own folder."""
    return isinstance(name, str) and bool(name) and not name.startswith("/") and ".." not in Path(name).parts


def parse_manifest(text: str, plugin_id: str) -> dict:
    try:
        data = json.loads(text)
    except ValueError as e:
        raise PluginError(f"{plugin_id}: plugin.json is not valid JSON ({e})") from None
    if not isinstance(data, dict):
        raise PluginError(f"{plugin_id}: plugin.json is not an object")
    if data.get("id") != plugin_id or not ID_RE.fullmatch(plugin_id):
        raise PluginError(f"{plugin_id}: the id in plugin.json has to match the folder's name")
    if type(data.get("api")) is not int:
        raise PluginError(f"{plugin_id}: plugin.json needs a whole number for api")
    for key in REQUIRED:
        if not isinstance(data.get(key), str) or not data[key]:
            raise PluginError(f"{plugin_id}: plugin.json is missing {key}")
    # the pages count on these, and one bad plugin would take all of them down with it
    for key in OPTIONAL:
        if key in data and not isinstance(data[key], str):
            raise PluginError(f"{plugin_id}: {key} in plugin.json is not text")
    features = data.get("features", [])
    if not isinstance(features, list) or not all(isinstance(f, str) for f in features):
        raise PluginError(f"{plugin_id}: features in plugin.json is not a list of texts")
    provides = data.setdefault("provides", {})
    if not isinstance(provides, dict):
        raise PluginError(f"{plugin_id}: provides is not an object")
    files = [*provides.values(), *(data[k] for k in ("service", "settings") if k in data)]
    if not all(inside(f) for f in files):
        raise PluginError(f"{plugin_id}: plugin.json names a file outside the plugin")
    return data


def catalog() -> list[dict]:
    """What the fetched copy of the repo offers, as committed rather than as on disk."""
    repo = str(checkout())
    if not (Path(repo) / ".git").exists():
        return []
    found = []
    for line in git("-C", repo, "ls-tree", "HEAD", "plugins/").splitlines():
        meta, path = line.split("\t", 1)
        _, kind, rev = meta.split()
        plugin_id = path.rsplit("/", 1)[-1]
        if kind != "tree" or not ID_RE.fullmatch(plugin_id):
            continue
        try:
            text = git("-C", repo, "show", f"HEAD:{path}/plugin.json")
            found.append(parse_manifest(text, plugin_id) | {"rev": rev[:12]})
        except PluginError as e:
            print(f"skipping {e}", file=sys.stderr)
    return found


def clean_url(text: str) -> str:
    """A repository's address as it is kept, whichever way it was typed."""
    url = text.strip()
    if "://" not in url:
        url = f"https://{url}"
    scheme, rest = url.split("://", 1)
    host, slash, path = rest.partition("/")
    url = f"{scheme.lower()}://{host.lower()}{slash}{path}".rstrip("/").removesuffix(".git")
    if not URL_RE.fullmatch(url):
        raise PluginError("That is not the address of a repository. It has to look like https://github.com/name/repository")
    if re.search(r"/(-/)?(tree|blob|src/(branch|commit))/", url):
        raise PluginError("Use the address of the repository itself, not of a folder in it")
    return url


def source_repo(url: str) -> Path:
    return SOURCES / hashlib.sha256(url.encode()).hexdigest()[:16]


def fetch_source(url: str) -> Path:
    """Downloads the newest commit of someone's repository, without checking any of it out."""
    repo = source_repo(url)
    if not (repo / "HEAD").exists():
        SOURCES.mkdir(parents=True, exist_ok=True)
        git("init", "--bare", "--quiet", str(repo))
    # None of the user's own git settings: they can turn the address into another one, or sign in
    env = {"GIT_CONFIG_GLOBAL": os.devnull, "GIT_ASKPASS": "true", "SSH_ASKPASS": "true"}
    only_https = ("-c", "protocol.allow=never", "-c", "protocol.https.allow=always", "-c", "credential.helper=")
    try:
        git("-C", str(repo), *only_https, "fetch", "--quiet", "--depth", "1", "--no-tags",
            "--no-recurse-submodules", "--no-write-fetch-head", url, f"+HEAD:{LATEST}", extra_env=env, timeout=60)
    except PluginError as e:
        raise PluginError(f"Could not download {url}. Is it a public repository?\n{e}") from None
    return repo


def source_commit(repo: Path) -> str:
    try:
        return git("-C", str(repo), "rev-parse", "--verify", "--quiet", f"{LATEST}^{{commit}}")
    except PluginError:
        return ""


def tree_of(repo: Path, path: str) -> str:
    return git("-C", str(repo), "rev-parse", "--verify", f"{LATEST}:{path}")


def source_plugins(url: str, repo: Path) -> list[dict]:
    """The plugins in someone's repository, with what it takes to install each."""
    commit, found = source_commit(repo), {}
    listing = git("-C", str(repo), "ls-tree", "-r", "-z", "--name-only", LATEST).split("\0")
    manifests = [name for name in listing if MANIFEST_RE.fullmatch(name) and not name.startswith("template/")]
    if "plugin.json" in manifests:
        manifests = ["plugin.json"]
    errors = []
    for name in manifests[:MAX_FOUND]:
        path = name.removesuffix("plugin.json").rstrip("/")
        try:
            text = git("-C", str(repo), "show", f"{LATEST}:{name}")
            try:
                plugin_id = json.loads(text).get("id")
            except (ValueError, AttributeError):
                plugin_id = None
            entry = parse_manifest(text, plugin_id if isinstance(plugin_id, str) else path or "plugin.json")
            found.setdefault(entry["id"], entry | {
                "rev": tree_of(repo, path)[:12],
                "source": {"url": url, "path": path, "commit": commit},
            })
        except PluginError as e:
            errors.append(str(e))
    if not found:
        raise PluginError(errors[0] if errors else "There is no plugin in that repository: it has no plugin.json")
    return list(found.values())


def probe(text: str) -> list[dict]:
    url = clean_url(text)
    if url.lower() == REPO_URL.rstrip("/").removesuffix(".git").lower():
        raise PluginError("Those are the plugins already listed here")
    # the names already taken have to be known, so nobody's plugin can pass for one of them
    if not (checkout() / ".git").exists():
        fetch()
    found = source_plugins(url, fetch_source(url))
    have = {p["id"]: p for p in installed()}
    ours = {p["id"] for p in catalog()}
    for entry in found:
        mine = have.get(entry["id"])
        entry["taken"] = "store" if entry["id"] in ours else "" if mine is None else \
            "same" if (mine.get("source") or {}).get("url") == url else "installed"
    return found


def add(plugin_id: str, text: str, commit: str) -> None:
    url = clean_url(text)
    if not COMMIT_RE.fullmatch(commit):
        raise PluginError("That is not a commit")
    if any(p["id"] == plugin_id for p in catalog()):
        raise PluginError(f"{plugin_id} is the name of a plugin in the store")
    if any(p["id"] == plugin_id for p in installed()):
        raise PluginError(f"A plugin called {plugin_id} is already installed. Remove it first")
    repo = source_repo(url)
    if source_commit(repo) != commit:
        repo = fetch_source(url)
        if source_commit(repo) != commit:
            raise PluginError("The repository has changed since it was looked at. Check it again")
    entry = next((p for p in source_plugins(url, repo) if p["id"] == plugin_id), None)
    if entry is None:
        raise PluginError(f"There is no plugin called {plugin_id} in {url}")

    home = STORE / plugin_id
    # anything there is left from an install that never finished
    shutil.rmtree(home, ignore_errors=True)
    try:
        place(repo, LATEST, entry["source"]["path"], plugin_id, entry["rev"], entry["source"])
    except BaseException:
        shutil.rmtree(home, ignore_errors=True)
        raise
    drop_sources()


def drop_sources() -> None:
    """Deletes the downloaded repositories nothing installed came from."""
    used = {source_repo(p["source"]["url"]) for p in installed() if p.get("source")}
    if SOURCES.is_dir():
        for repo in SOURCES.iterdir():
            if repo not in used:
                shutil.rmtree(repo, ignore_errors=True)


def refresh_sources() -> None:
    """Looks for new versions of what came from elsewhere. One being gone is no reason to stop."""

    def one(url: str) -> None:
        try:
            fetch_source(url)
        except PluginError as e:
            print(e, file=sys.stderr)

    with ThreadPoolExecutor(4) as pool:
        list(pool.map(one, sorted({p["source"]["url"] for p in installed() if p.get("source")})))


def read_source(home: Path) -> dict | None:
    """Where a plugin came from, or None for one of ours."""
    try:
        data = json.loads((home / "source.json").read_text())
        return {"url": clean_url(data["url"]), "path": str(data["path"]), "commit": str(data["commit"])}
    except FileNotFoundError:
        return None
    except (OSError, ValueError, KeyError, TypeError, PluginError):
        # still not one of ours, but there is nowhere to update it from
        return {"url": "", "path": "", "commit": ""}


def latest_rev(source: dict) -> str:
    """The newest version there is of a plugin from elsewhere, as last downloaded, or ""."""
    try:
        return tree_of(source_repo(source["url"]), source["path"])[:12]
    except PluginError:
        return ""


def read_installed(folder: Path, plugin_id: str, extra: dict) -> dict | None:
    try:
        manifest = parse_manifest((folder / "plugin.json").read_text(), plugin_id)
    except (OSError, PluginError) as e:
        print(f"skipping {e}", file=sys.stderr)
        return None
    return manifest | {"dir": str(folder)} | extra


def installed() -> list[dict]:
    found = {}
    if STORE.is_dir():
        for folder in sorted(STORE.iterdir()):
            try:
                rev = (folder / "current").read_text().strip()
            except OSError:
                continue
            if REV_RE.fullmatch(rev) and (entry := read_installed(folder / rev, folder.name, {"rev": rev, "local": False})):
                if source := read_source(folder):
                    entry |= {"source": source, "latest": latest_rev(source)}
                found[folder.name] = entry
    if LOCAL.is_dir():
        for folder in sorted(LOCAL.iterdir()):
            if folder.is_dir() and (entry := read_installed(folder, folder.name, {"rev": "", "local": True})):
                found[folder.name] = entry
    return list(found.values())


def install(plugin_id: str) -> None:
    mine = next((p for p in installed() if p["id"] == plugin_id and p.get("source")), None)
    if mine:
        update_from_source(plugin_id, mine["source"])
        return
    entry = next((p for p in catalog() if p["id"] == plugin_id), None)
    if entry is None:
        raise PluginError(f"There is no plugin called {plugin_id}")
    place(checkout(), "HEAD", f"plugins/{plugin_id}", plugin_id, entry["rev"])


def update_from_source(plugin_id: str, source: dict) -> None:
    if not source["url"]:
        raise PluginError("Where it came from is not known any more. Remove it and add it again")
    repo = source_repo(source["url"])
    if not source_commit(repo):
        repo = fetch_source(source["url"])
    # by the folder it was in, so another plugin there cannot take its place
    entry = next((p for p in source_plugins(source["url"], repo)
                  if p["id"] == plugin_id and p["source"]["path"] == source["path"]), None)
    if entry is None:
        raise PluginError(f"{plugin_id} is not in {source['url']} any more")
    place(repo, LATEST, source["path"], plugin_id, entry["rev"], entry["source"])


def place(repo: Path, ref: str, path: str, plugin_id: str, rev: str, source: dict | None = None) -> None:
    """Copies a plugin out of a repository and makes that the version in use."""
    treeish = f"{ref}:{path}"
    sizes = git("-C", str(repo), "ls-tree", "-r", "-l", "-z", treeish).split("\0")
    if sum(int(size) for line in sizes if line and (size := line.split("\t", 1)[0].split()[3]).isdigit()) > MAX_SIZE:
        raise PluginError(f"{plugin_id} is too big to be a plugin")

    home = STORE / plugin_id
    home.mkdir(parents=True, exist_ok=True)
    if not (home / rev).is_dir():
        archive = git("-C", str(repo), "archive", treeish, binary=True)
        with tempfile.TemporaryDirectory(dir=home, prefix=".new-") as tmp:
            target = Path(tmp) / rev
            with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
                tar.extractall(target, filter="data")
            target.rename(home / rev)

    if source:
        write(home / "source.json", json.dumps(source, indent=4) + "\n")
    write(home / "current", rev + "\n")
    for other in home.iterdir():
        if REV_RE.fullmatch(other.name) and other.name != rev:
            shutil.rmtree(other, ignore_errors=True)


def write(path: Path, text: str) -> None:
    new = path.with_name(f".{path.name}")
    new.write_text(text)
    new.replace(path)


def remove(plugin_id: str) -> None:
    if not ID_RE.fullmatch(plugin_id):
        raise PluginError(f"There is no plugin called {plugin_id}")
    if (STORE / plugin_id).is_dir():
        shutil.rmtree(STORE / plugin_id)
    drop_sources()


def first_move(config: dict) -> list[str]:
    """Snow, lights, drag select, GPU modes, the priority fix, Wormhole and the login screen."""
    wanted = [i for i, paths in FORMER_FILES.items() if any(os.path.exists(p) for p in paths)]
    for plugin_id, key in FORMER.items():
        settings = section(config, "plugins", key)
        if settings.pop("enabled", False) is True:
            wanted.append(plugin_id)
        keep_settings(plugin_id, settings)
    return wanted


def second_move(config: dict) -> list[str]:
    """The scanner, the webcam mirror, the build watcher and the AI."""
    wanted = []

    scanner = section(config, "plugins", "qrScan")
    if scanner.pop("enabled", False) is True:
        wanted.append("qrscan")
    if "action" in scanner:
        keep_settings("qrscan", {"action": "open" if str(scanner["action"]).lower() == "open" else "copy"})

    webcam = section(config, "plugins", "webcam")
    if webcam.pop("enabled", False) is True:
        wanted.append("webcam")
    keep_settings("webcam", webcam)

    # which repositories it follows are in the state folder, where they were
    if section(config, "plugins", "builds").get("enabled") is True:
        wanted.append("builds")

    launcher, sidebar = section(config, "launcher"), section(config, "sidebar")
    names = {"aiProvider": "provider", "aiApiKey": "apiKey", "aiBaseUrl": "baseUrl", "aiModel": "model"}
    settings = {new: launcher[old] for old, new in names.items() if isinstance(launcher.get(old), str)}
    search, chat = launcher.get("enableAiSearch") is True, sidebar.get("aiChat") is True
    if search or chat:
        wanted.append("ai")
        settings |= {"search": search, "chat": chat}
    keep_settings("ai", settings)
    return wanted


def third_move(config: dict) -> list[str]:
    """Screen time, the equalizer, the phone and the music player, which was the last of them."""
    wanted = []

    tracker = section(config, "general", "screenTime")
    if tracker.pop("enabled", False) is True:
        wanted.append("screentime")
    keep_settings("screentime", tracker)

    services = section(config, "services")
    if services.get("equalizer") is True:
        wanted.append("equalizer")
    if str(services.get("equalizerBackend", "")).lower() == "easyeffects":
        keep_settings("equalizer", {"easyEffects": True})

    cards = section(config, "utilities", "cards")
    if cards.get("phoneShare") is True:
        wanted.append("phone")
    if "phoneShareAutoHide" in cards:
        keep_settings("phone", {"autoHide": cards["phoneShareAutoHide"] is True})

    # on unless it was switched off, but only for someone who already had the shell: one with no
    # settings yet starts with no plugins at all
    if config and section(config, "sidebar").get("music") is not False:
        wanted.append("music")
    return wanted


# What left the shell each time, in order. The marker says how many of these have been done, and an
# empty one is from when there was only the first
MOVES = (first_move, second_move, third_move)


def section(config: dict, *path: str) -> dict:
    for key in path:
        config = config.get(key) if isinstance(config, dict) else None
    return dict(config) if isinstance(config, dict) else {}


def keep_settings(plugin_id: str, settings: dict) -> None:
    target = SETTINGS / f"{plugin_id}.json"
    if settings and not target.exists():
        target.write_text(json.dumps(settings, indent=4) + "\n")


def migrate() -> None:
    try:
        done = int(MIGRATED.read_text().strip() or 1)
    except FileNotFoundError:
        done = 0
    except ValueError:
        done = len(MOVES)
    if done >= len(MOVES):
        return
    try:
        config = json.loads((CONFIG / "shell.json").read_text())
    except FileNotFoundError:
        config = {}
    except (OSError, ValueError) as e:
        # not marked as done: it is tried again once the file can be read
        raise PluginError(f"Could not read shell.json: {e}") from None

    wanted = [plugin_id for move in MOVES[done:] for plugin_id in move(config)]
    have = {p["id"] for p in installed()}
    wanted = [i for i in wanted if i not in have]
    if wanted:
        fetch()
        for plugin_id in wanted:
            install(plugin_id)
    MIGRATED.write_text(f"{len(MOVES)}\n")


def main() -> int:
    args = sys.argv[1:]
    wants = {"list": 1, "refresh": 1, "migrate": 1, "install": 2, "remove": 2, "probe": 2, "add": 4}
    if not args or wants.get(args[0]) != len(args):
        print(__doc__, file=sys.stderr)
        return 2

    STORE.mkdir(parents=True, exist_ok=True)
    SETTINGS.mkdir(parents=True, exist_ok=True)
    # some of them hold keys to other services
    SETTINGS.chmod(0o700)
    error, found = "", []
    # one at a time, whichever shell or installer asks
    with open(STORE / ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            if args[0] == "refresh":
                refresh_sources()
                fetch()
            elif args[0] == "migrate":
                migrate()
            elif args[0] == "install":
                if not (checkout() / ".git").exists():
                    fetch()
                install(args[1])
            elif args[0] == "remove":
                remove(args[1])
            elif args[0] == "probe":
                found = probe(args[1])
            elif args[0] == "add":
                add(*args[1:])
        except (PluginError, OSError, tarfile.TarError) as e:
            error = str(e) or type(e).__name__
            # nothing left behind by an install that did not get as far as a file
            for folder in STORE.iterdir():
                if folder.is_dir() and not any(folder.iterdir()):
                    folder.rmdir()

        try:
            offered = catalog()
        except PluginError as e:
            offered, error = [], error or str(e)
        print(json.dumps({"error": error, "installed": installed(), "catalog": offered, "found": found}))
    return 1 if error else 0


if __name__ == "__main__":
    sys.exit(main())
