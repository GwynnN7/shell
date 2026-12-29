pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.utils

// NOTE(fork): one app's row in a list of app volumes: the stream's name and current level over a
// slider that sets that stream's own volume. Shared by the media tab's drawer and the utilities
// card, so both list the same streams the same way.
ColumnLayout {
    id: root

    required property PwNode modelData

    spacing: Tokens.spacing.extraSmall

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        MaterialIcon {
            text: Icons.getVolumeIcon(root.modelData?.audio?.volume ?? 0, root.modelData?.audio?.muted ?? false)
            color: Colours.palette.onSurfaceVariant
            fontStyle: Tokens.font.icon.small
        }

        StyledText {
            Layout.fillWidth: true
            text: Audio.getStreamName(root.modelData)
            font: Tokens.font.body.small
            elide: Text.ElideRight
        }

        StyledText {
            text: Strings.percentOne(root.modelData?.audio?.volume ?? 0)
            color: (root.modelData?.audio?.volume ?? 0) > 1 ? Colours.palette.tertiary : Colours.palette.outline
            font: Tokens.font.label.small
        }
    }

    MouseArea {
        Layout.fillWidth: true
        implicitHeight: Math.ceil(slider.implicitHeight * slider.handleHeight)
        acceptedButtons: Qt.NoButton

        onWheel: wheel => {
            if (wheel.angleDelta.y === 0 || Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y)) {
                wheel.accepted = false;
                return;
            }
            const step = GlobalConfig.services.audioIncrement;
            const volume = Audio.getStreamVolume(root.modelData);
            Audio.setStreamVolume(root.modelData, volume + (wheel.angleDelta.y > 0 ? step : -step));
        }

        StyledSlider {
            id: slider

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Tokens.padding.medium * 1.5
            handleHeight: 1.75
            radius: Tokens.rounding.small
            to: Math.max(1, GlobalConfig.services.maxVolume)
            value: Math.min(to, root.modelData?.audio?.volume ?? 0)
            onInteraction: v => Audio.setStreamVolume(root.modelData, v * to)
        }
    }
}
