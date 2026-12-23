import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// NOTE(fork): what the bar's build ring has no room for. Hovering the ring opens this where the
// download ring's own panel opens, with what the notch's bubble says: which commit is building, the
// step it is on or how it went, and the same two buttons.
ColumnLayout {
    id: root

    readonly property var run: Builds.latest
    readonly property bool running: Builds.running
    readonly property bool failed: Builds.failed(root.run)

    // A commit's subject can be any length, so it gets a budget and elides
    readonly property int nameWidth: 240

    readonly property string status: {
        const parts = [Builds.statusLabel(root.run)];
        if (root.running && Builds.currentStep)
            parts.push(Builds.currentStep);
        if (root.run?.failedIn)
            parts.push(root.run.failedIn);
        const took = Builds.durationLabel(root.run);
        if (took)
            parts.push(took);
        // TRANSLATORS: separates the parts of a build's status, e.g. "Building · Deploy · 2 min"
        return parts.join(Tr.trCtx(" · ", "separates status fields"));
    }

    spacing: Tokens.spacing.small

    StyledText {
        Layout.maximumWidth: root.nameWidth
        text: root.run?.repo ?? Builds.repo
        color: Colours.palette.onSurfaceVariant
        font: Tokens.font.label.medium
        elide: Text.ElideRight
    }

    StyledText {
        Layout.maximumWidth: root.nameWidth
        text: root.run?.title || Tr.tr("Build")
        color: Colours.palette.onSurface
        font: Tokens.font.label.large
        elide: Text.ElideRight
    }

    StyledProgressBar {
        Layout.fillWidth: true
        Layout.preferredWidth: 180
        Layout.topMargin: Tokens.spacing.extraSmall
        visible: root.running
        // Nothing to judge the length by sits empty rather than pretending to be part way through
        value: Math.max(0, Builds.progress)
        fgColour: Colours.palette.primary
    }

    StyledText {
        Layout.maximumWidth: root.nameWidth
        text: root.status
        color: root.failed ? Colours.palette.error : Colours.palette.onSurfaceVariant
        font: Tokens.font.label.small
        elide: Text.ElideRight
    }

    RowLayout {
        Layout.topMargin: Tokens.spacing.extraSmall
        spacing: Tokens.spacing.small

        TextButton {
            text: Tr.tr("Open")
            type: TextButton.Tonal
            onClicked: Builds.open(null)
        }

        TextButton {
            text: Tr.tr("Dismiss")
            type: TextButton.Text
            onClicked: Builds.dismiss()
        }
    }
}
