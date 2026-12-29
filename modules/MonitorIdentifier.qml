pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.services

Variants {
    id: root

    readonly property bool active: Monitors.identifying

    model: Quickshell.screens

    Scope {
        id: scope

        required property ShellScreen modelData
        property bool windowActive: root.active

        Connections {
            function onActiveChanged(): void {
                if (root.active)
                    scope.windowActive = true;
            }

            target: root
        }

        LazyLoader {
            id: loader

            active: scope.windowActive

            StyledWindow {
                id: win

                readonly property var monitor: Hypr.monitorFor(scope.modelData)
                readonly property var monitorData: Hyprctl.monitors.find(m => m.id == monitor?.id)

                screen: scope.modelData
                name: "monitor-identifier"
                visible: true

                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.exclusionMode: ExclusionMode.Ignore

                anchors.top: true
                anchors.bottom: true
                anchors.left: true
                anchors.right: true

                // Click anywhere on the overlay to dismiss
                MouseArea {
                    anchors.fill: parent
                    onClicked: Monitors.stopIdentification()
                }

                StyledRect {
                    id: identifierRect

                    anchors.centerIn: parent
                    implicitWidth: Tokens.padding.large * 14
                    implicitHeight: Tokens.padding.large * 14
                    radius: Tokens.rounding.large
                    color: Colours.tPalette.surfaceContainer
                    opacity: 0

                    Component.onCompleted: opacity = Qt.binding(() => root.active ? 0.92 : 0)
                    onOpacityChanged: {
                        if (!root.active && opacity <= 0)
                            scope.windowActive = false;
                    }

                    Connections {
                        function onActiveChanged(): void {
                            if (!root.active && identifierRect.opacity <= 0)
                                scope.windowActive = false;
                        }

                        target: root
                    }

                    // Prevent the MouseArea behind from stealing this click
                    MouseArea {
                        anchors.fill: parent
                        onClicked: Monitors.stopIdentification()
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: Tokens.spacing.small

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: win.monitor?.id ?? "?"
                            font.pointSize: 96
                            font.bold: true
                            color: Colours.palette.primary
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: win.monitorData?.name ?? Hyprctl.monitors[win.monitor?.id]?.name ?? ""
                            font: Tokens.font.body.medium
                            color: Colours.palette.onSurfaceVariant
                        }
                    }

                    Behavior on opacity {
                        Anim {}
                    }
                }
            }
        }
    }
}
