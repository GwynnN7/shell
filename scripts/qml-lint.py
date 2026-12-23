#!/usr/bin/env python3
"""Lints the QML files changed since a commit, and fails on what the change added.

    scripts/qml-lint.py <base commit>

lexim finds plenty in files written before it was used here, so a changed file is linted as it was
and as it is, and only findings it did not have before count. A new file has to be clean.

Both copies are started for a moment without a display first: that is what makes Quickshell write
the .qmlls.ini lexim finds the shell's own modules through. The Caelestia modules have to be built and
on QML2_IMPORT_PATH. Meant for CI (.github/workflows/lint.yml), which has all of that.
"""

import os
import re
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

FINDING = re.compile(r"^(?P<file>[^:]+\.qml):(?P<line>\d+):\d+: (?P<text>.*\[(?P<rule>[\w-]+/[\w-]+)\])$")


def git(*args: str) -> str:
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def changed(base: str) -> dict[str, str | None]:
    """Each changed QML file, with the path it had in the base commit."""
    files = {}
    for line in git("diff", "--name-status", "-M", "--diff-filter=d", base, "HEAD", "--", "*.qml").splitlines():
        status, *paths = line.split("\t")
        files[paths[-1]] = None if status == "A" else paths[0]
    return files


def lint(root: Path, files: list[str]) -> list[tuple[str, int, str]]:
    if not files:
        return []
    ini = root / ".qmlls.ini"
    ini.unlink(missing_ok=True)
    ini.touch()
    env = {**os.environ, "QT_QPA_PLATFORM": "offscreen"}
    try:
        subprocess.run(["qs", "-p", str(root)], env=env, timeout=5, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        pass
    if not ini.exists() or "buildDir=" not in ini.read_text():
        sys.exit("::error::Quickshell did not write the paths lexim needs")

    done = subprocess.run(["lexim", "check", *files], cwd=root, capture_output=True, text=True)
    if done.returncode not in (0, 1):
        sys.exit(f"::error::lexim could not finish\n{done.stdout}{done.stderr}")
    found = []
    for line in done.stdout.splitlines():
        match = FINDING.match(line)
        # Notes about imports are not findings about the file
        if match and not match["text"].startswith("info:"):
            found.append((match["file"], int(match["line"]), match["text"]))
    if done.returncode == 1 and not found and " info: " not in done.stdout:
        sys.exit(f"::error::lexim failed without saying where\n{done.stdout}{done.stderr}")
    return found


def main() -> int:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    base = git("rev-parse", "--verify", f"{sys.argv[1]}^{{commit}}").strip()
    files = changed(base)
    if not files:
        print("No changed QML files to lint.")
        return 0

    before = Counter()
    with tempfile.TemporaryDirectory() as temp:
        old = Path(temp) / "base"
        git("worktree", "add", "--detach", str(old), base)
        try:
            for file, _, text in lint(old, sorted({f for f in files.values() if f})):
                before[file, plain(text)] += 1
        finally:
            git("worktree", "remove", "--force", str(old))

    added = 0
    for file, line, text in lint(Path.cwd(), sorted(files)):
        key = files[file], plain(text)
        if before[key] > 0:
            before[key] -= 1
            continue
        added += 1
        print(f"{file}:{line}: {text}")
        print(f"::error file={file},line={line}::{text}")

    print(f"{len(files)} changed file(s), {added} new finding(s)")
    return int(added > 0)


def plain(text: str) -> str:
    """A finding without what differs between two runs: line numbers, and lexim's temporary files."""
    return re.sub(r"\(seen at line \d+\)|\(component in \S+\)", "", text)


if __name__ == "__main__":
    sys.exit(main())
