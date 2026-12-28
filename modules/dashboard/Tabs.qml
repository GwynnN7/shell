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

    // NOTE(fork): the desk editor's Dashboard page lets the tabs be dragged into another order, as it
    // does the tiles (DashGrid.qml)
    readonly property bool editing: root.screenState.deskEdit && root.screenState.deskEditPanel === "dashboard"
    readonly property real tabWidth: bar.count > 0 ? (bar.width - bar.spacing * (bar.count - 1)) / bar.count : 0
    readonly property real tabStep: tabWidth + bar.spacing
    // The tab being dragged and how far, and then the same while it settles into its new place
    property bool dragging
    // Whether the others slide as they move aside. Off before a drop: they already are where it puts them
    property bool sliding
    property int dragIndex: -1
    property real dragOffset
    readonly property int dropIndex: dragging && tabStep > 0 ? Math.max(0, Math.min(bar.count - 1, dragIndex + Math.round(dragOffset / tabStep))) : dragIndex

    signal moved(from: int, to: int)

    function startDrag(index: int): void {
        settle.stop();
        root.dragOffset = 0;
        root.dragIndex = index;
        root.sliding = true;
        root.dragging = true;
    }

    function drag(offset: real): void {
        const first = -root.dragIndex * root.tabStep;
        root.dragOffset = Math.max(first, Math.min(first + (bar.count - 1) * root.tabStep, offset));
    }

    // Reordered straight away, the tab then sliding the rest of the way from where it was let go
    function endDrag(): void {
        const from = root.dragIndex;
        const to = root.dropIndex;
        root.sliding = false;
        root.dragging = false;
        root.dragIndex = to;
        root.dragOffset -= (to - from) * root.tabStep;
        if (to !== from)
            root.moved(from, to);
        settle.start();
    }

    function cancelDrag(): void {
        settle.stop();
        root.dragging = false;
        root.dragIndex = -1;
        root.dragOffset = 0;
    }

    onEditingChanged: {
        if (!editing)
            cancelDrag();
    }

    onTabsChanged: {
        if (dragging)
            cancelDrag();
    }

    implicitHeight: bar.implicitHeight + bar.anchors.topMargin + indicator.implicitHeight + indicator.anchors.topMargin + separator.implicitHeight

    Anim {
        id: settle

        type: Anim.FastSpatial
        target: root
        property: "dragOffset"
        to: 0
        onFinished: root.dragIndex = -1
    }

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
            return width * root.openIndex + (width - tabWidth) / 2 + ((tab as Tab)?.shift ?? 0);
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

        // Not while the tabs are being dragged about, when it goes along with its own
        Behavior on x {
            enabled: root.dragIndex < 0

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
        readonly property bool held: TabBar.index === root.dragIndex
        // How far it is from its own place: under the pointer, or out of the way of the one that is
        readonly property real shift: held ? root.dragOffset : aside
        property real aside: {
            const index = TabBar.index;
            if (!root.dragging || held)
                return 0;
            if (index > root.dragIndex && index <= root.dropIndex)
                return -root.tabStep;
            if (index < root.dragIndex && index >= root.dropIndex)
                return root.tabStep;
            return 0;
        }

        // Uniform width across all tabs
        width: bar.count > 0 ? root.tabWidth : implicitWidth
        implicitWidth: implicitContentWidth
        implicitHeight: implicitContentHeight
        background: null
        z: held ? 1 : 0

        transform: Translate {
            x: tab.shift
        }

        Behavior on aside {
            enabled: root.sliding

            Anim {
                type: Anim.FastSpatial
            }
        }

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

            // While editing: an outline, and the whole tab to drag. A click still opens it
            StyledRect {
                anchors.fill: stateLayer
                anchors.leftMargin: Tokens.spacing.extraSmall / 2
                anchors.rightMargin: Tokens.spacing.extraSmall / 2
                visible: root.editing
                radius: Tokens.rounding.medium
                color: moveArea.containsMouse || tab.held ? Qt.alpha(Colours.palette.primary, 0.1) : "transparent"
                border.width: 2
                border.color: moveArea.containsMouse || tab.held ? Colours.palette.primary : Qt.alpha(Colours.palette.outline, 0.6)

                Behavior on color {
                    enabled: root.dragIndex < 0

                    CAnim {}
                }

                Behavior on border.color {
                    enabled: root.dragIndex < 0

                    CAnim {}
                }

                MouseArea {
                    id: moveArea

                    // In the bar, as the tab itself moves along with the pointer
                    property real pressX

                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                    onPressed: e => pressX = mapToItem(bar, e.x, e.y).x

                    onPositionChanged: e => {
                        if (!pressed)
                            return;
                        const offset = mapToItem(bar, e.x, e.y).x - pressX;
                        if (!root.dragging) {
                            if (Math.abs(offset) < 6)
                                return;
                            root.startDrag(tab.TabBar.index);
                        }
                        root.drag(offset);
                    }

                    onReleased: {
                        if (root.dragging)
                            root.endDrag();
                        else
                            root.screenState.dashboardTab = tab.TabBar.index;
                    }

                    onCanceled: root.cancelDrag()
                }
            }
        }
    }
}
