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

    list            print what is installed and what is on offer
    refresh         bring the copy of novae-dots/plugins up to date, then list
    install <id>    install a plugin, or update it
    remove <id>     delete a plugin, keeping its settings
    migrate         once: install the plugins that were switched on back when they shipped with
                    the shell, with their settings

Each prints one JSON object on its last line. A failure has an "error" in it and exits 1.
"""

import fcntl
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

HOME = Path.home()
DATA_HOME = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share")
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config") / "caelestia"
STORE = DATA_HOME / "caelestia/plugins"
LOCAL = DATA_HOME / "caelestia/plugins-local"
SETTINGS = CONFIG / "plugins"
MIGRATED = STORE / ".migrated"
REPO_URL = os.environ.get("CAELESTIA_PLUGINS_URL", "https://github.com/novae-dots/plugins.git")

ID_RE = re.compile(r"[a-z][a-z0-9-]{1,31}")
REV_RE = re.compile(r"[0-9a-f]{12}")
REQUIRED = ("name", "icon", "category", "summary", "description")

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


def git(*args: str, binary: bool = False):
    env = os.environ | {"GIT_TERMINAL_PROMPT": "0"}
    try:
        done = subprocess.run(["git", *args], capture_output=True, env=env, timeout=120)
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
                found[folder.name] = entry
    if LOCAL.is_dir():
        for folder in sorted(LOCAL.iterdir()):
            if folder.is_dir() and (entry := read_installed(folder, folder.name, {"rev": "", "local": True})):
                found[folder.name] = entry
    return list(found.values())


def install(plugin_id: str) -> None:
    entry = next((p for p in catalog() if p["id"] == plugin_id), None)
    if entry is None:
        raise PluginError(f"There is no plugin called {plugin_id}")

    home, rev = STORE / plugin_id, entry["rev"]
    home.mkdir(parents=True, exist_ok=True)
    if not (home / rev).is_dir():
        archive = git("-C", str(checkout()), "archive", f"HEAD:plugins/{plugin_id}", binary=True)
        with tempfile.TemporaryDirectory(dir=home, prefix=".new-") as tmp:
            target = Path(tmp) / rev
            with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
                tar.extractall(target, filter="data")
            target.rename(home / rev)

    pointer = home / ".current"
    pointer.write_text(rev + "\n")
    pointer.replace(home / "current")
    for other in home.iterdir():
        if REV_RE.fullmatch(other.name) and other.name != rev:
            shutil.rmtree(other, ignore_errors=True)


def remove(plugin_id: str) -> None:
    if not ID_RE.fullmatch(plugin_id):
        raise PluginError(f"There is no plugin called {plugin_id}")
    if (STORE / plugin_id).is_dir():
        shutil.rmtree(STORE / plugin_id)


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
    single = {"list", "refresh", "migrate"}
    if not args or args[0] not in single | {"install", "remove"} or len(args) != (1 if args[0] in single else 2):
        print(__doc__, file=sys.stderr)
        return 2

    STORE.mkdir(parents=True, exist_ok=True)
    SETTINGS.mkdir(parents=True, exist_ok=True)
    # some of them hold keys to other services
    SETTINGS.chmod(0o700)
    error = ""
    # one at a time, whichever shell or installer asks
    with open(STORE / ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            if args[0] == "refresh":
                fetch()
            elif args[0] == "migrate":
                migrate()
            elif args[0] == "install":
                if not (checkout() / ".git").exists():
                    fetch()
                install(args[1])
            elif args[0] == "remove":
                remove(args[1])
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
        print(json.dumps({"error": error, "installed": installed(), "catalog": offered}))
    return 1 if error else 0


if __name__ == "__main__":
    sys.exit(main())
