pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus

ItemList {
    id: root

    required property NexusState nState
    property int limit: 0 // 0 = show all
    property bool enableFilter
    // The network whose row is asking for its password
    property string passwordSsid

    signal networkSelected(ap: Nmcli.AccessPoint)

    function networkFilter(ap: Nmcli.AccessPoint): bool {
        return true;
    }

    showList: Nmcli.wifiEnabled
    placeholderIcon: Nmcli.wifiEnabled ? "wifi_find" : "signal_wifi_off"
    placeholderText: Nmcli.wifiEnabled ? Tr.tr("No networks found") : Tr.tr("Wi-Fi disabled")
    extraHeight: Nmcli.scanning ? Tokens.rounding.extraSmall : 0 // Inline so it isn't affected by anim
    list.anchors.top: scanningIndicator.bottom

    model: ScriptModel {
        values: {
            const connecting = Nmcli.connectingSsid();
            // Lower rank sorts higher in the list
            const rank = n => n.active ? 0 : n.ssid === connecting || n.ssid === root.passwordSsid ? 1 : Nmcli.hasSavedProfile(n.ssid) ? 2 : 3;
            const sorted = [...Nmcli.networks].sort((a, b) => rank(a) - rank(b) || b.strength - a.strength);
            if (root.limit > 0 && sorted.length > root.limit)
                sorted.length = root.limit;
            return root.enableFilter ? sorted.filter(root.networkFilter) : sorted;
        }
    }

    delegate: StateLayer {
        id: row

        required property int index
        required property var modelData
        property bool currentSelected
        readonly property bool asking: root.passwordSsid === modelData.ssid
        property real textOpacity: disabled && !asking ? 0.5 : 1

        // Never while asking, since that would disable the password field with it
        disabled: !asking && (currentSelected || Nmcli.connectingSsid() === modelData.ssid)

        anchors.left: root.list.contentItem.left
        anchors.right: root.list.contentItem.right
        implicitHeight: networkLayout.implicitHeight + networkLayout.anchors.margins * 2 + (asking ? passwordLoader.implicitHeight + Tokens.padding.large : 0)
        radius: Tokens.rounding.extraSmall
        bottomLeftRadius: root?.last && index === root.list.count - 1 ? Tokens.rounding.extraLarge : radius
        bottomRightRadius: root?.last && index === root.list.count - 1 ? Tokens.rounding.extraLarge : radius
        anchors.fill: undefined

        onClicked: {
            if (asking)
                return;
            if (!modelData.active) {
                root.passwordSsid = "";
                currentSelected = true;
                root.networkSelected(modelData);
                NetworkConnection.handleConnect(modelData, ap => {
                    if (row)
                        row.currentSelected = false;
                    if (root)
                        root.passwordSsid = ap?.ssid ?? "";
                }, () => {
                    if (row)
                        row.currentSelected = false;
                });
            } else {
                // Active network: open its detail/settings sub-page.
                root.nState.selectedNetworkSsid = modelData.ssid;
                root.nState.networkDetailsFromSaved = false;
                root.nState.openSubPage(3);
            }
        }

        Behavior on implicitHeight {
            Anim {}
        }

        Behavior on textOpacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Connections {
            function onActiveChanged(): void {
                if (row.modelData.active)
                    row.currentSelected = false;
            }

            target: row.modelData
        }

        Connections {
            function onNetworkSelected(ap: Nmcli.AccessPoint): void {
                if (ap !== row.modelData)
                    row.currentSelected = false;
            }

            target: root
        }

        RowLayout {
            id: networkLayout

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.large
            anchors.leftMargin: Tokens.padding.extraLarge
            anchors.rightMargin: Tokens.padding.extraLarge
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: Icons.getNetworkIcon(row.modelData.strength)
                color: row.modelData.active ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                fontStyle: Tokens.font.icon.medium
                opacity: row.textOpacity
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                opacity: row.textOpacity

                StyledText {
                    Layout.fillWidth: true
                    text: row.modelData.ssid
                    font: Tokens.font.body.small
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        const net = row.modelData;
                        let status = "";
                        if (net.active)
                            status = Tr.trCtx("Connected", "network connected");
                        else if (Nmcli.hasSavedProfile(net.ssid))
                            status = Tr.trCtx("Saved", "network saved");
                        if (status)
                            // TRANSLATORS: %1 = security type, %2 = connection status
                            return Tr.trCtx("Security: %1 • %2", "network security and status").arg(net.security).arg(status);
                        return Tr.trCtx("Security: %1", "network security").arg(net.security);
                    }
                    color: Colours.palette.outline
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }

            AnimLoader {
                sourceComp: Nmcli.connectingSsid() === row.modelData.ssid ? loadingComp : iconComp

                Component {
                    id: iconComp

                    MaterialIcon {
                        text: row.modelData.active ? "settings" : "lock"
                        color: row.modelData.active ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                        opacity: row.textOpacity
                    }
                }

                Component {
                    id: loadingComp

                    LoadingIndicator {
                        implicitSize: Math.round(Tokens.font.icon.medium.pointSize * 1.3)
                    }
                }
            }
        }

        Loader {
            id: passwordLoader

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: networkLayout.bottom
            anchors.margins: Tokens.padding.large
            anchors.leftMargin: Tokens.padding.extraLarge
            anchors.rightMargin: Tokens.padding.extraLarge
            active: row.asking

            sourceComponent: WifiPassword {
                network: row.modelData
                onClosed: root.passwordSsid = ""
            }
        }
    }

    StyledProgressBar {
        id: scanningIndicator

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 1
        implicitHeight: Nmcli.scanning ? Tokens.rounding.extraSmall : 0
        indeterminate: true

        Behavior on implicitHeight {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }
}
