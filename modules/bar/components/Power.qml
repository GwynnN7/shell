import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

Item {
    id: root

    required property ScreenState screenState
    // The session menu turns this into its own badge where it stands
    readonly property alias glyph: icon

    implicitWidth: icon.implicitHeight + Tokens.padding.small
    implicitHeight: icon.implicitHeight

    StateLayer {
        // Cursed workaround to make the height larger than the parent
        anchors.fill: undefined
        anchors.centerIn: parent
        implicitWidth: implicitHeight
        implicitHeight: icon.implicitHeight + Tokens.padding.small
        radius: Tokens.rounding.full
        onClicked: root.screenState.session = !root.screenState.session
    }

    MaterialIcon {
        id: icon

        anchors.centerIn: parent

        text: "power_settings_new"
        color: Colours.palette.error
        fontStyle: Tokens.font.icon.builders.small.weight(Font.Bold).build()
    }
}
