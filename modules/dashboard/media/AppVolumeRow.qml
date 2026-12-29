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
    property bool listScrolling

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
        id: wheelArea

        property int scrollAccumulated: 0

        Layout.fillWidth: true
        implicitHeight: Math.ceil(slider.implicitHeight * slider.handleHeight)
        acceptedButtons: Qt.NoButton

        onWheel: wheel => {
            if (root.listScrolling) {
                wheelArea.scrollAccumulated = 0;
                wheel.accepted = false;
                return;
            }
            const dx = wheel.angleDelta.x !== 0 ? wheel.angleDelta.x : wheel.pixelDelta.x * 8;
            const dy = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.pixelDelta.y * 8;
            if (dy === 0 || Math.abs(dx) > Math.abs(dy)) {
                wheelArea.scrollAccumulated = 0;
                wheel.accepted = false;
                return;
            }
            if (Math.sign(dy) !== Math.sign(wheelArea.scrollAccumulated))
                wheelArea.scrollAccumulated = 0;
            wheelArea.scrollAccumulated += dy;
            const steps = Math.trunc(wheelArea.scrollAccumulated / 120);
            if (steps === 0)
                return;
            wheelArea.scrollAccumulated -= steps * 120;
            const step = GlobalConfig.services.audioIncrement;
            const volume = Audio.getStreamVolume(root.modelData);
            Audio.setStreamVolume(root.modelData, volume + steps * step);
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
