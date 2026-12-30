pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.effects
import qs.services

// NOTE(fork): a notification as the notch shows it - the sender's picture (or the app's icon)
// beside one line of summary and one of body, which is as much as a pill across the top of the
// screen can carry. The rest of it - the actions, the full body - waits in the notification
// centre, where it would be anyway.
//
// It draws a snapshot held by services/NotchIsland.qml rather than the notification itself: a
// source rule can have the notification dropped as soon as it has no popup left, which with
// notifsTakeOver is the instant the island claims it.
RowLayout {
    id: root

    readonly property bool expanded: NotchIsland.notifExpanded

    readonly property bool hasImage: NotchIsland.notifImage !== ""
    // An icon name no theme carries draws as a missing-image chequer, so it counts as no icon at
    // all and the bell below stands in (same rule as modules/notifications/Notification.qml)
    readonly property bool hasAppIcon: NotchIsland.notifAppIcon !== "" && (NotchIsland.notifAppIcon.includes("/") || Quickshell.hasThemeIcon(NotchIsland.notifAppIcon))
    readonly property bool critical: NotchIsland.notifUrgency === NotificationUrgency.Critical
    readonly property int avatarSize: Tokens.padding.extraLarge
    // Wrapped lines would grow the pill down the screen when collapsed, so both lines elide; on
    // hover the pill widens and wraps to show the full message
    readonly property int textWidth: Math.max(root.expanded ? 280 : 160, Config.notch.maxTitleWidth)

    readonly property color onAvatar: root.critical ? Colours.palette.onError : Colours.palette.onSecondaryContainer
    readonly property string titleText: NotchIsland.notifSummary || NotchIsland.notifAppName
    // The message itself for a chat app; the app's name stands in when the notification is a bare
    // summary, and nothing at all when the summary was already the app's name
    readonly property string subText: {
        const body = root.expanded ? NotchIsland.notifBody.trim() : NotchIsland.notifBody.replace(/\s*\n+\s*/g, " ").trim();
        if (body !== "")
            return body;
        return NotchIsland.notifSummary === "" ? "" : NotchIsland.notifAppName;
    }

    spacing: root.expanded ? Tokens.spacing.large : Tokens.spacing.medium

    StyledRect {
        Layout.alignment: root.expanded ? Qt.AlignTop : Qt.AlignVCenter
        Layout.leftMargin: root.expanded ? Tokens.padding.small : 0
        Layout.topMargin: root.expanded ? Tokens.padding.small : 0
        Layout.bottomMargin: root.expanded ? Tokens.padding.small : 0

        implicitWidth: root.avatarSize
        implicitHeight: root.avatarSize
        radius: Tokens.rounding.full
        color: root.critical ? Colours.palette.error : Colours.palette.secondaryContainer

        // The picture the notification came with, e.g. the avatar on a Discord message
        Loader {
            anchors.fill: parent

            asynchronous: true
            active: root.hasImage

            sourceComponent: ClipRect {
                radius: Tokens.rounding.full

                Image {
                    anchors.fill: parent

                    source: Qt.resolvedUrl(NotchIsland.notifImage)
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: {
                        const size = root.avatarSize * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1);
                        return Qt.size(size, size);
                    }
                    cache: false
                    asynchronous: true
                }
            }
        }

        // The app's own icon: in the picture's place when there is none, and as a badge on it when
        // there is - the same arrangement as the corner popup
        Loader {
            anchors.horizontalCenter: root.hasImage ? undefined : parent.horizontalCenter
            anchors.verticalCenter: root.hasImage ? undefined : parent.verticalCenter
            anchors.right: root.hasImage ? parent.right : undefined
            anchors.bottom: root.hasImage ? parent.bottom : undefined

            asynchronous: true
            active: root.hasAppIcon
            width: root.hasImage ? Tokens.sizes.notifs.badge : root.avatarSize
            height: width

            sourceComponent: StyledRect {
                radius: Tokens.rounding.full
                color: !root.hasImage ? "transparent" : root.critical ? Colours.palette.error : Colours.palette.secondaryContainer

                ColouredIcon {
                    anchors.centerIn: parent

                    width: Math.round(parent.width * 0.6)
                    height: width
                    source: Quickshell.iconPath(NotchIsland.notifAppIcon)
                    colour: root.onAvatar
                    layer.enabled: NotchIsland.notifAppIcon.endsWith("symbolic")
                }
            }
        }

        // Nothing came with it at all
        MaterialIcon {
            anchors.centerIn: parent

            visible: !root.hasImage && !root.hasAppIcon
            text: "notifications"
            color: root.onAvatar
            fontStyle: Tokens.font.icon.small
        }
    }

    ColumnLayout {
        Layout.alignment: Qt.AlignVCenter
        Layout.rightMargin: root.expanded ? Tokens.padding.small : 0
        Layout.topMargin: root.expanded ? Tokens.padding.small : 0
        Layout.bottomMargin: root.expanded ? Tokens.padding.small : 0

        spacing: root.expanded ? Tokens.spacing.extraSmall : 0

        StyledText {
            Layout.maximumWidth: root.textWidth

            visible: root.expanded && NotchIsland.notifSummary !== "" && NotchIsland.notifAppName !== ""
            text: NotchIsland.notifAppName
            color: Colours.palette.outline
            font: Tokens.font.label.small
            elide: Text.ElideRight
        }

        StyledText {
            Layout.maximumWidth: root.textWidth

            text: root.titleText
            color: Colours.palette.onSurface
            font: Tokens.font.label.large
            wrapMode: root.expanded ? Text.Wrap : Text.NoWrap
            elide: root.expanded ? Text.ElideNone : Text.ElideRight
        }

        StyledText {
            Layout.maximumWidth: root.textWidth

            visible: text !== ""
            text: root.subText
            color: Colours.palette.onSurfaceVariant
            font: Tokens.font.label.small
            wrapMode: root.expanded ? Text.Wrap : Text.NoWrap
            maximumLineCount: root.expanded ? 10 : 1
            elide: Text.ElideRight
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.expanded
        cursorShape: Qt.PointingHandCursor
        onClicked: NotchIsland.activateNotif()
    }
}
