import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the system-wide equalizer plugin's details, moved here from the Audio page. The bands
// themselves are tuned in the dashboard's media tab; all this has to say is what applies them,
// and whether that is actually running, since installing it before that does nothing audible
ColumnLayout {
    id: root

    readonly property bool easyEffects: Equalizer.usesEasyEffects
    readonly property var backend: root.easyEffects ? EasyEffects : Equalizer

    spacing: Tokens.spacing.extraSmall / 2

    onEasyEffectsChanged: {
        if (root.easyEffects)
            EasyEffects.refresh();
    }

    Component.onCompleted: {
        EasyEffects.checkInstalled();
        if (root.easyEffects)
            EasyEffects.refresh();
    }

    SectionHeader {
        text: Tr.tr("Status")
    }

    PluginStatus {
        first: true
        last: true
        icon: root.backend.ready ? "check_circle" : "error"
        colour: root.backend.ready ? Colours.palette.tertiary : Colours.palette.error
        headline: root.backend.ready ? Tr.tr("Running") : root.backend.status
        text: {
            if (root.backend.ready)
                return Tr.tr("Tune the bands and pick a preset from the equalizer button in the dashboard's media tab.");
            if (root.easyEffects)
                return EasyEffects.hint;
            return Tr.tr("Copy assets/pipewire/caelestia-eq.conf to ~/.config/pipewire/pipewire.conf.d and restart PipeWire.");
        }
    }

    SectionHeader {
        text: Tr.tr("Settings")
    }

    ToggleRow {
        first: true
        last: true
        text: Tr.tr("Use EasyEffects")
        subtext: EasyEffects.installed || root.easyEffects ? Tr.tr("Drive the equalizer in EasyEffects' output chain instead of the shell's own") : Tr.tr("EasyEffects is not installed")
        // Still there to switch back with if EasyEffects has since been uninstalled
        disabled: !EasyEffects.installed && !root.easyEffects
        checked: root.easyEffects
        onToggled: GlobalConfig.services.equalizerBackend = checked ? EqualizerBackend.EasyEffects : EqualizerBackend.PipeWire
    }
}
