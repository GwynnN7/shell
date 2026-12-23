import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services
import qs.modules.background

// NOTE(fork): stands in for the widget of a plugin that is not installed (see PluginWidget.qml)
WidgetCard {
    id: root

    title: Plugins.text(Plugins.find(root.widgetId)?.name ?? root.widgetId)
    icon: Plugins.find(root.widgetId)?.icon ?? "extension_off"

    StyledText {
        Layout.fillWidth: true
        text: Tr.tr("Install the plugin in Settings → Plugins to see this widget")
        color: Colours.palette.onSurfaceVariant
        font: Tokens.font.body.small
        wrapMode: Text.WordWrap
    }
}
