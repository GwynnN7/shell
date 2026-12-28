pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services
import qs.utils

// NOTE(fork): one app's column in a vertical app volumes layout: the level as a percentage,
// a vertical slider for it and the app's name. Shared by the media tab's drawer and the
// utilities card, reporting the level as it moves so the parent can write it to that stream.
ColumnLayout {
    id: root

    required property PwNode modelData
    // Scales track and handle thickness to fill wide containers such as the media tab drawer
    property bool wide

    readonly property real volume: root.modelData?.audio?.volume ?? 0
    readonly property real maxVolume: Math.max(1, GlobalConfig.services.maxVolume)
    readonly property real ratio: Math.max(0, Math.min(1, root.volume / root.maxVolume))
    readonly property real trackWidth: root.wide ? Math.max(10, Math.min(18, Math.round(trackArea.width * 0.10))) : Tokens.padding.extraSmall
    readonly property real handleGap: root.wide ? Tokens.spacing.extraSmall : 0
    readonly property real knobHeight: root.wide ? 4 : 10
    readonly property real knobTop: Math.round((1 - root.ratio) * Math.max(0, trackArea.height - root.knobHeight))
    readonly property real knobMiddle: root.knobTop + root.knobHeight / 2

    signal moved(real volume)

    // Where the pointer is, as a level: the handle travels between the ends of the track rather
    // than running off it, so the ends are reached with the pointer just inside the track
    function volumeAt(y: real): real {
        const travel = trackArea.height - root.knobHeight;
        if (travel <= 0)
            return root.volume;
        return Math.max(0, Math.min(1, 1 - (y - root.knobHeight / 2) / travel)) * root.maxVolume;
    }

    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.preferredWidth: 0
    Layout.minimumWidth: 40
    spacing: root.wide ? Tokens.spacing.small : Tokens.spacing.extraSmall

    StyledText {
        Layout.alignment: Qt.AlignHCenter
        Layout.bottomMargin: root.wide ? Tokens.spacing.extraSmall : 0
        text: Strings.percentOne(root.volume)
        color: root.volume > 1 ? Colours.palette.tertiary : Colours.palette.primary
        font: Tokens.font.label.small
        animate: true
    }

    Item {
        id: trackArea

        Layout.fillWidth: true
        Layout.fillHeight: true

        StyledRect {
            id: inactiveTrack

            readonly property real trackBottom: root.wide ? Math.max(0, knob.y - root.handleGap) : trackArea.height

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            width: root.trackWidth
            height: trackBottom
            visible: height > 0
            radius: root.wide ? Tokens.rounding.small : width / 2
            bottomLeftRadius: root.wide ? Tokens.rounding.extraSmall / 2 : width / 2
            bottomRightRadius: root.wide ? Tokens.rounding.extraSmall / 2 : width / 2
            color: root.wide ? Colours.palette.secondaryContainer : Colours.tPalette.surfaceContainerHighest
        }

        StyledRect {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 4
            width: 4
            height: 4
            radius: Tokens.rounding.full
            color: Colours.palette.primary
            visible: root.wide && inactiveTrack.height > 12
        }

        StyledRect {
            readonly property real fillTop: root.wide ? Math.min(trackArea.height, knob.y + knob.height + root.handleGap) : root.knobMiddle

            anchors.horizontalCenter: parent.horizontalCenter
            y: fillTop
            width: root.trackWidth
            height: Math.max(0, trackArea.height - fillTop)
            visible: height > 0
            radius: root.wide ? Tokens.rounding.small : width / 2
            topLeftRadius: root.wide ? Tokens.rounding.extraSmall / 2 : width / 2
            topRightRadius: root.wide ? Tokens.rounding.extraSmall / 2 : width / 2
            color: Colours.palette.primary
        }

        StyledRect {
            id: knob

            anchors.horizontalCenter: parent.horizontalCenter
            y: root.knobTop
            width: root.wide ? root.trackWidth + (area.pressed ? 14 : 10) : 20
            height: root.knobHeight
            radius: height / 2
            color: root.enabled ? Colours.palette.primary : Colours.tPalette.surfaceContainerHighest
            scale: !root.wide && (area.pressed || area.containsMouse) ? 1.15 : 1

            Behavior on width {
                enabled: root.wide

                Anim {
                    type: Anim.FastSpatial
                }
            }

            Behavior on scale {
                Anim {}
            }

            Behavior on y {
                enabled: !area.pressed

                Anim {}
            }
        }

        MouseArea {
            id: area

            anchors.fill: parent
            anchors.leftMargin: -Tokens.spacing.small
            anchors.rightMargin: -Tokens.spacing.small
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.PointingHandCursor

            onPressed: mouse => root.moved(root.volumeAt(mouse.y))
            onPositionChanged: mouse => {
                if (pressed)
                    root.moved(root.volumeAt(mouse.y));
            }
            onWheel: wheel => {
                if (wheel.angleDelta.y === 0 || Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y)) {
                    wheel.accepted = false;
                    return;
                }
                const step = GlobalConfig.services.audioIncrement;
                root.moved(Math.max(0, Math.min(root.maxVolume, root.volume + (wheel.angleDelta.y > 0 ? step : -step))));
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        Layout.preferredWidth: 0
        Layout.topMargin: root.wide ? Tokens.spacing.extraSmall : 0
        horizontalAlignment: Text.AlignHCenter
        text: Audio.getStreamName(root.modelData)
        color: Colours.palette.onSurfaceVariant
        font: Tokens.font.label.small
        elide: Text.ElideRight
    }
}
