import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components.controls
import qs.services
import qs.utils

// Asks for the password of a Wi-Fi network and connects with it. Shown in the network's row in the
// lists and in its card on the nearby map
ColumnLayout {
    id: root

    required property var network
    property bool connecting
    property bool failed
    property bool wasSaved

    // Connected, or given up on
    signal closed

    function submit(): void {
        if (connecting || !network)
            return;
        if (field.text.length < 8) {
            failed = false;
            field.isError = true;
            return;
        }

        wasSaved = Nmcli.hasSavedProfile(network.ssid);
        failed = false;
        field.isError = false;
        connecting = true;
        NetworkConnection.connectWithPassword(network, field.text, result => {
            // Closed in the meantime
            if (!root)
                return;
            root.connecting = false;
            if (result.success) {
                root.closed();
                return;
            }
            root.failed = true;
            field.isError = true;
            field.forceActiveFocus();
            field.selectAll();
        });
    }

    function cancel(): void {
        // Removing the profile is what stops an attempt that is under way
        if (connecting && !wasSaved && network)
            Nmcli.forgetNetwork(network.ssid);
        closed();
    }

    spacing: Tokens.spacing.medium

    Keys.onEscapePressed: cancel()
    Component.onCompleted: field.forceActiveFocus()

    StyledTextField {
        id: field

        Layout.fillWidth: true
        Layout.topMargin: Tokens.spacing.extraSmall
        readOnly: root.connecting
        placeholderText: Tr.tr("Password")
        leadingIcon: "key"
        echoMode: TextInput.Password
        inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
        errorText: root.failed ? Tr.tr("Connection failed — check the password") : Tr.tr("Password must be at least 8 characters")
        onAccepted: root.submit()
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        TextButton {
            Layout.fillWidth: true
            isRound: true
            type: TextButton.Tonal
            text: Tr.trCtx("Cancel", "button")
            onClicked: root.cancel()
        }

        TextButton {
            Layout.fillWidth: true
            isRound: true
            disabled: root.connecting || field.text.length === 0
            text: root.connecting ? Tr.tr("Connecting...") : Tr.tr("Connect")
            onClicked: root.submit()
        }
    }
}
