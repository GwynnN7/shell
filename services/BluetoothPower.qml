pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import Caelestia.State

// Keeps the Bluetooth adapter in the power state the user last set. BlueZ does not remember it -
// the adapter comes back on when bluetoothd starts - and the toggles only ever wrote to the
// adapter, so it turned on again after every shell restart and reboot. The last state is kept in
// the shell's persistent state and pushed back to the adapter as soon as it shows up.
Singleton {
    id: root

    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter

    // Set while the saved state is being written to the adapter, so that the change it causes is
    // not saved straight back as if the user had toggled it
    property bool restoring: false

    readonly property bool available: !!adapter
    // Whether BlueZ has an adapter that the shell can't see. Quickshell connects to BlueZ once, at
    // startup, so when the Bluetooth service starts after the shell only a restart finds it
    property bool needsRestart
    // Why Bluetooth can't be switched on, empty while it can
    readonly property string problem: {
        if (available)
            return "";
        return needsRestart ? Tr.tr("Restart the shell to use Bluetooth") : Tr.tr("No Bluetooth adapter found");
    }
    property bool toastWhenChecked

    // Every switch goes through here: with no adapter it says why rather than doing nothing
    function setEnabled(on: bool): void {
        if (adapter) {
            adapter.enabled = on;
            return;
        }
        toastWhenChecked = true;
        check();
    }

    function toggle(): void {
        setEnabled(!(adapter?.enabled ?? false));
    }

    function check(): void {
        if (!available)
            probe.running = true;
    }

    function applySaved(): void {
        const adapter = root.adapter;
        if (!adapter)
            return;

        // Nothing has been saved yet: remember the state the adapter is in now rather than
        // forcing a default on the first run
        if (!PersistentState.bluetoothStateKnown) {
            PersistentState.bluetoothStateKnown = true;
            PersistentState.bluetoothEnabled = adapter.enabled;
            return;
        }

        if (adapter.enabled === PersistentState.bluetoothEnabled)
            return;

        root.restoring = true;
        adapter.enabled = PersistentState.bluetoothEnabled;
        root.restoring = false;
    }

    onAdapterChanged: applySaved()

    Component.onCompleted: applySaved()

    // Once the shell has had time to find the adapter itself
    Timer {
        running: true
        interval: 5000
        onTriggered: root.check()
    }

    Process {
        id: probe

        command: ["busctl", "--system", "--auto-start=no", "--json=short", "call", "org.bluez", "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"]
        // No Bluetooth service at all is an answer too
        stderr: StdioCollector {}
        stdout: StdioCollector {
            onStreamFinished: {
                root.needsRestart = text.includes('"org.bluez.Adapter1"');
                if (root.toastWhenChecked && !root.available)
                    Toaster.toast(Tr.tr("Bluetooth unavailable"), root.problem, "bluetooth_disabled", Toast.Warning);
                root.toastWhenChecked = false;
            }
        }
    }

    Connections {
        function onEnabledChanged(): void {
            if (!root.adapter || root.restoring)
                return;

            PersistentState.bluetoothEnabled = root.adapter.enabled;
            PersistentState.bluetoothStateKnown = true;
        }

        target: root.adapter
    }
}
