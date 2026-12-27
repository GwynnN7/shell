#!/usr/bin/env bash
#
# shell-update.sh - backend for the shell's Update page. Prints machine-readable lines.
#
#   shell-update.sh check   REPO BRANCH
#       Fetches, then prints HEAD:, BRANCH:, DIRTY:, BEHIND:, CURRENT:, LATEST: and up to 15 LOG: lines.
#       CURRENT: and LATEST: are the commit dates of this checkout and of origin/BRANCH, which the
#       Update page shows as the age of this build and of the newest one available.
#       With local changes it also prints DIRTYFILE: per changed file, STASHSAFE:0|1 for whether
#       they would come back cleanly after the update, and RISKFILE: for each one that would not.
#       BEHIND: and LOG: count the lib's and the cli's commits too, and WARN: says when one of those
#       has an update that install would leave out.
#   shell-update.sh branches REPO
#       Prints the branches available on origin, one BRANCH: line each, for the update page's picker.
#   shell-update.sh install REPO BRANCH [no|stash|overwrite]
#       Pulls BRANCH from origin, rebuilds, and installs with pkexec. Prints STEP:, WARN:, ERROR:
#       and DONE. With local changes present: 'no' refuses, 'stash' puts them back afterwards, and
#       'overwrite' leaves them in the stash so the update wins. Nothing is ever discarded.
#       The lib and the cli are updated along with it, unless their checkout is on another branch or
#       has changes of its own.
#   shell-update.sh rebuild REPO
#       Builds and installs the checkouts of the shell, the lib and the cli as they are, local changes
#       included, without pulling. Prints the same lines as install.
#
# Everything is built before anything is installed, so a build that fails leaves what is installed
# alone, and it all goes in under one password.
#
# The shell restarts itself after DONE; this script never does.

set -uo pipefail

mode="${1:-}"
repo="${2:-}"
branch="${3:-main}"
stash="${4:-no}"

if [[ -z "$mode" || -z "$repo" || ! -d "$repo/.git" ]]; then
    echo "ERROR:not a git checkout: $repo"
    exit 1
fi
cd "$repo" || exit 1
repo=$PWD

dirty() { [[ -n "$(git status --porcelain)" ]]; }

# libcava is AUR-only, so a soname bump behind its back leaves it unloadable
# and the plugin with it. Nothing here installs AUR packages, so warn before
# the shell restarts into a config that cannot load. See scripts/deps-check.sh.
warn_libcava() {
    if [[ -f "$repo/scripts/deps-check.sh" ]]; then
        # shellcheck source=scripts/deps-check.sh
        source "$repo/scripts/deps-check.sh"
        if caelestia_libcava_stale; then
            echo "WARN:libcava no longer loads ($(caelestia_libcava_missing | paste -sd' ' -)); the shell will not start until it is rebuilt: $(caelestia_libcava_rebuild_hint)"
        fi
    fi
}

# Local changes to put back when something fails; only an update stashes any
restore() { :; }

# -- The lib and the cli --
#
# The shell builds against caelestia-lib and the cli shares it, so the three are kept in step.

installed_ini() { echo "/usr/share/caelestia/components/caelestia-$1.ini"; }
installed_rev() { sed -n 's/^GitRevision=//p' "$(installed_ini "$1")" 2>/dev/null; }

# One from a package is the package manager's to update
packaged() { grep -qs '^Distributor=.*(package:' "$(installed_ini "$1")"; }

# Prints where the checkout of lib or cli is: next to this one, or where install-deps.sh keeps its
# own, which an install from before the rename has under the old name
part_dir() {
    local data="${XDG_DATA_HOME:-$HOME/.local/share}" dir project=caelestia
    [[ "$1" == cli ]] && project=caelestia-cli
    dir="$(dirname "$repo")/$1"
    # any folder can be called lib, and upstream's has the same project name
    if [[ -e "$dir/.git" ]] && grep -qsE "^project\($project[ )]" "$dir/CMakeLists.txt" &&
        git -C "$dir" remote -v 2>/dev/null | grep -q "novae-dots/$1"; then
        echo "$dir"
        return 0
    fi
    for dir in "$data/novae/$1" "$data/cykler-caelestia/$1"; do
        if [[ -e "$dir/.git" ]]; then
            echo "$dir"
            return 0
        fi
    done
    return 1
}

part_dirty() { [[ -n "$(git -C "$1" status --porcelain 2>/dev/null)" ]]; }

# Prints why an update has to leave a checkout alone; fails when it does not
part_held() {
    local on
    on=$(git -C "$1" rev-parse --abbrev-ref HEAD 2>/dev/null)
    if [[ "$on" != main ]]; then
        echo "is on $on, not main"
    elif part_dirty "$1"; then
        echo "has uncommitted changes"
    elif git -C "$1" rev-parse --verify --quiet origin/main >/dev/null &&
        ! git -C "$1" merge-base --is-ancestor HEAD origin/main 2>/dev/null &&
        ! git -C "$1" merge-base --is-ancestor origin/main HEAD 2>/dev/null; then
        echo "has commits of its own"
    else
        return 1
    fi
}

# The commit the installed lib or cli was built from, or the checkout's when it does not know that one
part_base() {
    local rev
    rev=$(installed_rev "$1")
    if [[ -n "$rev" ]] && git -C "$2" cat-file -e "$rev^{commit}" 2>/dev/null; then
        echo "$rev"
    else
        echo HEAD
    fi
}

# Forgets which lib a build directory was configured against, so the next configure looks again.
# Changing the cache also makes that configure happen, which is what records the current commit.
unpin_lib() {
    if [[ -f "$1/CMakeCache.txt" ]]; then
        sed -i 's/^\(caelestia_DIR:[A-Z]*\)=.*/\1=caelestia_DIR-NOTFOUND/' "$1/CMakeCache.txt"
    fi
}

# A new lib is put here for the others to build against, until it is installed. It stays afterwards and
# is built against for as long as the installed one is the same: ninja compiles everything again when
# the lib's folder changes, so going back and forth would make every other update a full build.
staged_lib="${XDG_CACHE_HOME:-$HOME/.cache}/novae/lib-staging"
staged_now=0
pinned_builds=()
logs=
cleanup() {
    local dir
    # nothing else that builds these should find the staged lib, which may be out of date by then
    for dir in "${pinned_builds[@]}"; do unpin_lib "$dir"; done
    # still set when the staged lib never got installed
    [[ "$staged_now" == 0 ]] || rm -rf "$staged_lib"
    [[ -z "$logs" ]] || rm -rf "$logs"
}
trap cleanup EXIT

# Whether the staged lib is any different, to what builds against it, from the installed one. The rest
# of what it installs does not count: the manifest changes with every commit, and only root can read
# the file in sudoers.d
lib_moved() {
    local file target
    while IFS= read -r -d '' file; do
        target=${file#"$1"}
        if [[ -L "$file" ]]; then
            [[ "$(readlink "$file")" == "$(readlink "$target")" ]] || return 0
        else
            cmp -s "$file" "$target" || return 0
        fi
    done < <(find "$1"/usr/include "$1"/usr/lib* \( -type f -o -type l \) -print0)
    return 1
}

fail_build() {
    [[ -f "${2:-}" ]] && tail -n 5 "$2" | sed 's/^/LOG:/'
    echo "ERROR:$1"
    restore
    exit 4
}

build_part() {
    local part=$1 dir=$2 args
    echo "STEP:building the $part"
    args=(-S "$dir" -B "$dir/build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr
        -DDISTRIBUTOR=novae -UVERSION -UGIT_REVISION)
    git -C "$dir" describe --tags --abbrev=0 &>/dev/null || args+=(-DVERSION=0.0.0)
    unpin_lib "$dir/build"
    if ! { cmake "${args[@]}" && cmake --build "$dir/build"; } >"$logs/$part.log" 2>&1; then
        fail_build "the $part failed to build; nothing was installed" "$logs/$part.log"
    fi
}

# Builds the lib and cli checkouts given, where wanted, then the shell, and installs what was built.
#   build_and_install LIB_DIR LIB_WANTED CLI_DIR CLI_WANTED
build_and_install() {
    local lib=$1 lib_wanted=$2 cli=$3 cli_wanted=$4 config use_staged=0
    local installs=()

    if ! logs=$(mktemp -d "${TMPDIR:-/tmp}/novae-build.XXXXXX"); then
        fail_build "could not make a temporary folder"
    fi

    if [[ "$lib_wanted" == 1 ]]; then
        build_part lib "$lib"
        # the last install left this behind as root's
        rm -f "$lib/build/install_manifest.txt"
        staged_now=1
        rm -rf "$staged_lib"
        if ! DESTDIR="$staged_lib" cmake --install "$lib/build" >"$logs/lib.log" 2>&1; then
            fail_build "the lib failed to build; nothing was installed" "$logs/lib.log"
        fi
        installs+=("$lib/build")
    fi

    if [[ -d "$staged_lib" ]]; then
        if ! lib_moved "$staged_lib"; then
            use_staged=1
        elif [[ "$staged_now" == 1 ]]; then
            use_staged=1
            [[ -z "$cli" ]] || cli_wanted=1
        else
            # the lib has been installed some other way since
            rm -rf "$staged_lib"
        fi
    fi
    if [[ "$use_staged" == 1 ]]; then
        config=$(find "$staged_lib" -name caelestiaConfig.cmake -print -quit)
        export caelestia_DIR="${config%/*}"
        pinned_builds=("$repo/build")
        [[ -z "$cli" ]] || pinned_builds+=("$cli/build")
    fi

    if [[ "$cli_wanted" == 1 ]]; then
        build_part cli "$cli"
        installs+=("$cli/build")
    fi

    echo "STEP:building the shell"
    unpin_lib build
    # Checked on every run, not just when build/ is missing. A build directory
    # left over from a plain `cmake -B build` is configured for /usr/local, and
    # reusing it installs a full copy of the shell where nothing loads it, so the
    # update page reports success and the old shell keeps running. See
    # scripts/build-env.sh.
    source "$repo/scripts/build-env.sh"
    if ! configured=$(caelestia_configure_build 2>/dev/null); then
        fail_build "cmake configure failed"
    fi
    if [[ -n $configured ]]; then
        echo "LOG:${configured%%$'\n'*}"
    fi
    if ! { cmake -B build && cmake --build build; } >"$logs/shell.log" 2>&1; then
        fail_build "build failed" "$logs/shell.log"
    fi
    tail -n 3 "$logs/shell.log" | sed 's/^/LOG:/'

    echo "STEP:installing (waiting for your password)"
    # All in the one pkexec, for one password prompt. The shell is pruned too: cmake never deletes, so
    # a file it has dropped would stay installed and could shadow its replacement
    # shellcheck disable=SC2016
    if ! pkexec bash -c '
        set -e
        repo=$1
        shift
        for dir in "$@"; do cmake --install "$dir" >/dev/null; done
        if [ "$#" -gt 0 ]; then ldconfig; fi
        cmake --install "$repo/build" >/dev/null
        bash "$repo/scripts/prune-install.sh" "$repo/build/install_manifest.txt" >/dev/null
    ' bash "$repo" "${installs[@]}" >/dev/null 2>&1; then
        echo "ERROR:install failed or was cancelled"
        restore
        exit 5
    fi
    staged_now=0
}

case "$mode" in
check)
    lib=$(part_dir lib) || lib=
    cli=$(part_dir cli) || cli=
    for dir in "$lib" "$cli"; do
        [[ -n "$dir" ]] && timeout 25 git -C "$dir" fetch origin main >/dev/null 2>&1 &
    done
    if ! timeout 25 git fetch origin "$branch" >/dev/null 2>&1; then
        echo "ERROR:could not reach origin (check your connection)"
        exit 1
    fi
    echo "HEAD:$(git rev-parse --short HEAD)"
    echo "BRANCH:$(git rev-parse --abbrev-ref HEAD)"
    if dirty; then echo "DIRTY:1"; else echo "DIRTY:0"; fi
    behind=$(git rev-list --count "HEAD..origin/$branch" 2>/dev/null || echo 0)
    echo "CURRENT:$(git log -1 --format=%cI HEAD 2>/dev/null)"
    echo "LATEST:$(git log -1 --format=%cI "origin/$branch" 2>/dev/null)"
    git log --format='LOG:%h %s' -15 "HEAD..origin/$branch" 2>/dev/null

    wait
    for part in lib cli; do
        packaged "$part" && continue
        dir=${!part}
        if [[ -z "$dir" ]]; then
            latest=$(timeout 25 git ls-remote "https://github.com/novae-dots/$part.git" refs/heads/main 2>/dev/null | cut -f1)
            if [[ -n "$latest" && "$latest" != "$(installed_rev "$part")" ]]; then
                echo "WARN:The $part has an update, but its checkout was not found next to the shell's, so it is left out"
            fi
            continue
        fi
        base=$(part_base "$part" "$dir")
        missing=$(git -C "$dir" rev-list --count "$base..origin/main" 2>/dev/null || echo 0)
        [[ "$missing" == 0 ]] && continue
        if reason=$(part_held "$dir"); then
            echo "WARN:The $part has an update, but its checkout $reason, so it is left out"
            continue
        fi
        behind=$((behind + missing))
        git -C "$dir" log --format="LOG:%h $part: %s" -5 "$base..origin/main" 2>/dev/null
    done
    echo "BEHIND:$behind"

    # Whether the local changes would survive being stashed over the update and restored. Worth
    # knowing before the update runs rather than after it, which is when the old flow found out.
    if dirty; then
        git status --porcelain | sed 's/^...//' | head -40 | sed 's|^|DIRTYFILE:|'

        safe=1

        # Tracked changes, tested exactly: `git stash create` writes a commit object and leaves the
        # working tree alone, and merge-tree does the same three way merge the restore would, in
        # memory. It prints the resulting tree, then the conflicted paths, then a blank line and
        # some prose about them - so the paths are everything between line one and that blank.
        stash_commit=$(git stash create 2>/dev/null)
        if [[ -n "$stash_commit" ]]; then
            if ! merged=$(git merge-tree --write-tree --name-only "origin/$branch" "$stash_commit" 2>/dev/null); then
                safe=0
                printf '%s\n' "$merged" | awk 'NR == 1 { next } /^$/ { exit } { print }' |
                    head -20 | sed 's|^|RISKFILE:|'
            fi
        fi

        # Untracked files are not part of a stash commit, so they are checked separately: one the
        # update also creates is in the way when the stash goes back
        while IFS= read -r f; do
            [[ -z "$f" ]] && continue
            if git cat-file -e "origin/$branch:$f" 2>/dev/null && ! git cat-file -e "HEAD:$f" 2>/dev/null; then
                safe=0
                echo "RISKFILE:$f"
            fi
        done < <(git ls-files --others --exclude-standard)

        echo "STASHSAFE:$safe"
    fi
    ;;
branches)
    # List the branches on origin, one BRANCH: line each. Ask the remote directly so newly pushed
    # branches show up, and fall back to what the last fetch left behind when it cannot be reached.
    if remotes=$(timeout 25 git ls-remote --heads origin 2>/dev/null) && [[ -n "$remotes" ]]; then
        printf '%s\n' "$remotes" | sed -n 's|.*refs/heads/|BRANCH:|p'
    else
        git branch -r --format='%(refname:short)' 2>/dev/null | sed -n 's|^origin/||p' | grep -vx 'HEAD' | sed 's|^|BRANCH:|' || true
    fi
    ;;
install)
    stashed=0
    # 'overwrite' keeps the changes in the stash instead of putting them back, so the update wins
    # without anything being thrown away
    keep_stashed=0
    restore() {
        if [[ "$stashed" == 1 ]]; then
            if git stash pop >/dev/null 2>&1; then
                echo "STEP:restored your local changes"
            else
                echo "WARN:could not restore your stashed changes automatically; they are in 'git stash list'"
            fi
            stashed=0
        fi
    }

    if dirty; then
        case "$stash" in
        stash) ;;
        overwrite) keep_stashed=1 ;;
        *)
            echo "ERROR:you have uncommitted changes"
            exit 2
            ;;
        esac
        echo "STEP:stashing local changes"
        if ! git stash push -u -m "shell-update" >/dev/null 2>&1; then
            echo "ERROR:could not stash local changes"
            exit 2
        fi
        stashed=1
    fi

    echo "STEP:pulling $branch"
    if ! git pull --no-rebase --no-edit origin "$branch" 2>&1 | sed 's/^/LOG:/'; then
        git merge --abort >/dev/null 2>&1
        echo "ERROR:pull failed (merge conflict or network); nothing was installed"
        restore
        exit 3
    fi
    if [[ "${PIPESTATUS[0]}" != 0 ]]; then
        git merge --abort >/dev/null 2>&1
        echo "ERROR:pull failed (merge conflict or network); nothing was installed"
        restore
        exit 3
    fi

    warn_libcava

    # The lib and the cli come along, each only when what is installed is missing commits
    lib= lib_wanted=0 cli= cli_wanted=0
    for part in lib cli; do
        packaged "$part" && continue
        dir=$(part_dir "$part") || continue
        if reason=$(part_held "$dir"); then
            echo "WARN:the $part was left as it is: its checkout $reason"
            continue
        fi
        if ! timeout 60 git -C "$dir" pull --ff-only --quiet origin main >/dev/null 2>&1; then
            echo "WARN:could not update $dir; keeping the installed $part"
            continue
        fi
        printf -v "$part" %s "$dir"
        base=$(part_base "$part" "$dir")
        if [[ "$base" == HEAD || "$(git -C "$dir" rev-list --count "$base..HEAD")" != 0 ]]; then
            printf -v "${part}_wanted" 1
        fi
    done

    build_and_install "$lib" "$lib_wanted" "$cli" "$cli_wanted"

    if [[ "$keep_stashed" == 1 && "$stashed" == 1 ]]; then
        echo "WARN:your local changes were not put back; they are in 'git stash list' as 'shell-update'"
        stashed=0
    else
        restore
    fi
    echo "DONE"
    ;;
rebuild)
    warn_libcava
    # Whatever is in the checkouts, on any branch. One that is clean and already installed is skipped
    lib= lib_wanted=0 cli= cli_wanted=0
    for part in lib cli; do
        packaged "$part" && continue
        dir=$(part_dir "$part") || continue
        printf -v "$part" %s "$dir"
        if part_dirty "$dir" || [[ "$(git -C "$dir" rev-parse HEAD)" != "$(installed_rev "$part")" ]]; then
            printf -v "${part}_wanted" 1
        fi
    done
    build_and_install "$lib" "$lib_wanted" "$cli" "$cli_wanted"
    echo "DONE"
    ;;
*)
    echo "ERROR:unknown mode '$mode'"
    exit 1
    ;;
esac
