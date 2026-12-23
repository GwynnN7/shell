pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.services

// NOTE(fork): drives the Login screen plugin: novae's SDDM theme, which lives in
// novae-dots/plugins. assets/login-screen.sh fetches it, installs it (and sddm, if it is
// missing) through pkexec and reports the state; this keeps that state and runs it. Keeping the
// theme in the shell's colours afterwards is daemons/LoginScreenSync.qml's job.
Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("assets/login-screen.sh")

    property bool checked
    property bool installed
    property bool current
    property bool sddm
    property bool sddmEnabled
    property string otherDm
    property bool fingerprint
    property bool fingerprintAvailable
    property bool network
    property bool checkout
    // "idle" | "checking" | "working"
    property string state: "idle"
    property string errorText
    property string action
    property list<string> log: []

    readonly property bool busy: state === "checking" || state === "working"

    function refresh(): void {
        if (root.state === "working")
            return;
        root.state = "checking";
        statusProc.running = true;
    }

    function install(): void {
        root.run(["--install"]);
    }

    function remove(): void {
        root.run(["--remove"]);
    }

    function setFingerprint(on: bool): void {
        root.run(["--fingerprint", on ? "on" : "off"]);
    }

    function setNetwork(on: bool): void {
        root.run(["--network", on ? "on" : "off"]);
    }

    // A window of its own, outside the shell, so it is not tied to this page
    function preview(): void {
        Quickshell.execDetached(["bash", root.script, "--preview"]);
    }

    function run(args: list<string>): void {
        if (root.busy)
            return;

        root.errorText = "";
        root.log = [];
        root.action = args[0];
        root.state = "working";
        actionProc.command = ["bash", root.script, ...args];
        actionProc.running = true;
    }

    Component.onCompleted: root.refresh()

    Process {
        id: statusProc

        command: ["bash", root.script, "--status"]

        stdout: SplitParser {
            onRead: line => {
                const i = line.indexOf("=");
                if (i < 0)
                    return;

                const key = line.slice(0, i);
                const on = line.slice(i + 1) === "1";
                if (key === "installed")
                    root.installed = on;
                else if (key === "current")
                    root.current = on;
                else if (key === "sddm")
                    root.sddm = on;
                else if (key === "sddmEnabled")
                    root.sddmEnabled = on;
                else if (key === "otherDm")
                    root.otherDm = line.slice(i + 1);
                else if (key === "fingerprint")
                    root.fingerprint = on;
                else if (key === "fingerprintAvailable")
                    root.fingerprintAvailable = on;
                else if (key === "network")
                    root.network = on;
                else if (key === "checkout")
                    root.checkout = on;
            }
        }

        onExited: code => {
            if (root.state !== "checking")
                return;
            root.checked = true;
            if (code !== 0)
                root.errorText = Tr.tr("Could not read the login screen's state.");
            root.state = "idle";
        }
    }

    Process {
        id: actionProc

        stdout: SplitParser {
            onRead: line => root.log = [...root.log, line].slice(-24)
        }

        stderr: SplitParser {
            onRead: line => root.log = [...root.log, line].slice(-24)
        }

        onExited: code => {
            const action = root.action;
            if (code !== 0) {
                const lines = root.log.filter(l => l.trim().length > 0);
                const last = lines.length > 0 ? lines[lines.length - 1] : "";
                root.errorText = last.startsWith("ERROR: ") ? last.slice(7) : last || Tr.tr("The login screen change did not finish.");
                Toaster.toast(Tr.tr("Login screen not changed"), root.errorText, "error", Toast.Error);
            } else if (action === "--install") {
                Toaster.toast(Tr.tr("Login screen installed"), Tr.tr("It shows the next time you boot"), "login", Toast.Success);
            } else if (action === "--remove") {
                Toaster.toast(Tr.tr("Login screen removed"), Tr.tr("sddm goes back to its own theme"), "login", Toast.Info);
            } else {
                Toaster.toast(Tr.tr("Login screen updated"), Tr.tr("It shows the next time you boot"), "login", Toast.Success);
            }
            root.action = "";
            root.state = "idle";
            root.refresh();
        }
    }
}
