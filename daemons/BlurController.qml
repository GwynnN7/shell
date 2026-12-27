import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.services

Scope {
    id: root

    property bool cooldownPending
    property real lastBaseTransparency
    // Whether the runtime Hyprland opaque rule has been applied since the last config reload;
    // clearing it requires a reload so rules.lua's own opacity rules take over
    property bool opaqueRuleApplied
    // NOTE(fork): the session menu is blurred behind even with the panels' transparency off, and is more
    // see-through than they are, so for as long as it is up the rules are its own
    readonly property bool sessionBlur: ShellState.anySessionBlur()

    // NOTE(fork): follows the effective transparency on Colours rather than the config. With blur off for power
    // saving or game mode the panels are drawn solid, and in light mode the base opacity is raised, so the alpha
    // Hyprland ignores has to match what is actually drawn
    function reloadHyprRules(): void {
        const drawersRule = `eval hl.layer_rule({ match = { namespace = "caelestia-drawers" }, %1 = %2 })`;
        const overlayRule = `eval hl.layer_rule({ match = { namespace = "caelestia-fullscreen-overlay" }, %1 = %2 })`;
        const baseBlur = Colours.transparency.enabled && Tokens.transparency.blurEnabled;
        const blur = sessionBlur || baseBlur;
        const ignoreAlpha = Math.max(0, Colours.transparency.base - 0.03);
        Hypr.extras.batchMessage([drawersRule.arg("blur").arg(blur), drawersRule.arg("ignore_alpha").arg(sessionBlur ? Math.min(0.15, ignoreAlpha) : ignoreAlpha), overlayRule.arg("blur").arg(baseBlur), overlayRule.arg("ignore_alpha").arg(ignoreAlpha)]);
    }

    function applyOpaqueWindowRule(): void {
        if (!PowerSaving.disableTransparency)
            return;
        root.opaqueRuleApplied = true;
        Hypr.extras.batchMessage([`eval hl.window_rule({ match = { class = ".*" }, opaque = true })`]);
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
    Component.onCompleted: {
        root.requestReloadHyprRules();
        root.applyOpaqueWindowRule();
        startupTimer.start();
    }

    // NOTE(fork): the shell's own blur goes with the power settings and game mode, and with it the panels'
    // transparency (see ColourTransparency)
    Binding {
        target: Colours
        property: "blurAvailable"
        value: PowerSaving.transparency
    }

    Connections {
        function onDisableTransparencyChanged(): void {
            if (PowerSaving.disableTransparency) {
                opaqueReloadTimer.stop();
                root.applyOpaqueWindowRule();
            } else if (root.opaqueRuleApplied) {
                // Short delay so an already in-flight reload cancels this
                opaqueReloadTimer.restart();
            }
        }

        target: PowerSaving
    }

    Connections {
        function onConfigReloaded(): void {
            opaqueReloadTimer.stop();
            root.opaqueRuleApplied = false;
            root.reloadHyprRules();
            root.applyOpaqueWindowRule();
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

    // Re-applies the drawers blur and opaque window rules promptly after startup reloads settle
    Timer {
        id: startupTimer

        property int step: 0

        interval: step === 0 ? 250 : 1250
        onTriggered: {
            root.requestReloadHyprRules();
            root.applyOpaqueWindowRule();
            step++;
            if (step < 2)
                restart();
        }
    }

    Timer {
        id: opaqueReloadTimer

        interval: 150
        onTriggered: {
            if (!PowerSaving.disableTransparency && root.opaqueRuleApplied) {
                root.opaqueRuleApplied = false;
                Monitors.rememberForReload();
                Hypr.extras.message("reload");
            }
        }
    }
}
