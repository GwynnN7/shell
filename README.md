<h1 align=center>novae</h1>

<div align=center>

A personal fork of [caelestia-dots/shell](https://github.com/caelestia-dots/shell) with the features we wanted on top of it.

https://github.com/user-attachments/assets/a543c908-1c9d-4865-ad33-d37f58b649b1

**[▶ Watch the full showcase](https://cykler.dev/projects/caelestia)**

![GitHub last commit](https://img.shields.io/github/last-commit/novae-dots/shell?style=flat-square&labelColor=101418&color=9ccbfb)
![GitHub release](https://img.shields.io/github/v/release/novae-dots/shell?style=flat-square&labelColor=101418&color=9ccbfb)
![GitHub issues](https://img.shields.io/github/issues/novae-dots/shell?style=flat-square&labelColor=101418&color=9ccbfb)
![GitHub repo size](https://img.shields.io/github/repo-size/novae-dots/shell?style=flat-square&labelColor=101418&color=9ccbfb)
![GitHub license](https://img.shields.io/github/license/novae-dots/shell?style=flat-square&labelColor=101418&color=9ccbfb)
[![Discord](https://img.shields.io/discord/1226845772159651880?style=flat-square&labelColor=101418&color=9ccbfb&logo=discord&logoColor=white&label=discord)](https://discord.gg/vYSmgeASsm)

</div>

> [!WARNING]
> **Optimised for our systems first.** The fork is built and tested around our own setups, but
> it should work on most other systems. If you run into an error, please open an
> [issue](https://github.com/novae-dots/shell/issues).

<details open>
<summary><h2>Showcase</h2></summary>

<table>
  <tr>
    <td width="25%"><a href="docs/screenshots/desktop-widgets.webp"><img src="docs/screenshots/desktop-widgets.webp" alt="Desktop widgets"></a></td>
    <td width="25%"><a href="docs/screenshots/media-equalizer.webp"><img src="docs/screenshots/media-equalizer.webp" alt="Music and equalizer"></a></td>
    <td width="25%"><a href="docs/screenshots/overview.webp"><img src="docs/screenshots/overview.webp" alt="Window overview"></a></td>
    <td width="25%"><a href="docs/screenshots/launcher-ai.webp"><img src="docs/screenshots/launcher-ai.webp" alt="Launcher AI"></a></td>
  </tr>
  <tr>
    <td width="25%"><a href="docs/screenshots/sidebar-todo.webp"><img src="docs/screenshots/sidebar-todo.webp" alt="Sidebar to-do and utilities"></a></td>
    <td width="25%"><a href="docs/screenshots/settings-audio.webp"><img src="docs/screenshots/settings-audio.webp" alt="Settings and audio"></a></td>
    <td width="25%"><a href="docs/screenshots/updates-phone.webp"><img src="docs/screenshots/updates-phone.webp" alt="Updates and phone"></a></td>
    <td width="25%"><a href="docs/screenshots/dev-workspace.webp"><img src="docs/screenshots/dev-workspace.webp" alt="Development workspace"></a></td>
  </tr>
</table>

</details>

<details>
<summary><h2>Features added in this fork</h2></summary>

Our own work on top of upstream, plus upstream work we've pulled in and built on. The main features
are grouped by area below.

### Lock screen & login

| Feature | What it does | Where | Demo |
|---|---|---|---|
| **Lock screen editor** | Build your own lock screen: drag, resize and restyle any element, or start from 37 presets | *Nexus → Lock screen* | [▶](https://cykler.dev/caelestia/demos/lock-screen) |
| **SDDM login theme** | A login screen in the shell's colours, with Wi-Fi, battery and a power menu | [plugins](https://github.com/novae-dots/plugins) | [▶](https://cykler.dev/caelestia/demos/login-screen) |
| **Polkit agent** | Password prompts for privileged actions in the shell instead of the GNOME dialog | *Whole session* | [▶](https://cykler.dev/caelestia/demos/polkit) |

### Desktop & widgets

| Feature | What it does | Where | Demo |
|---|---|---|---|
| **Desk editor** | Zoomed-out editing of the desktop: drag widgets in, resize them from any corner, and open a panel's settings from its page | Right-click the desktop, or hold a widget | [▶](https://cykler.dev/caelestia/demos/desk-editor) |
| **Desktop widgets** | Over 30 widget cards in four surface styles, arranged by dragging, plus app shortcuts | *Nexus → Panels → Desktop* | [▶](https://cykler.dev/caelestia/demos/desktop) |
| **Desktop lyrics** | Synced lyrics on the wallpaper, the sung word lit and each line scrolling as it plays | *Nexus → Panels → Wallpaper* | [▶](https://cykler.dev/caelestia/demos/desktop-lyrics) |
| **Drop shelf** | A shelf for files: drag them in from any window and back out where you want them | Notch / desktop widgets | [▶](https://cykler.dev/caelestia/demos/drop-shelf) |
| **Live wallpapers** | Video wallpapers with play, pause and speed, a matching login frame, and a pause while nothing can see them | *Nexus → Wallpaper & style* | [▶](https://cykler.dev/caelestia/demos/live-wallpapers) |
| **Per-screen wallpapers** | Give each monitor its own wallpaper, picked from the launcher or the wallpaper page | *Nexus → Wallpaper & style* | - |
| **GitHub build watcher** | A repository's GitHub Actions or website build: the step it is on and whether it passed, in the notch, or in the taskbar when the notch is hidden, and as a desktop widget | *Nexus → Plugins → GitHub build watcher* | [▶](https://cykler.dev/caelestia/demos/website-builds) |
| **Calendar events** | Your GNOME Calendar events on the dashboard, desktop widgets and lock screen | *Nexus → Panels → Dashboard* | [▶](https://cykler.dev/caelestia/demos/calendar-events) |
| **Notch** | A dynamic island for the clock, music, timers, notifications, dropped files and password prompts, and for mic or camera use | *Nexus → Panels → Notch* | [▶](https://cykler.dev/caelestia/demos/notch) |
| **Download progress** | Browser and Steam downloads as a filling ring in the bar or notch | Bar / notch | [▶](https://cykler.dev/caelestia/demos/download-progress) |

### Layout & panels

| Feature | What it does | Where | Demo |
|---|---|---|---|
| **Layout editor** | Drag every part of the shell (bar, launcher, dashboard, notch, popups) into place | *Nexus → Layout*, or Layout in the desk editor | [▶](https://cykler.dev/caelestia/demos/layout) |
| **Window overview** | Every workspace and window in one grid to jump to, rearrange and drag between; 4-finger swipes open and close it, and it slides in from the left edge | 4-finger swipe / hot corner | [▶](https://cykler.dev/caelestia/demos/overview) |
| **Workspace window previews** | Hover a window's icon in the taskbar for a live preview | Taskbar | [▶](https://cykler.dev/caelestia/demos/window-previews) |
| **Customisable control centre** | Choose, order and resize the utilities cards in a live preview, and drag hidden toggles back out of the tray | *Nexus → Panels → Utilities* | [▶](https://cykler.dev/caelestia/demos/control-centre) |
| **Dashboard grid** | Lay out the dashboard's home page as a grid of resizable cards, quick toggles, sliders and widgets, edited in place, with tiles that reshape to their content | Hold a tile on the dashboard | [▶](https://cykler.dev/caelestia/demos/dashboard-layout) |
| **Session menu** | A dial that opens out of the power button over a blurred desktop: point, drag or use the keys to lock, log out, sleep, hibernate, reboot or shut down, with the actions and their order up to you, or the older strip of buttons on the screen's edge instead | Power button, *Nexus → Panels → Session menu* | [▶](https://cykler.dev/caelestia/demos/session-menu) |
| **Window rules** | Set how each app's windows open: floating or tiled, size, position, workspace, screen, opacity and more | *Nexus → Window rules* | - |
| **Hot corners** | Give each screen corner its own action | *Nexus → Panels → Hot corners* | [▶](https://cykler.dev/caelestia/demos/hot-corners) |

### Screenshots

| Feature | What it does | Where | Demo |
|---|---|---|---|
| **Screenshot preview** | Captures go to the clipboard with a thumbnail you can click to edit or save | After a screenshot | [▶](https://cykler.dev/caelestia/demos/screenshot) |
| **OCR & Google Lens** | Copy the text from a screen region, or look it up in Google Lens | Launcher `>ocr` / `>lens` | [▶](https://cykler.dev/caelestia/demos/launcher-ocr-lens) |
| **QR & barcode scanner** | Copy or open the QR code or barcode in a screen region | Launcher `>qrscan`, right-click menu, hot corner, `Super + Shift + Q` (a plugin) | [▶](https://cykler.dev/caelestia/demos/qr-scanner) |
| **Webcam mirror** | A live picture from the camera in a small floating window | Launcher `>webcam`, right-click menu, utilities button (a plugin) | [▶](https://cykler.dev/caelestia/demos/webcam-mirror) |

### Audio & media

| Feature | What it does | Where | Demo |
|---|---|---|---|
| **Music player & library** | Play your local music in the shell, with a queue and library browser | *Notif popout → Library* | [▶](https://cykler.dev/caelestia/demos/media-player) |
| **Per-app volume** | Set each app's volume on its own | *Dashboard → Media*, *Nexus → Audio* | [▶](https://cykler.dev/caelestia/demos/per-app-volume) |
| **Play on multiple devices** | Play through multiple outputs at once, like speakers and a headset | *Nexus → Audio*, bar audio popout | [▶](https://cykler.dev/caelestia/demos/multiple-outputs) |
| **System-wide equalizer** | A ten-band equalizer with presets for everything you hear, through PipeWire or EasyEffects | *Nexus → Plugins*, *Dashboard → Media* | [▶](https://cykler.dev/caelestia/demos/equalizer) |
| **Desktop visualiser** | A spectrum along the bottom or top of the screen, with styles, colours and response curves | *Nexus → Panels → Wallpaper* | [▶](https://cykler.dev/caelestia/demos/floor-visualiser) |

### Notifications

| Feature | What it does | Where | Demo |
|---|---|---|---|
| **Notification silencing** | Allow, silence or discard each app's notifications, plus do-not-disturb | *Nexus → Services → Notifications* | [▶](https://cykler.dev/caelestia/demos/notification-silencing) |
| **Notification dock improvements** | Chat apps keep every message, each with its own picture | *Sidebar* | [▶](https://cykler.dev/caelestia/demos/notifications) |

### Productivity

| Feature | What it does | Where | Demo |
|---|---|---|---|
| **To-do list** | Several lists with deadlines, reminders, notes and subtasks, renamed and reordered as you like | *Notif popout → To-do* | [▶](https://cykler.dev/caelestia/demos/launcher-todo) |
| **Notepad** | Plain-text notes in a folder of your choice, saved as you type | *Notif popout → Notepad* | [▶](https://cykler.dev/caelestia/demos/notepad) |
| **AI search & chat** | Ask from the launcher or chat in the sidebar, with Gemini, OpenAI, Anthropic, Ollama and more | *Nexus → Plugins*, then launcher `>ai` and *Sidebar* | [▶](https://cykler.dev/caelestia/demos/launcher-ai) |
| **Timers, stopwatch & alarms** | A countdown, a stopwatch with laps and alarms that ring with the panel shut | *Utilities → Timer* | [▶](https://cykler.dev/caelestia/demos/timer) |
| **SSH hosts** | Connect to a host from your `~/.ssh/config` | Launcher `>ssh` | [▶](https://cykler.dev/caelestia/demos/launcher-ssh) |
| **Emoji picker** | Browse or search every emoji by category, with the ones you used last first | Launcher `>emoji` | [▶](https://cykler.dev/caelestia/demos/emoji-picker) |
| **Clipboard history** | Search recent copies and paste one into the window you came from | Launcher `>clip` (off by default) | [▶](https://cykler.dev/caelestia/demos/clipboard-history) |

### Devices & connectivity

| Feature | What it does | Where | Demo |
|---|---|---|---|
| **Wi-Fi & Bluetooth device map** | Nearby networks and devices as a solar system; click one to connect or pair | *Nexus → Network / Connected devices* | [▶](https://cykler.dev/caelestia/demos/nearby-map) |
| **KDE Connect integration** | Send files, browse storage and mirror the screen of an Android phone over KDE Connect or Caelestia Connect | *Nexus → Plugins*, then *Utilities card*, taskbar and notch | [▶](https://cykler.dev/caelestia/demos/phone-integration) |
| **Displays page** | Arrange monitors and set resolution, refresh rate and scale, with automatic revert | *Nexus → Displays* | [▶](https://cykler.dev/caelestia/demos/displays) |
| **Battery & power management** | Automatic power saving per plug state and power profile, with battery thresholds, a charge history, idle timeouts on a timeline and a charge limit where the laptop's firmware allows one | *Nexus → Power & battery* | [▶](https://cykler.dev/caelestia/demos/battery) |
| **Input settings** | Mouse and touchpad speed, scrolling and acceleration | *Nexus → Input* | [▶](https://cykler.dev/caelestia/demos/input) |

### Settings & system

| Feature | What it does | Where | Demo |
|---|---|---|---|
| **Updates page** | Update the shell and your system packages on pacman or dnf, with Snapper restore points | *Nexus → Updates* | [▶](https://cykler.dev/caelestia/demos/updates) |
| **Screen time** | App and site usage by hour, day and week, and what each app costs the battery, on a page of its own | *Nexus → Screen time* (a plugin) | [▶](https://cykler.dev/caelestia/demos/screen-time) |
| **Graphical installer** | Install the shell, its add-ons, the login theme and a few everyday apps from a window | `./install.sh --gui` in [dotfiles](https://github.com/novae-dots/dotfiles) | [▶](https://cykler.dev/caelestia/demos/installer) |
| **Keybinds page** | Every keybind, grouped and searchable, and editable in place | *Nexus → Keybinds* | [▶](https://cykler.dev/caelestia/demos/keybinds) |
| **Shell assets page** | Change the logo, gifs, placeholder images and profile picture | *Nexus → Shell assets* | [▶](https://cykler.dev/caelestia/demos/shell-assets) |
| **Dashboard performance** | One combined resource graph, plus a sortable process list | *Dashboard → Performance* | [▶](https://cykler.dev/caelestia/demos/dashboard) |

### Plugins

Plugins are installed and removed in *Nexus → Plugins*, where each one also has its own settings. They live in
[novae-dots/plugins](https://github.com/novae-dots/plugins), which also has a template and a guide for
[making your own](https://github.com/novae-dots/plugins/blob/main/CONTRIBUTING.md).

| Feature | What it does | Where | Demo |
|---|---|---|---|
| **ASUS GPU mode** | Integrated, hybrid and dedicated graphics on ASUS laptops through `asusctl` | Launcher `>gpu` | [▶](https://cykler.dev/caelestia/demos/launcher-gpu) |
| **Shell priority fix** | A scheduling rule that stops ananicy treating the shell as a background daemon | Whole session | [▶](https://cykler.dev/caelestia/demos/shell-priority-fix) |
| **Christmas lights** | A string of lights along the top of the screen and around the settings window, twinkling, chasing or steady | Screen and *Nexus* | [▶](https://cykler.dev/caelestia/demos/christmas-lights) |
| **Drag select** | A selection box you can draw across the bare wallpaper, for fun | Desktop | [▶](https://cykler.dev/caelestia/demos/drag-select) |
| **QR & barcode scanner** | Reads a QR code or barcode out of a screen region, copying it or opening it, from the launcher, the right-click menu, a hot corner or `Super + Shift + Q` | Launcher, desktop menu, hot corners and keybind | [▶](https://cykler.dev/caelestia/demos/qr-scanner) |

### Smaller additions

- **Splash text**: rotating lines along the bottom of the screen, with your own list and timing (*Nexus → Shell assets*)
- **Keep awake**: off, prevent sleep, or also prevent lock, from the utilities card ([▶](https://cykler.dev/caelestia/demos/idle))
- **Popups and toasts in any corner** (*Nexus → Layout*, [▶](https://cykler.dev/caelestia/demos/toast-corners))
- **Toggleable sidebar tabs** (*Nexus → Sidebar*, [▶](https://cykler.dev/caelestia/demos/sidebar-tabs))
- **Colours**: schemes, colours taken from the playing album art, a light or dark mode pinned to each wallpaper, and wallpaper rotation (*Nexus → Wallpaper & style*, [▶](https://cykler.dev/caelestia/demos/settings-app), [▶](https://cykler.dev/caelestia/demos/wallpaper-cycling))
- **Weather location picker**: search for a place or drop a pin ([▶](https://cykler.dev/caelestia/demos/weather-location))
- **Special workspaces switch**: closes them and moves their windows over ([▶](https://cykler.dev/caelestia/demos/special-workspaces))
- **Settings search**: finds individual options, not just pages
- **Window rounding, window opacity and animation speed** (*Nexus → Wallpaper & style*)
- **Game mode**: one toggle that turns off animations, blur, gaps and mouse acceleration, and pauses the shell's effects, visualisers, live wallpaper and frequent polling. Executables in `~/.config/caelestia/game-mode.d/` are run with `on` or `off` as it changes; `caelestia shell ipc gameMode runHooks on` tries them out
- **Dashboard tabs in any order**: drag them around or switch them off (*Nexus → Panels → Dashboard*), or drag them right on the dashboard in the desktop editor
- **Bluetooth battery** in the bar's popout and as a widget
- **Desktop portals (Wormhole)**: Material 3 portal dialogs for files, screen sharing, app choice and permissions, enabled from *Nexus → Plugins* (needs git, CMake, Qt 6, PipeWire and Wayland development packages)
- **Sidebar options**: full height, reveal on hover, swipe back through tabs and close when the pointer leaves
- **Screen recording** in three clip sizes, and a **VPN toggle** in the utilities card
- **Dark mode and night light** toggles in the utilities card
- **Window switcher**: Alt+Tab through every window in the workspace overview, with the pick lit up, and let go of Alt to switch to it, or have it go straight to the next window with nothing shown (*Nexus → Panels → Overview → Quick Alt+Tab*)
- **Window rescue**: windows that end up entirely off-screen are brought back
- **Floating mode**: per workspace or for all of them at once
- **Photos widget**: rotate a photo or pin one as the card
- **Let it snow**: snowfall over the wallpaper that settles on the widgets and piles up along the bottom (a plugin, *Nexus → Plugins*)
- **Dino game** in the empty notification dock
- `>b` opens a new browser tab; sound effects are available but off by default

</details>

<details>
<summary><h2>Installation</h2></summary>

> **Note:** This repo is the shell on its own. To install it together with the CLI, the Hyprland
> config and the app themes, use [novae-dots/dotfiles](https://github.com/novae-dots/dotfiles):
>
> ```sh
> curl -fsSL https://raw.githubusercontent.com/novae-dots/dotfiles/main/bootstrap.sh | bash
> ```

**Supported systems:** Arch Linux and its derivatives (CachyOS, EndeavourOS and the rest of the Arch
family) and Fedora 45 or newer, running Hyprland on Wayland, and the flake kept below for Nix is untested.

### Building the shell alone

The dotfiles installer's `install-deps.sh` installs everything the build needs, including
[caelestia-lib](https://github.com/novae-dots/lib), the C++ library the shell and the CLI are
built on. Build and install that first if you are setting things up by hand. With those in place:

```sh
git clone https://github.com/novae-dots/shell.git novae
cd novae
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/
cmake --build build
sudo cmake --install build
```

Then start it with `caelestia shell start -d`. After that, `./scripts/rebuild.sh` rebuilds this checkout
and installs it over the running shell.

> **Important:** If you previously installed `caelestia-shell` or `caelestia-shell-git` from the AUR,
> remove it first - this fork installs the same files and they conflict.

Optional dependencies:

-   [`evolution-data-server`](https://gitlab.gnome.org/GNOME/evolution-data-server) and `python-gobject` -
    for the calendar events, which are read from the store GNOME Calendar keeps, so the dashboard and the
    event cards show the same calendars and events the app does
-   [`kdeconnect`](https://invent.kde.org/network/kdeconnect-kde) - for the phone share card, which needs a
    systemd user session because the shell runs `kdeconnectd` as its own `caelestia-kdeconnect` unit
-   [Caelestia Connect](https://github.com/maylton/caelestia-connect) - works for the phone share card in
    place of `kdeconnect`, without KDE's libraries. With both installed, *Nexus → Plugins → KDE Connect
    integration* picks which one is used
-   [`sshfs`](https://github.com/libfuse/sshfs) - for browsing and downloading files from a phone in the
    phone share card. This is KDE Connect's own optional dependency, since its SFTP plugin mounts the phone
-   [`adb`](https://developer.android.com/tools/adb) - for screen mirroring in the phone share card
-   [`scrcpy`](https://github.com/Genymobile/scrcpy) 4.0 or newer - for screen mirroring in the phone share card
-   [`qrencode`](https://fukuchi.org/works/qrencode/) - for the QR code shown when pairing a phone for
    wireless mirroring. Without it the pairing code is shown as text instead
-   [`gh`](https://cli.github.com/) (`github-cli` on Arch) - for the build watcher, which follows a GitHub
    repository's deploys in the notch and on the builds card. Sign in once with `gh auth login`. Without
    it the card and *Nexus → Plugins → GitHub build watcher* say it is missing instead of waiting on builds that never come
-   [EasyEffects](https://github.com/wwmm/easyeffects) 8.3 or newer (the native package, with the LSP LV2
    plugins) - only for running the equalizer through EasyEffects. It uses PipeWire on its own otherwise
-   [`ydotool`](https://github.com/ReimuNotMoe/ydotool) - for pasting straight from the emoji picker with
    `Shift + Enter`. Without it the emoji is still copied
-   [Noto Color Emoji](https://github.com/googlefonts/noto-emoji) - for the emoji picker's emoji
-   [`zbar`](https://github.com/mchehab/zbar) - for the QR & barcode scanner plugin, which reads codes
    with `zbarimg`. Without it the plugin's actions say what is missing instead of doing nothing
-   [`hyprsunset`](https://github.com/hyprwm/hyprsunset) - for the night light toggle and its temperature
    slider, which warm the screen through Hyprland's colour transform matrix rather than a shader, so the
    tint stays out of screenshots and recordings. It needs Hyprland 0.45 or newer. Without it the toggle
    says what is missing instead of doing nothing

Nix users can try the upstream flake that this fork keeps (although we haven't tested it ourselves):

```sh
nix run github:novae-dots/shell#with-cli
```

### Keeping up to date

Updates are done from inside the session: *Settings → Updates* checks the repo, shows what is
incoming, and can pull, rebuild, install and restart the shell for you, along with the lib and the
CLI when their checkouts are next to the shell's or where the installer keeps them. Uncommitted changes are
stashed while it builds and put back afterwards (or left in the stash if they would clash with the
update), and you can pick which branch to track there. The same page also updates your system
packages and manages restore points.

</details>

## Credits

This fork is only worth anything because of the people below.

- **[Caelestia](https://github.com/caelestia-dots/shell)** - the shell itself, by
  [@soramanew](https://github.com/soramanew) and the upstream contributors. Everything here is their
  work with our additions on top.
- **[imnuclr](https://github.com/imnuclr)** - being the co-developer of this project and helping lots especially with the visuals and UI.
- **[GwynnN7](https://github.com/GwynnN7)** - the C++ process monitor, the reworked game mode, notification sounds,
  the media tab's volume controls, and a lot of work on memory use and fullscreen notifications.
- **Battery power management** - based on [PR #1](https://github.com/novae-dots/shell/pull/1) by [@PixelKhaos](https://github.com/PixelKhaos).
- **Displays page** - based on [PR #1629](https://github.com/caelestia-dots/shell/pull/1629) by
  [@devalentineomonya](https://github.com/devalentineomonya).
- **KDE-Connect card** - based on [PR #4](https://github.com/novae-dots/shell/pull/4) by
  [@Mestane](https://github.com/Mestane).
- **[Caelestia Connect](https://github.com/maylton/caelestia-connect)** - the phone's taskbar icon, notch bubble
  and popout, by [@maylton](https://github.com/maylton), brought to the plugin by
  [@GwynnN7](https://github.com/GwynnN7) in [PR #3](https://github.com/novae-dots/plugins/pull/3).
- **Clipboard history** - from [PR #55](https://github.com/novae-dots/shell/pull/55) by
  [@obedjoshua](https://github.com/obedjoshua).
- **Emoji picker**, **session menu** and **equalizer** - from
  [caelestia-equalizer](https://github.com/DevMagician543/caelestia-equalizer), caelestia-emoji-picker and
  caelestia-powermenu by [@DevMagician543](https://github.com/DevMagician543).
- **workspace preview** and **proccess list** - based on [caelestia](https://github.com/luca-saggese/caelestia) by [@luca-saggese](https://github.com/luca-saggese)
- **Widgets Inspiration** - based on [lucid](https://github.com/Sn3akyy1/lucid) by [@Sn3akyy1](https://github.com/Sn3akyy1)
- **Game mode scripts**, **reorderable dashboard tabs** and a **lyrics crash fix** - based on
  [caelestia-debian-build](https://gitlab.com/caelestia-debian-build/shell) by Yamil Jaskolowski, with the
  crash fix by [@Aviralansh](https://github.com/Aviralansh).
- **[Wormhole](https://github.com/AstraSuite/Wormhole)** - Material 3 `xdg-desktop-portal` backend by
  [@dim-ghub](https://github.com/dim-ghub) and the AstraSuite contributors.

And special thanks again to [@Sn3akyy1](https://github.com/Sn3akyy1) for helping out with visual elements and offering feedback on the project.

## License

GPL-3.0, inherited from [upstream](https://github.com/caelestia-dots/shell).

## Star history

[![Star History Chart](https://cykler.dev/api/star-history)](https://www.star-history.com/?repos=novae-dots%2Fshell&type=date&releases=&legend=bottom-right)
