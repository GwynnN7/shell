pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the build watcher plugin's settings, moved here from the Services page. What it
// follows is kept in its own state file rather than the config (services/Builds.qml)
ColumnLayout {
    id: root

    // NOTE(fork): where the builds card and the notch's build bubble look, ordered to match
    // root.buildModes
    readonly property list<MenuItem> buildModeItems: [
        MenuItem {
            text: Tr.trCtx("Auto", "website builds source")
        },
        MenuItem {
            text: Tr.tr("GitHub Actions")
        },
        MenuItem {
            text: Tr.tr("Commit checks")
        }
    ]
    readonly property list<string> buildModes: ["auto", "actions", "checks"]
    property string buildRepoInputText: ""
    property string buildRepoError: ""

    function addBuildRepo(): void {
        const repo = root.buildRepoInputText.trim();
        if (!/^[\w.-]+\/[\w.-]+$/.test(repo)) {
            root.buildRepoError = Tr.tr("Use owner/name");
            return;
        }
        if (!Builds.addRepo(repo)) {
            root.buildRepoError = Tr.tr("%1 is already tracked").arg(repo);
            return;
        }
        root.buildRepoError = "";
        root.buildRepoInputText = "";
        buildRepoInput.clear();
    }

    spacing: Tokens.spacing.extraSmall / 2

    SectionHeader {
        text: Tr.tr("Repositories")
    }

    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.padding.largeIncreased
        Layout.rightMargin: Tokens.padding.largeIncreased
        Layout.bottomMargin: Tokens.spacing.small
        visible: Builds.repos.length === 0
        wrapMode: Text.Wrap
        text: Tr.tr("No repositories tracked. Add one below.")
        color: Colours.palette.outline
        font: Tokens.font.label.small
    }

    Repeater {
        model: Builds.repos

        ConnectedRect {
            id: repoRow

            required property string modelData
            required property int index

            readonly property var state: Builds.stateFor(repoRow.modelData)
            readonly property bool loaded: repoRow.state.fetchedAt > 0

            Layout.fillWidth: true
            first: repoRow.index === 0
            last: false
            implicitHeight: repoLayout.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: repoLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.medium
                spacing: Tokens.spacing.medium

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: repoRow.modelData
                        color: Colours.palette.onSurface
                        font: Tokens.font.body.small
                    }

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: {
                            switch (repoRow.state.error) {
                            case "missing":
                                return Tr.tr("Install the GitHub CLI (`gh`) to follow builds");
                            case "repo":
                                return Tr.tr("Can't find %1, or your GitHub account can't see it").arg(repoRow.modelData);
                            case "auth":
                                return Tr.tr("Sign in with `gh auth login` first");
                            case "network":
                                return Tr.tr("Couldn't reach GitHub");
                            }
                            if (!repoRow.loaded)
                                return Tr.tr("Reading builds…");
                            const latest = Builds.latestOf(repoRow.modelData);
                            if (!latest)
                                return Tr.tr("No builds found yet");
                            return Tr.tr("Last build %1 · %2, %3").arg(Builds.statusLabel(latest).toLowerCase()).arg(latest.source === "checks" ? latest.workflow || Tr.tr("commit checks") : Tr.tr("GitHub Actions")).arg(Builds.agoLabel(latest));
                        }
                        color: repoRow.state.error ? Colours.palette.error : Colours.palette.outline
                        font: Tokens.font.label.small
                    }
                }

                IconButton {
                    icon: "delete"
                    type: IconButton.Text
                    isRound: true
                    inactiveOnColour: Colours.palette.error
                    onClicked: Builds.removeRepo(repoRow.modelData)
                }
            }
        }
    }

    ConnectedRect {
        first: Builds.repos.length === 0
        last: false
        Layout.fillWidth: true
        // SEARCH: github actions cloudflare pages vercel netlify deploy repository build watcher
        searchLabel: Tr.tr("Repository")
        implicitHeight: addRepoLayout.implicitHeight + Tokens.padding.medium * 2

        RowLayout {
            id: addRepoLayout

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Tokens.padding.largeIncreased
            anchors.rightMargin: Tokens.padding.medium
            spacing: Tokens.spacing.medium

            StyledTextField {
                id: buildRepoInput

                Layout.fillWidth: true
                placeholderText: "owner/name"
                verticalPadding: Tokens.padding.small
                text: root.buildRepoInputText

                onTextChanged: {
                    root.buildRepoInputText = text;
                    root.buildRepoError = "";
                }
                onAccepted: root.addBuildRepo()
            }

            IconButton {
                icon: "add"
                type: IconButton.Filled
                disabled: !buildRepoInput.text.trim()
                onClicked: root.addBuildRepo()
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.padding.largeIncreased
        Layout.rightMargin: Tokens.padding.largeIncreased
        visible: root.buildRepoError !== ""
        text: root.buildRepoError
        color: Colours.palette.error
        font: Tokens.font.label.small
    }

    SelectRow {
        last: true
        label: Tr.tr("Builds from")
        subtext: Tr.tr("Auto reads GitHub Actions, and for a site built elsewhere (Cloudflare Pages, Vercel, Netlify) the checks those report on each commit")
        menuItems: root.buildModeItems
        active: root.buildModeItems[Math.max(0, root.buildModes.indexOf(Builds.mode))]
        onSelected: item => Builds.setMode(root.buildModes[root.buildModeItems.indexOf(item)])
    }
}
