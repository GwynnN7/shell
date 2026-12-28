pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    required property real nonAnimWidth
    required property ScreenState screenState
    required property var tabs

    readonly property alias count: bar.count
    readonly property int openIndex: Math.max(0, Math.min(root.screenState.dashboardTab, bar.count - 1))
    readonly property Item openTab: bar.count > 0 ? bar.itemAt(openIndex) : null

    implicitHeight: bar.implicitHeight + bar.anchors.topMargin + indicator.implicitHeight + indicator.anchors.topMargin + separator.implicitHeight

    TabBar {
        id: bar

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: Tokens.sizes.dashboard.tabIndicatorSpacing

        // NOTE(fork): only ever told which tab is open, never asked: it moves its own index along when
        // tabs are added or removed before it, which is not the user going to another tab
        currentIndex: root.screenState.dashboardTab

        implicitHeight: contentHeight
        background: null
        // NOTE(fork): a ListView over the bar's tabs rather than a Repeater in a RowLayout. The
        // Repeater never drew a tab added after the bar was built: one switched off and on again
        // in settings came back listed, laid out and "visible", and the space stayed empty
        contentItem: ListView {
            model: bar.contentModel
            orientation: ListView.Horizontal
            interactive: false
            spacing: 0
            currentIndex: 0
            implicitHeight: currentItem?.implicitHeight ?? 0
        }

        Repeater {
            // NOTE(fork): by position, so a reorder only changes what each tab says. The bar does not
            // keep up with tabs that are moved. A list of positions rather than how many there are, as
            // a new number makes every tab again, and the bar goes back to its first while it does
            model: ScriptModel {
                values: root.tabs.map((_, i) => i)
            }

            delegate: Tab {
                required property int modelData

                iconName: root.tabs[modelData]?.iconName ?? ""
                text: root.tabs[modelData]?.text ?? ""
            }
        }
    }

    Item {
        id: indicator

        anchors.top: bar.bottom
        anchors.topMargin: 5

        implicitWidth: {
            const tab = root.openTab;
            if (tab)
                return tab.implicitWidth;
            const width = (root.nonAnimWidth - bar.spacing * (bar.count - 1)) / bar.count;
            return width;
        }
        implicitHeight: 3

        x: {
            const tab = root.openTab;
            const width = (root.nonAnimWidth - bar.spacing * (bar.count - 1)) / bar.count;
            const tabWidth = tab?.implicitWidth ?? width;
            return width * root.openIndex + (width - tabWidth) / 2;
        }

        clip: true

        StyledRect {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            implicitHeight: parent.implicitHeight * 2

            color: Colours.palette.primary
            radius: Tokens.rounding.full
        }

        Behavior on x {
            Anim {}
        }

        Behavior on implicitWidth {
            Anim {}
        }
    }

    StyledRect {
        id: separator

        anchors.top: indicator.bottom
        anchors.left: parent.left
        anchors.right: parent.right

        implicitHeight: 1
        color: Colours.palette.outlineVariant
    }

    component Tab: TabButton {
        id: tab

        required property string iconName
        readonly property bool current: TabBar.index === root.openIndex

        // Uniform width across all tabs
        width: bar.count > 0 ? (bar.width - bar.spacing * (bar.count - 1)) / bar.count : implicitWidth
        implicitWidth: implicitContentWidth
        implicitHeight: implicitContentHeight
        background: null

        contentItem: CustomMouseArea {
            id: mouse

            function onWheel(event: WheelEvent): void {
                if (event.angleDelta.y < 0)
                    root.screenState.dashboardTab = Math.min(root.screenState.dashboardTab + 1, bar.count - 1);
                else if (event.angleDelta.y > 0)
                    root.screenState.dashboardTab = Math.max(root.screenState.dashboardTab - 1, 0);
            }

            implicitWidth: Math.max(icon.width, label.width)
            implicitHeight: icon.height + label.height

            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor

            onPressed: root.screenState.dashboardTab = tab.TabBar.index

            StateLayer {
                id: stateLayer

                anchors.fill: undefined
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: parent.height + Tokens.sizes.dashboard.tabIndicatorSpacing * 2

                radius: Tokens.rounding.medium
                color: tab.current ? Colours.palette.primary : Colours.palette.onSurface
                onClicked: root.screenState.dashboardTab = tab.TabBar.index
            }

            MaterialIcon {
                id: icon

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: label.top

                text: tab.iconName
                color: tab.current ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                fill: tab.current ? 1 : 0
                fontStyle: Tokens.font.icon.medium

                Behavior on fill {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }

            StyledText {
                id: label

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom

                text: tab.text
                color: tab.current ? Colours.palette.primary : Colours.palette.onSurfaceVariant
            }
        }
    }
}
