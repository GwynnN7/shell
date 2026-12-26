import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    property string quickshellVersion

    // Hidden debug menu: tap the version under the logo 7 times to reveal it
    property bool debugUnlocked: false
    property int debugTaps: 0
    property bool dbgOverlay: false
    property bool dbgDamage: false

    function hyprDebug(key: string, on: bool): void {
        // Hyprland's config is Lua now, so `hyprctl keyword` is gone; eval takes the same table hl.config does
        dbgProc.command = ["hyprctl", "eval", `hl.config({debug={${key}=${on}}})`];
        dbgProc.running = true;
    }

    title: Tr.tr("About")

    Component.onCompleted: {
        ComponentVersions.refresh();
        Plugins.refresh();
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // e.g. "Quickshell 0.3.0 (revision ...)"
        Process {
            running: true
            command: ["quickshell", "--version"]
            stdout: StdioCollector {
                onStreamFinished: root.quickshellVersion = text.trim().split(" ")[1] ?? ""
            }
        }

        Process {
            id: dbgProc
        }

        // Hero
        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: true
            implicitHeight: hero.implicitHeight + Tokens.padding.extraLarge * 2

            ColumnLayout {
                id: hero

                anchors.centerIn: parent
                width: parent.width - Tokens.padding.largeIncreased * 2
                spacing: Tokens.spacing.small

                AnimatedLogo {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: implicitWidth
                    Layout.preferredHeight: implicitHeight
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: Tokens.spacing.small
                    text: "novae"
                    font: Tokens.font.headline.builders.large.width(110).build()
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: CUtils.version ? `v${CUtils.version}` : "…"
                    color: Colours.palette.onSurfaceVariant
                    font: Tokens.font.body.medium

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -Tokens.padding.medium
                        onClicked: {
                            tapReset.restart();
                            if (!root.debugUnlocked && ++root.debugTaps >= 7)
                                root.debugUnlocked = true;
                        }
                    }

                    Timer {
                        id: tapReset

                        interval: 2000
                        onTriggered: root.debugTaps = 0
                    }
                }
            }
        }

        // System
        SectionHeader {
            text: Tr.tr("System")
        }

        InfoRow {
            first: true
            label: Tr.tr("Hostname")
            value: SysInfo.hostname
        }

        InfoRow {
            label: Tr.trCtx("Device", "system model name")
            value: SysInfo.device
        }

        InfoRow {
            label: Tr.tr("Distro")
            value: SysInfo.osPrettyName || SysInfo.osName
        }

        InfoRow {
            label: Tr.tr("Kernel")
            value: SysInfo.kernel
        }

        InfoRow {
            last: true
            // TRANSLATORS: BIOS or UEFI firmware version
            label: Tr.tr("Firmware")
            value: SysInfo.firmware
        }

        // Software
        SectionHeader {
            text: Tr.tr("Software")
        }

        VersionRow {
            first: true
            label: Tr.trCtx("Shell", "the caelestia shell itself, not a unix shell")
            part: ComponentVersions.shell
            installed: CUtils.version
        }

        VersionRow {
            // SEARCH: library
            label: Tr.trCtx("Lib", "short for library: the shared code the shell and CLI are built on")
            part: ComponentVersions.lib
        }

        VersionRow {
            label: Tr.trCtx("CLI", "the caelestia command line tool")
            part: ComponentVersions.cli
        }

        InfoRow {
            readonly property bool idle: Plugins.loaded && Plugins.installed.length > 0 && !Plugins.checking
            readonly property bool behind: Plugins.outdated.length > 0

            label: Tr.tr("Plugins")
            value: Plugins.loaded ? Tr.trN("%n installed", "%n installed", Plugins.installed.length) : "…"
            subtext: {
                if (Plugins.checking)
                    return Tr.tr("Checking for updates...");
                if (behind)
                    return Tr.trN("%n update available: %1", "%n updates available: %1", Plugins.outdated.length).arg(Plugins.outdated.map(p => Plugins.text(p.name)).join(", "));
                if (Plugins.errorText)
                    return Tr.tr("Couldn't check for updates");
                return idle ? Tr.tr("Up to date") : "";
            }
            trailingIcon: behind ? "update" : idle && !Plugins.errorText ? "check" : ""
            trailingIconColour: behind ? Colours.palette.error : Colours.palette.primary
        }

        InfoRow {
            label: "Quickshell"
            value: root.quickshellVersion || "…"
        }

        InfoRow {
            last: true
            label: "Qt"
            value: CUtils.qtVersion || "…"
        }

        // Debug (hidden)
        SectionHeader {
            visible: root.debugUnlocked
            text: Tr.tr("Debug")
        }

        ToggleRow {
            visible: root.debugUnlocked
            first: true
            text: Tr.tr("FPS overlay")
            subtext: Tr.tr("Hyprland's debug overlay with frame time and FPS")
            checked: root.dbgOverlay
            onToggled: {
                root.dbgOverlay = checked;
                root.hyprDebug("overlay", checked);
            }
        }

        ToggleRow {
            visible: root.debugUnlocked
            text: Tr.tr("Damage blink")
            subtext: Tr.tr("Flash regions Hyprland redraws")
            checked: root.dbgDamage
            onToggled: {
                root.dbgDamage = checked;
                root.hyprDebug("damage_blink", checked);
            }
        }

        ToggleRow {
            visible: root.debugUnlocked
            last: true
            text: Tr.tr("Hide debug menu")
            subtext: Tr.tr("Lock this section again until the next 7 taps")
            checked: false
            onToggled: {
                root.debugUnlocked = false;
                root.debugTaps = 0;
            }
        }
    }

    // One of our own components: its version, and whether GitHub has a newer one
    component VersionRow: InfoRow {
        required property ComponentVersions.Part part
        property string installed: part.version
        readonly property bool behind: part.state === "behind"

        value: {
            if (!installed)
                return "…";
            return behind && part.latest && part.latest !== installed ? `${installed} → ${part.latest}` : installed;
        }
        subtext: {
            switch (part.state) {
            case "checking":
                return Tr.tr("Checking for updates...");
            case "current":
                return Tr.tr("Up to date");
            case "behind":
                return Tr.trN("%n commit behind", "%n commits behind", part.behind);
            case "local":
                return Tr.tr("Local build, not on GitHub");
            case "limited":
                // TRANSLATORS: %1 = a time of day, e.g. 21:42
                return Tr.tr("GitHub limit reached, try again at %1").arg(Qt.formatDateTime(ComponentVersions.limitedUntil, Units.twelveHourClock ? "h:mm AP" : "hh:mm"));
            case "error":
                return Tr.tr("Couldn't check for updates");
            default:
                return "";
            }
        }
        trailingIcon: behind ? "update" : part.state === "current" ? "check" : ""
        trailingIconColour: behind ? Colours.palette.error : Colours.palette.primary
    }
}
