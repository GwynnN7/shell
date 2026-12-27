pragma Singleton

import QtQuick
import qs.services

/**
 * NetworkConnection
 *
 * The one place wireless connections are started from: the network lists, the nearby map and the
 * bar popout all go through here.
 *
 * Usage:
 * ```qml
 * import qs.utils
 *
 * NetworkConnection.handleConnect(network, network => {
 *     // Ask for the password, then call connectWithPassword
 * }, result => {
 *     // The attempt is over, result.success says how it went
 * });
 * ```
 */
QtObject {
    id: root

    /**
     * Whether a network is unlocked with a plain password. Enterprise networks need more than
     * that, and enhanced open ones need nothing.
     */
    function takesPassword(network): bool {
        return network.isSecure && !/802\.1X|OWE/i.test(network.security);
    }

    /**
     * Connect to a wireless network, switching away from the current one.
     * A locked network with no saved profile asks for its password before anything else happens,
     * so the current connection stays up until there is something to replace it with.
     *
     * @param network The network object to connect to
     * @param onPasswordNeeded Callback function(network) called when a password has to be entered
     * @param onResult Optional callback function(result) called when the attempt ends. Not called when onPasswordNeeded is
     */
    function handleConnect(network, onPasswordNeeded, onResult): void {
        if (!network)
            return;

        const ssid = network.ssid;
        const takesPassword = root.takesPassword(network);

        if (takesPassword && !Nmcli.hasSavedProfile(ssid)) {
            onPasswordNeeded(network);
            return;
        }

        // NetworkManager moves over from the current network by itself
        Nmcli.connectWithoutPassword(ssid, result => {
            // A saved profile can still be missing its password, or be set to always ask
            if (!result.success && result.needsPassword && takesPassword)
                onPasswordNeeded(network);
            else if (onResult)
                onResult(result);
        });
    }

    /**
     * Connect to a wireless network with a password the user entered. If it fails, the profile
     * made for the attempt is removed again; one that was saved before is kept.
     *
     * @param network The network object to connect to
     * @param password The password to use for connection
     * @param onResult Optional callback function(result) called with connection result
     */
    function connectWithPassword(network, password, onResult): void {
        if (!network)
            return;

        const ssid = network.ssid;
        const wasSaved = Nmcli.hasSavedProfile(ssid);

        Nmcli.connectWithPassword(ssid, password, network.bssid || "", result => {
            if (!result.success && !wasSaved)
                Nmcli.forgetNetwork(ssid);
            if (onResult)
                onResult(result);
        });
    }
}
