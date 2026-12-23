pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the Login screen plugin's page. See services/LoginScreen.qml for what it reads and
// runs, and assets/login-screen.sh for the install itself.
ColumnLayout {
    id: root

    readonly property bool working: LoginScreen.state === "working"

    readonly property string headline: {
        if (!LoginScreen.checked)
            return Tr.tr("Checking…");
        if (root.working && LoginScreen.action === "--install")
            return Tr.tr("Installing the login screen");
        if (root.working && LoginScreen.action === "--remove")
            return Tr.tr("Removing the login screen");
        if (root.working)
            return Tr.tr("Applying the change");
        if (!LoginScreen.installed)
            return Tr.tr("Not installed");
        if (LoginScreen.otherDm)
            // TRANSLATORS: %1 = a display manager, e.g. gdm
            return Tr.tr("Installed, but %1 is the login screen").arg(LoginScreen.otherDm);
        if (!LoginScreen.current)
            return Tr.tr("Installed, not selected");
        if (!LoginScreen.sddmEnabled)
            return Tr.tr("Installed, sddm is off");
        return Tr.tr("Shown at login");
    }

    readonly property string explanation: {
        if (!LoginScreen.checked)
            return Tr.tr("Reading the sddm settings.");
        if (root.working)
            return Tr.tr("Waiting for your password, then making the change.");
        if (!LoginScreen.installed)
            return LoginScreen.sddm ? Tr.tr("sddm is installed and shows its own theme.") : Tr.tr("sddm is not installed. Installing the login screen puts it in too.");
        if (LoginScreen.otherDm)
            // TRANSLATORS: %1 = a display manager, e.g. gdm
            return Tr.tr("Only one display manager can run at boot. To use this one: sudo systemctl disable %1 && sudo systemctl enable sddm").arg(LoginScreen.otherDm);
        if (!LoginScreen.current)
            return Tr.tr("Another sddm theme is selected. Install it again to select this one.");
        if (!LoginScreen.sddmEnabled)
            return Tr.tr("sddm does not start at boot. Switch it on with: sudo systemctl enable sddm");
        return Tr.tr("sddm shows it at boot, in your colours and on your wallpaper. They follow every change you make here.");
    }

    readonly property bool good: LoginScreen.installed && LoginScreen.current && LoginScreen.sddmEnabled && !LoginScreen.otherDm

    spacing: Tokens.spacing.extraSmall / 2

    Component.onCompleted: LoginScreen.refresh()

    SectionHeader {
        text: Tr.tr("Status")
    }

    PluginStatus {
        first: true
        icon: !LoginScreen.checked || root.working ? "sync" : !LoginScreen.installed ? "download" : root.good ? "check_circle" : "warning"
        colour: !LoginScreen.checked || root.working || !LoginScreen.installed ? Colours.palette.onSurfaceVariant : root.good ? Colours.palette.tertiary : Colours.palette.primary
        headline: root.headline
        text: root.explanation
    }

    InfoRow {
        label: Tr.tr("Theme")
        subtext: "/usr/share/sddm/themes/novae"
        value: LoginScreen.installed ? (LoginScreen.current ? Tr.tr("Selected") : Tr.tr("Installed")) : Tr.tr("Not installed")
    }

    InfoRow {
        label: Tr.tr("sddm")
        subtext: Tr.tr("The display manager that draws it")
        value: !LoginScreen.sddm ? Tr.tr("Not installed") : LoginScreen.sddmEnabled ? Tr.tr("Starts at boot") : Tr.tr("Off")
    }

    InfoRow {
        last: true
        label: Tr.tr("Source")
        subtext: "~/.local/share/novae/plugins"
        value: LoginScreen.checkout ? Tr.tr("Fetched") : Tr.tr("Not fetched")
    }

    SectionHeader {
        visible: LoginScreen.installed
        text: Tr.tr("Settings")
    }

    ToggleRow {
        visible: LoginScreen.installed
        first: true
        text: Tr.tr("Fingerprint login")
        subtext: LoginScreen.fingerprintAvailable ? Tr.tr("Let the login screen take a fingerprint as well as a password") : Tr.tr("Needs fprintd and an enrolled finger")
        checked: LoginScreen.fingerprint
        enabled: !LoginScreen.busy && (LoginScreen.fingerprintAvailable || LoginScreen.fingerprint)
        onToggled: LoginScreen.setFingerprint(checked)
    }

    ToggleRow {
        visible: LoginScreen.installed
        last: true
        text: Tr.tr("Wi-Fi name and signal")
        subtext: Tr.tr("A small timer tells the login screen which network it is on")
        checked: LoginScreen.network
        enabled: !LoginScreen.busy
        onToggled: LoginScreen.setNetwork(checked)
    }

    SectionHeader {
        text: Tr.tr("Actions")
    }

    RowButton {
        first: true
        last: !LoginScreen.installed
        icon: "preview"
        text: Tr.tr("Preview")
        subtext: Tr.tr("Open it in a window, with your colours. Any password lets you in")
        disabled: LoginScreen.busy
        onClicked: LoginScreen.preview()
    }

    RowButton {
        visible: LoginScreen.installed
        last: true
        icon: "update"
        text: Tr.tr("Update")
        subtext: Tr.tr("Fetch the newest version and install it again")
        disabled: LoginScreen.busy
        onClicked: LoginScreen.install()
    }

    PluginOutput {
        log: LoginScreen.log
        showLog: root.working || LoginScreen.errorText !== ""
        error: LoginScreen.errorText
    }
}
