pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services

Item {
    id: root

    required property Item wallpaper
    property Item blurredWallpaper: null
    required property real absX
    required property real absY

    property real clockScale: Config.background.desktopClock.scale
    readonly property bool bgEnabled: Config.background.desktopClock.background.enabled
    readonly property bool blurEnabled: bgEnabled && Config.background.desktopClock.background.blur && PowerSaving.blur && PowerSaving.transparency
    readonly property bool invertColors: Config.background.desktopClock.invertColors
    readonly property bool useLightSet: (Colours.mode === Colours.Light) ? !invertColors : invertColors
    readonly property color safePrimary: useLightSet ? Colours.palette.primaryContainer : Colours.palette.primary
    readonly property color safeSecondary: useLightSet ? Colours.palette.secondaryContainer : Colours.palette.secondary
    readonly property color safeTertiary: useLightSet ? Colours.palette.tertiaryContainer : Colours.palette.tertiary

    implicitWidth: layout.implicitWidth + (Tokens.padding.large * 4 * root.clockScale)
    implicitHeight: layout.implicitHeight + (Tokens.padding.extraLargeIncreased * root.clockScale)

    Item {
        id: clockContainer

        anchors.fill: parent

        // Bare-text clock uses a MultiEffect shadow layer; plated clock uses RectangularShadow
        layer.enabled: !root.bgEnabled && Config.background.desktopClock.shadow.enabled && PowerSaving.shadows
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "black"
            shadowOpacity: Config.background.desktopClock.shadow.opacity
            shadowBlur: Config.background.desktopClock.shadow.blur
        }

        RectangularShadow {
            z: -1
            anchors.fill: parent
            visible: root.bgEnabled && Config.background.desktopClock.shadow.enabled && PowerSaving.shadows
            radius: backgroundPlate.radius
            color: Qt.alpha("black", Config.background.desktopClock.shadow.opacity)
            blur: Math.max(1, Config.background.desktopClock.shadow.blur * 32)
        }

        Loader {
            anchors.fill: parent
            active: root.blurEnabled && root.blurredWallpaper !== null

            sourceComponent: RoundedMask {
                readonly property real wallW: Math.max(1, root.wallpaper?.width ?? 1)
                readonly property real wallH: Math.max(1, root.wallpaper?.height ?? 1)

                source: root.blurredWallpaper
                sourceRect: Qt.rect(root.absX / wallW, root.absY / wallH, root.width / wallW, root.height / wallH)
                topLeftRadius: backgroundPlate.radius
                topRightRadius: backgroundPlate.radius
                bottomRightRadius: backgroundPlate.radius
                bottomLeftRadius: backgroundPlate.radius
            }
        }

        Loader {
            asynchronous: true
            anchors.fill: parent
            active: root.blurEnabled && root.blurredWallpaper === null

            sourceComponent: MultiEffect {
                source: capture
                maskSource: backgroundPlate
                maskEnabled: true
                blurEnabled: true
                blur: 1
                blurMax: 64
                autoPaddingEnabled: false

                // A child, so it lets go of the window. In place under `source` it never did once unloaded, and
                // the shell crashed when the monitor went away
                ShaderEffectSource {
                    id: capture

                    anchors.fill: parent
                    visible: false
                    sourceItem: root.wallpaper
                    sourceRect: Qt.rect(root.absX, root.absY, root.width, root.height)
                }
            }
        }

        StyledRect {
            id: backgroundPlate

            visible: root.bgEnabled
            anchors.fill: parent
            radius: Tokens.rounding.extraLarge * root.clockScale
            opacity: PowerSaving.transparency ? Config.background.desktopClock.background.opacity : 1
            color: Colours.palette.surface

            layer.enabled: root.blurEnabled && root.blurredWallpaper === null
        }

        RowLayout {
            id: layout

            anchors.centerIn: parent
            spacing: Tokens.spacing.large * root.clockScale

            RowLayout {
                spacing: Tokens.spacing.small

                StyledText {
                    text: Time.hourStr
                    font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * 3 * root.clockScale).weight(Font.Bold).build()
                    color: root.safePrimary
                }

                StyledText {
                    text: ":"
                    font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * 3 * root.clockScale).build()
                    color: root.safeTertiary
                    opacity: 0.8
                    Layout.topMargin: -Tokens.padding.large * 1.5 * root.clockScale
                }

                StyledText {
                    text: Time.minuteStr
                    font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * 3 * root.clockScale).weight(Font.Bold).build()
                    color: root.safeSecondary
                }

                Loader {
                    asynchronous: true
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: Tokens.padding.large * 1.4 * root.clockScale

                    active: Units.twelveHourClock
                    visible: active

                    sourceComponent: StyledText {
                        text: Time.amPmStr
                        font: Tokens.font.clock.size(Tokens.font.title.medium.pointSize * root.clockScale).build()
                        color: root.safeSecondary
                    }
                }
            }

            StyledRect {
                Layout.fillHeight: true
                Layout.preferredWidth: 4 * root.clockScale
                Layout.topMargin: Tokens.spacing.large * root.clockScale
                Layout.bottomMargin: Tokens.spacing.large * root.clockScale
                radius: Tokens.rounding.full
                color: root.safePrimary
                opacity: 0.8
            }

            ColumnLayout {
                spacing: 0

                StyledText {
                    text: Time.format("MMMM").toUpperCase()
                    font: Tokens.font.clock.size(Tokens.font.title.medium.pointSize * root.clockScale).letterSpacing(4).weight(Font.Bold).build()
                    color: root.safeSecondary
                }

                StyledText {
                    text: Time.format("dd")
                    font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * root.clockScale).letterSpacing(2).weight(Font.Medium).build()
                    color: root.safePrimary
                }

                StyledText {
                    text: Time.format("dddd")
                    font: Tokens.font.clock.size(Tokens.font.body.large.pointSize * root.clockScale).letterSpacing(2).build()
                    color: root.safeSecondary
                }
            }
        }
    }

    Behavior on clockScale {
        Anim {}
    }

    Behavior on implicitWidth {
        Anim {
            type: Anim.StandardSmall
        }
    }
}
