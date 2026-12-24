# shellcheck shell=bash
#
# build-env.sh — where this shell installs to, and how to keep the build agreeing
# with that. Sourced by rebuild.sh, update.sh and shell-update.sh; not executable.
#
# Quickshell only finds the shell under $XDG_CONFIG_DIRS, which is /etc/xdg on a
# default system, and Qt only finds the plugins under /usr/lib/qt6/qml. Both of
# those paths come from configuring the build with CMAKE_INSTALL_PREFIX=/.
#
# A plain `cmake -B build` defaults the prefix to /usr/local instead. Nothing
# reads /usr/local/etc/xdg/quickshell or /usr/local/lib/qt6/qml, so the install
# step reports success, writes a complete copy of the shell that nothing will
# ever load, and leaves the previously installed build running. The symptom is a
# shell that looks several versions old however many times you reinstall it.
#
# Guarding the configure step on `[[ ! -d build ]]` does not catch that: a build
# directory that already exists with the wrong prefix is reused exactly as it is.
# So the cached prefix gets checked on every run instead of only on first setup.

CAELESTIA_PREFIX=/

# Written into the component manifest that `caelestia -v` reads.
CAELESTIA_DISTRIBUTOR=novae

# What a prefix=/usr/local install leaves behind: inert, but it shadows nothing
# and only confuses the next person to go looking, so rebuild.sh offers to clear
# it out once a correct install is in place.
CAELESTIA_STRAY_DIRS=(
    /usr/local/etc/xdg/quickshell/caelestia
    /usr/local/lib/qt6/qml/Caelestia
    /usr/local/lib/caelestia
    /usr/local/lib64/qt6/qml/Caelestia
    /usr/local/lib64/caelestia
)

# A file installed verbatim from the source tree, used to tell whether the thing
# now on the system is the thing in this checkout. utils/ ships as-is (see the
# install(DIRECTORY) loop in CMakeLists.txt), and this is the file whose absence
# shows up as a desktop missing most of its widgets.
CAELESTIA_SENTINEL=utils/WidgetCatalog.qml

# The prefix build/ is configured for; empty when it is not configured at all.
caelestia_cached_prefix() {
    [[ -f build/CMakeCache.txt ]] || return 0
    sed -n 's/^CMAKE_INSTALL_PREFIX:PATH=//p' build/CMakeCache.txt | head -1
}

# The distributor build/ was configured with; empty when not configured.
caelestia_cached_distributor() {
    [[ -f build/CMakeCache.txt ]] || return 0
    sed -n 's/^DISTRIBUTOR:STRING=//p' build/CMakeCache.txt | head -1
}

# Configures build/ when missing, repoints it when it would install somewhere
# nothing loads, and stays quiet when it is already right. Echoes a line about
# what it did so callers can decide how loudly to report it.
caelestia_configure_build() {
    local cached cached_dist
    cached=$(caelestia_cached_prefix)
    cached_dist=$(caelestia_cached_distributor)

    if [[ -z $cached ]]; then
        echo "configuring build (prefix $CAELESTIA_PREFIX)"
        cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$CAELESTIA_PREFIX" \
            -DDISTRIBUTOR="$CAELESTIA_DISTRIBUTOR"
    elif [[ $cached != "$CAELESTIA_PREFIX" ]]; then
        # Only the prefix is corrected. The build type is left as whoever
        # configured this tree set it, so repairing a prefix does not silently
        # trigger a full rebuild on top of it.
        echo "build was configured for prefix '$cached', which nothing loads; repointing at '$CAELESTIA_PREFIX'"
        cmake -B build -DCMAKE_INSTALL_PREFIX="$CAELESTIA_PREFIX" -DDISTRIBUTOR="$CAELESTIA_DISTRIBUTOR"
    elif [[ -z $cached_dist || $cached_dist == "Unset" || $cached_dist == "unknown" ]]; then
        # A build directory configured before -DDISTRIBUTOR was passed caches
        # the old default, which would keep showing in `caelestia -v`.
        echo "build was configured with distributor '$cached_dist'; setting it to '$CAELESTIA_DISTRIBUTOR'"
        cmake -B build -DDISTRIBUTOR="$CAELESTIA_DISTRIBUTOR"
    fi
}

# Whichever of the stray dirs currently exist, one per line.
caelestia_stray_dirs() {
    local d
    for d in "${CAELESTIA_STRAY_DIRS[@]}"; do
        [[ -e $d ]] && echo "$d"
    done
    return 0
}

# Where a prefix=/ install puts the shell's QML.
caelestia_installed_qsconfdir() {
    echo /etc/xdg/quickshell/caelestia
}

# Whether cmake finds a caelestia-lib to build against, asked the way the build asks it.
caelestia_lib_found() {
    local tmp rc
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/novae-lib.XXXXXX") || return 0
    printf '%s\n' 'cmake_minimum_required(VERSION 3.19)' 'project(probe LANGUAGES CXX)' \
        'find_package(caelestia REQUIRED)' >"$tmp/CMakeLists.txt"
    cmake -S "$tmp" -B "$tmp/build" -G Ninja >/dev/null 2>&1
    rc=$?
    rm -rf "$tmp"
    return $rc
}

CAELESTIA_INSTALL_CMD="curl -fsSL https://raw.githubusercontent.com/novae-dots/dotfiles/main/bootstrap.sh | bash"

# v0.5.0 and older had no caelestia-lib, and their update page's shell-update.sh knows nothing of
# it. That old script is still the one running when it sources this file from the version it has
# just pulled, so this is the only place to step in: the pull is taken back, so the page keeps
# offering the update, and the reason is shown instead of a bare "build failed".
if [[ ${mode:-} == install && -n ${repo:-} ]] && declare -F restore >/dev/null && ! caelestia_lib_found; then
    # only that script's own pull, and only when it brought something
    if [[ $(git -C "$repo" reflog -1 --format=%gs) == "pull --no-rebase --no-edit origin"* ]]; then
        git -C "$repo" reset --quiet --keep 'HEAD@{1}'
    fi
    echo "ERROR:This update needs the installer, once. Run this in a terminal: $CAELESTIA_INSTALL_CMD"
    restore
    exit 4
fi
