import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services

// NOTE(fork): a window closed lately, in the launcher's list of them
Item {
    id: root

    required property var modelData
    required property var list

    readonly property string workspace: {
        const name = root.modelData?.workspace ?? "";
        return name.startsWith("special:") ? Hypr.trimWsName(name) : Tr.tr("Workspace %1").arg(name);
    }

    function onClicked(): void {
        root.list.screenState.launcher = false;
        ClosedWindows.reopen(root.modelData);
    }

    implicitHeight: Tokens.sizes.launcher.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: root.onClicked()
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.margins: Tokens.padding.small

        IconImage {
            id: icon

            asynchronous: true
            source: Quickshell.iconPath(root.modelData?.entry?.icon ?? "", "image-missing")
            implicitSize: parent.height * 0.8

            anchors.verticalCenter: parent.verticalCenter
        }

        Item {
            anchors.left: icon.right
            anchors.right: parent.right
            anchors.leftMargin: Tokens.spacing.medium
            anchors.verticalCenter: icon.verticalCenter

            implicitHeight: name.implicitHeight + details.implicitHeight

            StyledText {
                id: name

                anchors.left: parent.left
                anchors.right: parent.right
                text: root.modelData?.name ?? ""
                font: Tokens.font.body.medium
                elide: Text.ElideRight
            }

            StyledText {
                id: details

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: name.bottom
                text: [root.workspace, root.modelData?.title].filter(Boolean).join(" · ")
                font: Tokens.font.body.small
                color: Colours.palette.outline
                elide: Text.ElideRight
            }
        }
    }
}
