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

// NOTE(fork): the scheduling rule that stops ananicy running the shell as a background daemon, as
// the shell priority fix plugin's details. See services/Scheduling.qml for what it reads and runs.
ColumnLayout {
    id: root

    // Only worth showing once the check has actually run
    readonly property bool conflictVisible: Scheduling.checked && Scheduling.conflict !== ""

    // Running fast already, but not because of this rule - something else set it, so it will not
    // survive a restart. Worth saying, rather than calling the shell a background daemon when the
    // priority plainly says otherwise
    readonly property bool fastButUnruled: Scheduling.available && !Scheduling.ruleInstalled && Scheduling.nice <= Scheduling.targetNice

    readonly property string headline: {
        if (!Scheduling.checked)
            return Tr.tr("Checking…");
        if (!Scheduling.available)
            return Tr.tr("Nothing to fix here");
        if (Scheduling.pendingRestart)
            return Tr.tr("Applied, waiting on a restart");
        if (Scheduling.applied)
            return Tr.tr("Applied");
        if (root.fastButUnruled)
            return Tr.tr("Set by something else");
        return Tr.tr("Not applied");
    }

    readonly property string explanation: {
        if (!Scheduling.checked)
            return Tr.tr("Reading the scheduling rules.");
        if (!Scheduling.available)
            return Tr.tr("ananicy is not installed, so nothing is renicing the shell. The shell runs at the priority it was started with.");
        if (Scheduling.pendingRestart)
            return Tr.tr("The rule is in place, but ananicy never revisits a process it has already classified. The shell picks it up the next time it starts, or straight away if you apply it again.");
        if (Scheduling.applied)
            return Tr.tr("The shell is scheduled as a desktop shell rather than a background daemon.");
        if (root.fastButUnruled)
            // TRANSLATORS: %1 = a nice value, e.g. -6
            return Tr.tr("The shell is already running at nice %1, but no rule of ours is in place, so it will go back to whatever ananicy says the next time it starts.").arg(Scheduling.nice);
        return Tr.tr("The shell is being scheduled as a background daemon, so it loses the CPU to ordinary applications and drops frames while scrolling.");
    }

    readonly property string statusIcon: {
        if (!Scheduling.checked)
            return "sync";
        if (!Scheduling.available)
            return "info";
        if (Scheduling.pendingRestart)
            return "restart_alt";
        if (Scheduling.applied)
            return "check_circle";
        if (root.fastButUnruled)
            return "help";
        return "speed";
    }

    readonly property color statusColour: {
        if (!Scheduling.checked || !Scheduling.available)
            return Colours.palette.onSurfaceVariant;
        if (Scheduling.applied)
            return Colours.palette.tertiary;
        if (Scheduling.pendingRestart || root.fastButUnruled)
            return Colours.palette.primary;
        return Colours.palette.error;
    }

    spacing: Tokens.spacing.extraSmall / 2

    Component.onCompleted: Scheduling.refresh()

    SectionHeader {
        text: Tr.tr("Status")
    }

    PluginStatus {
        first: true
        icon: root.statusIcon
        headline: root.headline
        text: root.explanation
        colour: root.statusColour
    }

    InfoRow {
        label: Tr.tr("Shell priority")
        subtext: Tr.tr("What the running shell is scheduled at now")
        // TRANSLATORS: %1 = a nice value, e.g. -6
        value: Scheduling.checked ? Tr.tr("nice %1").arg(Scheduling.nice) : "…"
    }

    InfoRow {
        label: Tr.tr("Target priority")
        subtext: Tr.tr("What the rule asks for, the same as plasmashell gets")
        // TRANSLATORS: %1 = a nice value, e.g. -6
        value: Tr.tr("nice %1").arg(Scheduling.targetNice)
    }

    InfoRow {
        label: Tr.tr("Rule file")
        subtext: "/etc/ananicy.d/99-novae.rules"
        value: Scheduling.ruleInstalled ? Tr.tr("Installed") : Tr.tr("Not installed")
    }

    InfoRow {
        last: !root.conflictVisible
        label: Tr.tr("Scheduler")
        subtext: Tr.tr("The daemon that applies the rule")
        value: Scheduling.available ? (Scheduling.serviceActive ? Scheduling.service : Tr.tr("%1 (stopped)").arg(Scheduling.service)) : Tr.tr("None")
    }

    // Another rule naming "qs" would fight ours, and ananicy does not define which wins
    InfoRow {
        last: true
        visible: root.conflictVisible
        label: Tr.tr("Conflicting rule")
        subtext: Scheduling.conflict
        value: Tr.tr("May win")
        icon: "warning"
        iconColour: Colours.palette.error
    }

    // Installing and removing are the header's button. All that is left here is applying it again
    // when ananicy won't pick the rule up until a restart
    SectionHeader {
        visible: Scheduling.pendingRestart
        text: Tr.tr("Actions")
    }

    RowButton {
        visible: Scheduling.pendingRestart
        first: true
        last: true
        icon: "restart_alt"
        text: Tr.tr("Apply again")
        subtext: Tr.tr("Have ananicy look at the running shell again, rather than waiting for a restart")
        disabled: Scheduling.busy
        onClicked: Scheduling.apply()
    }

    PluginOutput {
        error: Scheduling.errorText
    }
}
