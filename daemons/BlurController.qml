import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.services

Scope {
    id: root

    property bool cooldownPending
    property real lastBaseTransparency
    // NOTE(fork): the session menu is blurred behind even with the panels' transparency off, and is more
    // see-through than they are, so for as long as it is up the rules are its own
    readonly property bool sessionBlur: ShellState.anySessionBlur()

    // NOTE(fork): follows the effective transparency on Colours rather than the config. With blur off for power
    // saving or game mode the panels are drawn solid, and in light mode the base opacity is raised, so the alpha
    // Hyprland ignores has to match what is actually drawn
    function reloadHyprRules(): void {
        const rule = `eval hl.layer_rule({ match = { namespace = "caelestia-drawers" }, %1 = %2 })`;
        const blur = sessionBlur || (Colours.transparency.enabled && Tokens.transparency.blurEnabled);
        const ignoreAlpha = Math.max(0, Colours.transparency.base - 0.03);
        Hypr.extras.batchMessage([rule.arg("blur").arg(blur), rule.arg("ignore_alpha").arg(sessionBlur ? Math.min(0.15, ignoreAlpha) : ignoreAlpha)]);
    }

    function requestReloadHyprRules(): void {
        if (cooldownTimer.running) {
            cooldownPending = true;
        } else {
            reloadHyprRules();
            cooldownTimer.restart();
        }
    }

    onSessionBlurChanged: reloadHyprRules()
    Component.onCompleted: root.requestReloadHyprRules()

    // NOTE(fork): the shell's own blur goes with the power settings and game mode, and with it the panels'
    // transparency (see ColourTransparency)
    Binding {
        target: Colours
        property: "blurAvailable"
        value: PowerSaving.blur
    }

    Connections {
        function onConfigReloaded(): void {
            root.reloadHyprRules();
        }

        target: Hypr
    }

    Connections {
        function onEnabledChanged(): void {
            // NOTE(fork): `enabled` alone is the Connections' own property, which is always true
            if (Colours.transparency.enabled)
                root.requestReloadHyprRules();
            else
                cAnimCompleteTimer.start();
        }

        function onBaseChanged(): void {
            if (root.lastBaseTransparency > Colours.transparency.base)
                root.requestReloadHyprRules();
            else
                cAnimCompleteTimer.start();
            root.lastBaseTransparency = Colours.transparency.base;
        }

        target: Colours.transparency
    }

    Connections {
        function onBlurEnabledChanged(): void {
            root.requestReloadHyprRules();
        }

        target: Tokens.transparency
    }

    Timer {
        id: cooldownTimer

        interval: 30
        onTriggered: {
            if (root.cooldownPending) {
                root.cooldownPending = false;
                root.reloadHyprRules();
                restart();
            }
        }
    }

    Timer {
        id: cAnimCompleteTimer

        interval: Tokens.anim.durations.expressiveSlowEffects
        onTriggered: root.requestReloadHyprRules()
    }
}
