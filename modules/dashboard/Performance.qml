pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services
import qs.modules.dashboard.performance

Item {
    id: root

    required property ShellScreen screen

    property bool current: true
    property bool processesExpanded
    readonly property bool processesActive: current && processesExpanded
    readonly property ScreenState screenState: ShellState.forScreen(screen)

    readonly property bool buttonOnRight: PerformancePrefs.corner.endsWith("Right")
    readonly property bool buttonAtBottom: PerformancePrefs.corner.startsWith("bottom")
    // The battery card, always the last card on the right in either layout, has an empty top right corner, so
    // the button can sit inside it whenever it is shown
    readonly property bool buttonInBatteryCorner: !root.buttonAtBottom && root.buttonOnRight && UPower.displayDevice.isLaptopBattery && Config.dashboard.performance.showBattery
    readonly property real cardHeight: placeholder.active ? placeholder.implicitHeight + Tokens.padding.extraLarge * 2 : content.implicitHeight
    readonly property real processListHeight: Math.round(Math.max(150, Math.min(340, screen.height - content.implicitHeight - 320)))

    implicitWidth: Math.ceil(placeholder.active ? Tokens.sizes.dashboard.perfPlaceholderWidth : Math.max(content.implicitWidth, processesExpanded ? processList.implicitWidth : 0))
    implicitHeight: Math.ceil(root.cardHeight + (processesExpanded ? Tokens.spacing.small + processList.implicitHeight : 0))

    onProcessesActiveChanged: {
        if (screenState)
            screenState.processList = processesActive;
    }
    Component.onDestruction: {
        if (screenState)
            screenState.processList = false;
    }

    // A small control over the chosen corner of the cards, like the media tab's equalizer button.
    // On a laptop with the battery card shown, the top right corner is its empty corner
    IconButton {
        id: processesButton

        x: root.buttonOnRight ? root.width - width - Tokens.padding.medium : Tokens.padding.medium
        y: root.buttonAtBottom ? root.cardHeight - height - Tokens.padding.medium : Tokens.padding.medium
        z: 10
        icon: "list_alt"
        type: root.processesExpanded ? IconButton.Filled : IconButton.Tonal
        isToggle: true
        checked: root.processesExpanded
        // The battery card is drawn in the secondary colours, the same ones a tonal button uses, so on it the
        // idle button takes the primary ones instead. Opened, it is filled with primary either way
        inactiveColour: root.buttonInBatteryCorner ? Colours.palette.primaryContainer : Colours.palette.secondaryContainer
        inactiveOnColour: root.buttonInBatteryCorner ? Colours.palette.onPrimaryContainer : Colours.palette.onSecondaryContainer
        onClicked: root.processesExpanded = !root.processesExpanded
    }

    Loader {
        id: placeholder

        anchors.centerIn: parent
        active: !Config.dashboard.performance.showCpu && !(Config.dashboard.performance.showGpu && Gpu.type !== GpuType.None) && !Config.dashboard.performance.showMemory && !Config.dashboard.performance.showStorage && !Config.dashboard.performance.showNetwork && !(UPower.displayDevice.isLaptopBattery && Config.dashboard.performance.showBattery)
        asynchronous: true

        sourceComponent: ColumnLayout {
            spacing: Tokens.spacing.medium

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: "tune"
                fontStyle: Tokens.font.icon.builders.extraLarge.scale(2).build()
                color: Colours.palette.onSurfaceVariant
            }

            StyledText {
                Layout.topMargin: -Tokens.spacing.small
                Layout.alignment: Qt.AlignHCenter
                text: Tr.tr("No widgets enabled")
                font: Tokens.font.title.large
                color: Colours.palette.onSurface
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Tr.tr("Enable widgets in the dashboard settings")
                font: Tokens.font.body.small
                color: Colours.palette.onSurfaceVariant
            }
        }
    }

    Loader {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        visible: !placeholder.active
        // ResourceHistory is off when the graph view is disabled or paused by Power Saver
        sourceComponent: ResourceHistory.enabled ? graphLayout : classicLayout
    }

    ProcessList {
        id: processList

        // Under the card, or under the placeholder while that is what is showing
        anchors.top: placeholder.active ? placeholder.bottom : content.bottom
        anchors.topMargin: Tokens.spacing.small
        width: root.implicitWidth
        height: root.processesExpanded ? implicitHeight : 0
        visible: root.processesExpanded
        active: root.processesActive
        maxListHeight: root.processListHeight
    }

    // CPU, GPU, memory, network and storage combined into one graph card
    Component {
        id: graphLayout

        RowLayout {
            spacing: Tokens.spacing.medium

            WrappedLoader {
                id: graphCard

                active: Config.dashboard.performance.showCpu || (Config.dashboard.performance.showGpu && Gpu.type !== GpuType.None) || Config.dashboard.performance.showMemory || Config.dashboard.performance.showNetwork || Config.dashboard.performance.showStorage
                sourceComponent: ResourceGraph {
                    active: root.current
                }
            }

            WrappedLoader {
                Layout.fillWidth: !graphCard.active
                active: UPower.displayDevice.isLaptopBattery && Config.dashboard.performance.showBattery
                sourceComponent: BatteryTank {}
            }
        }
    }

    // The original Caelestia layout
    Component {
        id: classicLayout

        RowLayout {
            spacing: Tokens.spacing.medium

            ColumnLayout {
                id: mainColumn

                Layout.fillWidth: true
                spacing: Tokens.spacing.medium

                RowLayout {
                    spacing: Tokens.spacing.medium
                    visible: cpuCard.active || gpuCard.active

                    WrappedLoader {
                        id: cpuCard

                        active: Config.dashboard.performance.showCpu

                        sourceComponent: HeroCard {
                            icon: "memory"
                            label: Tr.tr("CPU")
                            subLabel: Cpu.name
                            usage: Cpu.percentage
                            temperature: Cpu.temperature
                            accent: Colours.palette.primary

                            ServiceRef {
                                service: Cpu
                            }
                        }
                    }

                    WrappedLoader {
                        id: gpuCard

                        active: Config.dashboard.performance.showGpu && Gpu.type !== GpuType.None

                        sourceComponent: HeroCard {
                            icon: "desktop_windows"
                            label: Tr.tr("GPU")
                            subLabel: Gpu.name || (Gpu.detecting ? Tr.tr("Detecting GPU...") : Tr.trCtx("None", "GPU name"))
                            usage: Gpu.percentage
                            temperature: Gpu.temperature
                            accent: Colours.palette.secondary

                            ServiceRef {
                                service: Gpu
                            }
                        }
                    }
                }

                RowLayout {
                    spacing: Tokens.spacing.medium
                    visible: storageCard.active || networkCard.active || memoryCard.active

                    WrappedLoader {
                        id: storageCard

                        active: Config.dashboard.performance.showStorage
                        sourceComponent: StorageCard {}
                    }

                    WrappedLoader {
                        id: networkCard

                        active: Config.dashboard.performance.showNetwork
                        sourceComponent: NetworkCard {
                            active: root.current
                        }
                    }

                    WrappedLoader {
                        id: memoryCard

                        active: Config.dashboard.performance.showMemory
                        sourceComponent: MemoryCard {}
                    }
                }
            }

            WrappedLoader {
                Layout.fillWidth: false
                active: UPower.displayDevice.isLaptopBattery && Config.dashboard.performance.showBattery
                sourceComponent: BatteryTank {}
            }
        }
    }

    component WrappedLoader: Loader {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: active
    }
}
