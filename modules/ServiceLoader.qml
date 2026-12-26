import QtQuick
import Quickshell
import Caelestia.Config
import qs.services

Scope {
    Component.onCompleted: {
        // Force certain singletons to load on shell init instead of lazily

        BluetoothPower;
        IdleInhibitor;
        DiscordPresence;
        // Restores the night light a previous session left on (see services/HyprSunset.qml)
        HyprSunset;
        GameMode;
        PowerSaving;
        InputSettings;
        WindowSettings;
        Notifs;
        Players;
        Brightness;
        UpdateChecker;
        SpecialWorkspaceGuard;
        ResourceHistory;
        Weather.reload();

        if (GlobalConfig.utilities.vpn.enabled)
            VPN;
    }
}
