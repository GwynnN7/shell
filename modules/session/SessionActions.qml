pragma Singleton

import Quickshell
import Caelestia.I18n
import Caelestia.Services
import qs.services
import "Dial.js" as Dial

// NOTE(fork): what can go on the session menu, for the dial (Menu.qml), the classic menu (Content.qml) and
// their preview in the desktop editor (modules/background/DeskSessionPreview.qml). Each passes its screen's
// Config.session. CAELESTIA_POWER_DRY_RUN=1 in the shell's environment logs the action that would have run
// instead of running it
Singleton {
    id: root

    // Everything an entry id can map to
    function builtin(session: var): var {
        return {
            lock: {
                icon: "lock",
                title: Tr.tr("Lock"),
                description: Tr.tr("Locks the screen and leaves everything\nrunning behind it.")
            },
            logout: {
                icon: session.icons.logout,
                title: Tr.tr("Log out"),
                description: Tr.tr("Ends your current session and closes all\nopen applications."),
                command: session.commands.logout
            },
            shutdown: {
                icon: session.icons.shutdown,
                title: Tr.tr("Shut down"),
                description: Tr.tr("Closes all open applications and safely\npowers off the machine."),
                command: session.commands.shutdown
            },
            sleep: {
                icon: session.icons.sleep,
                title: Tr.tr("Sleep"),
                description: Tr.tr("Keeps your session in memory and powers down\neverything else until you wake it."),
                command: session.commands.sleep
            },
            hibernate: {
                icon: session.icons.hibernate,
                title: Tr.tr("Hibernate"),
                description: Tr.tr("Snapshots your current memory state to disk\nand powers down to consume zero battery."),
                command: session.commands.hibernate
            },
            reboot: {
                icon: session.icons.reboot,
                title: Tr.tr("Reboot"),
                description: Tr.tr("Terminates all running services and cleanly\nrestarts the system kernel and display manager."),
                command: session.commands.reboot
            }
        };
    }

    function run(session: var, id: string): void {
        const command = root.builtin(session)[id]?.command ?? [];
        if (Quickshell.env("CAELESTIA_POWER_DRY_RUN") === "1") {
            console.info("Session menu dry run:", id, JSON.stringify(command));
            return;
        }

        // Locks in-process, like the lock shortcut
        if (id === "lock") {
            ShellState.lockSession();
            return;
        }

        if (command.length > 0 && !SessionManager.exec(command))
            Quickshell.execDetached(command);
    }

    // The entries switched on, in their order, each with its angle on the dial
    function onDial(session: var, flipY: bool): var {
        const all = root.builtin(session);
        const ids = session.entries.values.filter(e => e.enabled && all[e.id]).map(e => e.id);
        const angles = Dial.anglesFor(ids.length, flipY);
        return ids.map((id, i) => Object.assign({
                id: id,
                angle: angles[i]
            }, all[id]));
    }
}
