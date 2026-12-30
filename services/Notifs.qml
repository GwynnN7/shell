pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import Caelestia.State
import qs.components.misc
import qs.services

Singleton {
    id: root

    readonly property alias store: store
    readonly property alias list: store.notifs
    readonly property alias groups: store.groups

    // NOTE(fork): emitted when a notification arrives, and again whenever a chat app replaces one with a
    // new message (see keepChatHistory), before any popup is shown. popup is whether it is meant to pop
    // up. The notch's island listens for it so it can show the notification - and take its popup with
    // store.takePopup() - without the server having to know the notch exists; see services/NotchIsland.qml.
    signal notified(notif: NotifData, popup: bool)

    function hasFullscreen(): bool {
        for (const monitor of Hypr.monitors.values) {
            if (monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1))
                return true;
        }
        return false;
    }

    function shouldShowPopup(appName: string): bool {
        // NOTE(fork): silenced apps never pop up
        return !PersistentState.doNotDisturb && !ShellState.anySidebarOpen() && !root.isSilenced(appName);
    }

    // NOTE(fork): matched case-insensitively by substring, the same way chatApps is matched - an app
    // listed here never pops up, regardless of do not disturb, but is still kept in the history
    function isSilenced(appName: string): bool {
        const name = appName.toLowerCase();
        return GlobalConfig.notifs.silencedApps.some(app => name.includes(app.toLowerCase()));
    }

    // NOTE(fork): what a notification source rule says to do with this app, from the notification
    // sources page in settings. The first rule whose source is a case-insensitive substring of the
    // app name wins, and anything unmatched is allowed.
    function sourceRule(appName: string): var {
        const name = appName.toLowerCase();
        if (!name)
            return null;

        return GlobalConfig.notifs.sourceRules.values.find(r => r.match && name.includes(r.match.toLowerCase())) ?? null;
    }

    function sourceAction(appName: string): int {
        const rule = root.sourceRule(appName);
        return rule ? rule.action : NotifSourceAction.Allow;
    }

    // NOTE(fork): apps that play their own sound may set the standard suppress-sound hint, or the
    // user can mute a source's notification sound in Settings › Services › Notifications › Sources
    function isSoundMuted(notif: NotifData): bool {
        if (notif.hints["suppress-sound"])
            return true;
        return root.sourceRule(notif.appName)?.muteSound ?? false;
    }

    // NOTE(fork): silenced sources never pop up, so ask this rather than shouldShowPopup() wherever a
    // popup is about to be shown
    function canPopup(appName: string): bool {
        return root.sourceAction(appName) !== NotifSourceAction.Silence && root.shouldShowPopup(appName);
    }

    // NOTE(fork): the action a notification's own "click me" button is. Apps label it anything or
    // nothing, but they all give it the same identifier
    function isDefaultAction(identifier: string, text: string): bool {
        return identifier === "default" || ["activate", "default"].includes(text.trim().toLowerCase());
    }

    // NOTE(fork): "Activate" is what the spec calls it; what it does is show you the thing
    function actionLabel(identifier: string, text: string): string {
        return root.isDefaultAction(identifier, text) ? Tr.tr("View") : (text || Tr.tr("View"));
    }

    // An app id, a window class and a desktop file id are the same name in three dresses
    // ("org.mozilla.firefox", "firefox", "Firefox"), so they are compared stripped down
    function normaliseAppId(name: string): string {
        const base = name.includes(".") ? name.slice(name.lastIndexOf(".") + 1) : name;
        return base.toLowerCase().replace(/[^a-z0-9]/g, "");
    }

    function appIdsMatch(a: string, b: string): bool {
        if (!a || !b)
            return false;
        if (a === b)
            return true;
        // "vesktop" against "discord" is not a match, but "firefox" against "firefoxdeveloperedition" is
        return a.length >= 3 && b.length >= 3 && (a.includes(b) || b.includes(a));
    }

    // NOTE(fork): the window a notification came from, or null. The most recently focused one when
    // the app has several, so a reply lands in the conversation you were last in
    function sourceWindow(notif: NotifData): var {
        const names = [notif.desktopEntry, notif.appName].map(n => root.normaliseAppId(n ?? "")).filter(n => n.length > 0);
        if (names.length === 0)
            return null;

        const matches = Hypr.toplevels.values.filter(t => {
            const ipc = t.lastIpcObject;
            if (!ipc?.class)
                return false;
            const classes = [ipc.class, ipc.initialClass ?? ""].map(c => root.normaliseAppId(c));
            return names.some(n => classes.some(c => root.appIdsMatch(n, c)));
        });
        if (matches.length === 0)
            return null;

        return matches.reduce((best, t) => (t.lastIpcObject.focusHistoryID ?? 99) < (best.lastIpcObject.focusHistoryID ?? 99) ? t : best);
    }

    // NOTE(fork): invoking the default action is meant to bring the app up, and most apps do raise
    // their window - but raising it does nothing for you while it sits on a workspace you are not
    // looking at, which is why clicking "View" so often appeared to do nothing at all. So the shell
    // goes to the window itself; focusing it is what switches the workspace
    function invokeAction(notif: NotifData, action: var): void {
        const isDefault = root.isDefaultAction(action.identifier, action.text);
        const window = isDefault ? root.sourceWindow(notif) : null;

        action.invoke();

        if (window)
            Hypr.focusWindow(window.address);
    }

    // NOTE(fork): the same action NotifData.invokeDefaultAction() picks, invoked through invokeAction()
    function invokeDefaultAction(notif: NotifData): void {
        const actions = notif.actions;
        if (actions.length === 0)
            return;

        root.invokeAction(notif, actions.find(a => a.identifier === "default") ?? actions[0]);
    }

    Connections {
        function onDoNotDisturbChanged(): void {
            if (!GlobalConfig.utilities.toasts.dndChanged || PowerSaving.switchingDnd)
                return;

            if (PersistentState.doNotDisturb)
                Toaster.toast(Tr.tr("Do not disturb enabled"), Tr.tr("Popup notifications are now disabled"), "do_not_disturb_on");
            else
                Toaster.toast(Tr.tr("Do not disturb disabled"), Tr.tr("Popup notifications are now enabled"), "do_not_disturb_off");
        }

        target: PersistentState
    }

    NotifStore {
        id: store

        // NOTE(fork): a chat app replaced a notification with a new message and the old one has been
        // kept as its own entry; the new message gets its own popup, like any arrival would
        onMessageReplaced: notif => store.renotify(notif, root.canPopup(notif.appName))
        // With fullscreen popups turned off, a fullscreen window anywhere keeps the island quiet too,
        // as it did before popups were decided per monitor
        onNotified: (notif, popup) => {
            const shouldPopup = popup && !(GlobalConfig.notifs.fullscreen === NotifsFullscreen.Off && root.hasFullscreen());
            if (shouldPopup && !soundCooldown.running && !root.isSoundMuted(notif)) {
                SoundEffects.play("notification");
                soundCooldown.start();
            }
            root.notified(notif, shouldPopup);
        }
    }

    // Several notifications arriving together make one sound rather than one each on top of each other
    Timer {
        id: soundCooldown

        interval: 1000
    }

    NotificationServer {
        id: server

        keepOnReload: false
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        imageSupported: true
        persistenceSupported: true
        extraHints: ["x-caelestia-actions"]

        // NOTE(fork): source rules - Silence drops a notification entirely (left untracked, the
        // server discards it), Discard shows its popup but keeps nothing in the history
        onNotification: notif => {
            const action = root.sourceAction(notif.appName);
            if (action === NotifSourceAction.Silence)
                return;
            store.add(notif, root.canPopup(notif.appName), action === NotifSourceAction.Allow);
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clearNotifs"
        description: "Clear all notifications"
        onPressed: store.clear()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "toggleDnd"
        description: "Toggle do not disturb"
        onPressed: {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }
    }

    InternalIpc.Handler {
        function clear(): void {
            store.clear();
        }

        function isDndEnabled(): bool {
            return PersistentState.doNotDisturb;
        }

        function toggleDnd(): void {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }

        function enableDnd(): void {
            PersistentState.doNotDisturb = true;
        }

        function disableDnd(): void {
            PersistentState.doNotDisturb = false;
        }

        target: "notifs"
    }
}
