pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.background

// --- Website builds: the GitHub Actions runs of the watched repository, or its host's checks on
// the commits for a site built elsewhere (services/Builds.qml).
// The latest run large with the step it is on, or the latest few as a list. Clicking a run opens
// it on GitHub ---
WidgetCard {
    id: root

    readonly property bool history: root.variant === "history"
    readonly property var latest: Builds.latest

    readonly property string note: {
        if (!Builds.enabled)
            return Tr.tr("Install the build watcher in Settings → Plugins");
        if (Builds.repos.length === 0)
            return Tr.tr("No repositories tracked");
        if (Builds.error === "missing")
            return Tr.tr("Install the GitHub CLI (`gh`) to see builds");
        if (Builds.error === "auth")
            return Tr.tr("Sign in with `gh auth login` to see builds");
        if (Builds.error === "repo") {
            const bad = Builds.repos.find(r => Builds.stateFor(r).error === "repo");
            return bad ? Tr.tr("Can't find %1").arg(bad) : Tr.tr("Can't find a tracked repository");
        }
        if (Builds.error !== "" && !Builds.loaded)
            return Tr.tr("Couldn't reach GitHub. Retrying shortly");
        if (!Builds.loaded)
            return Tr.tr("Reading builds…");
        if (!root.latest)
            return Tr.tr("No builds yet");
        return "";
    }

    function colourFor(run: var): color {
        if (!run || run.status !== "completed")
            return Colours.palette.primary;
        if (Builds.failed(run))
            return Colours.palette.error;
        if (run.conclusion === "success")
            return (Colours.mode === Colours.Light) ? "#1e7a34" : "#7fd99a";
        return Colours.palette.onSurfaceVariant;
    }

    title: Builds.repos.length === 1 ? Builds.repos[0].split("/").pop() : Tr.tr("Website builds")
    icon: "rocket_launch"
    padding: Tokens.padding.largeIncreased

    onClicked: Builds.open(null)

    StyledText {
        Layout.fillWidth: true
        visible: root.note !== ""
        text: root.note
        color: Colours.palette.onSurfaceVariant
        font: Tokens.font.body.small
        wrapMode: Text.WordWrap
    }

    // Latest: the run's state large, what it is building and how far along
    RowLayout {
        Layout.fillWidth: true
        visible: root.latest !== null && !root.history
        spacing: Tokens.spacing.medium

        StyledRect {
            implicitWidth: 48
            implicitHeight: 48
            radius: Tokens.rounding.full
            color: Qt.alpha(root.colourFor(root.latest), 0.16)

            MaterialIcon {
                id: bigIcon

                anchors.centerIn: parent
                text: Builds.statusIcon(root.latest)
                color: root.colourFor(root.latest)
                fill: 1
                fontStyle: Tokens.font.icon.medium

                RotationAnimator on rotation {
                    running: Builds.running && PowerSaving.animations
                    loops: Animation.Infinite
                    from: 0
                    to: 360
                    duration: 1200
                }

                Binding {
                    target: bigIcon
                    property: "rotation"
                    value: 0
                    when: !Builds.running
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: Builds.statusLabel(root.latest)
                color: root.colourFor(root.latest)
                font: Tokens.font.title.small
            }

            StyledText {
                Layout.fillWidth: true
                text: root.latest ? (Builds.repos.length > 1 ? `${root.latest.repo.split("/").pop()} · ${root.latest.title}` : root.latest.title) : ""
                color: Colours.palette.onSurface
                font: Tokens.font.body.small
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: {
                    const parts = [];
                    if (Builds.running && Builds.currentStep)
                        parts.push(Builds.currentStep);
                    parts.push(Builds.running ? Builds.durationLabel(root.latest) : Builds.agoLabel(root.latest));
                    if (root.latest?.failedIn)
                        parts.unshift(root.latest.failedIn);
                    if (root.latest?.branch)
                        parts.push(root.latest.branch);
                    return parts.filter(p => p).join(" · ");
                }
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.label.small
                elide: Text.ElideRight
            }
        }
    }

    // How far the run in progress has likely got, against how long one usually takes
    StyledRect {
        Layout.fillWidth: true
        visible: Builds.running && Builds.progress >= 0 && !root.history
        implicitHeight: 6
        radius: Tokens.rounding.full
        color: Colours.palette.surfaceContainerHighest

        StyledRect {
            width: parent.width * Math.max(0, Builds.progress)
            height: parent.height
            radius: Tokens.rounding.full
            color: Colours.palette.primary

            Behavior on width {
                Anim {
                    type: Anim.DefaultSpatial
                }
            }
        }
    }

    // History: the latest few, one row each
    Repeater {
        model: root.history ? Builds.runs.slice(0, 5) : []

        StyledRect {
            id: runRow

            required property var modelData

            Layout.fillWidth: true
            implicitHeight: rowLayout.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.medium
            color: rowHover.hovered ? Qt.alpha(Colours.palette.onSurface, 0.06) : "transparent"

            HoverHandler {
                id: rowHover

                cursorShape: Qt.PointingHandCursor
            }

            TapHandler {
                onTapped: Builds.open(runRow.modelData)
            }

            RowLayout {
                id: rowLayout

                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.small
                anchors.rightMargin: Tokens.padding.small
                spacing: Tokens.spacing.small

                MaterialIcon {
                    text: Builds.statusIcon(runRow.modelData)
                    color: root.colourFor(runRow.modelData)
                    fill: 1
                    fontStyle: Tokens.font.icon.small
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Builds.repos.length > 1 ? `${runRow.modelData.repo.split("/").pop()} · ${runRow.modelData.title}` : runRow.modelData.title
                    color: Colours.palette.onSurface
                    font: Tokens.font.body.small
                    elide: Text.ElideRight
                }

                StyledText {
                    text: runRow.modelData.status === "completed" ? Builds.agoLabel(runRow.modelData) : Builds.durationLabel(runRow.modelData)
                    color: Colours.palette.onSurfaceVariant
                    font: Tokens.font.label.small
                }
            }
        }
    }
}
