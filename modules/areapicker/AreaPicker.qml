pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components.misc
import qs.services
import qs.modules.overlays

// NOTE(fork): the shell's own ways into upstream's region picker (modules/overlays), and what
// happens to a capture afterwards.
//
// Upstream only opens the picker through the lib IPC (daemons/IpcReceiver.qml). The fork's
// keybinds, its `picker` IPC target (`caelestia screenshot -r` in the fork CLI), the hot corners
// and the desktop menu open it from here instead. A screenshot always goes to the clipboard and
// then sits in the preview in the bottom left corner for a moment, from which it can be annotated
// or saved. Screenshots taken through the lib IPC get the same treatment (see IpcReceiver).
//
// The region tools (OCR, Google Lens, a plugin's) pick their region with the same picker,
// and are handed a capture of it.
Scope {
    id: root

    // The region tool (assets/<tool>.sh, or a plugin's own script by its path) the open picker is
    // for, empty for a screenshot.
    property string tool
    property list<string> toolArgs
    property string toolIcon

    // Fallback icons for built-in region tools when not found in launcher actions
    readonly property var defaultToolIcons: ({
            ocr: "text_fields",
            lens: "image_search"
        })

    function iconForTool(tool: string, icon: string): string {
        if (icon)
            return icon;
        if (!tool)
            return "screenshot_region";

        const action = GlobalConfig.launcher.actions.values.find(a => a.command?.length === 1 && a.command[0] === tool);
        if (action?.icon)
            return action.icon;

        return root.defaultToolIcons[tool] ?? "screenshot_region";
    }

    // Upstream's picker always freezes the screen while picking, so there is nothing left for
    // the old live mode to choose; both open the same picker.
    function openScreenshot(): void {
        openPicker("", [], "");
    }

    function openPicker(tool: string, args: list<string>, icon: string): void {
        if (capture.open)
            return;

        // Clear any preview still up so it can't end up inside the next capture.
        preview.dismiss();

        root.tool = tool;
        root.toolArgs = args;
        root.toolIcon = icon;
        capture.windowFrame = !tool;
        capture.icon = root.iconForTool(tool, icon);
        capture.open = true;
    }

    // The picker freezes the screen the moment it opens, so a request from a menu, the launcher
    // or a hot corner waits for whatever asked to get out of the way first.
    function openPickerLater(tool: string, args: list<string>, icon: string): void {
        if (capture.open)
            return;

        root.tool = tool;
        root.toolArgs = args;
        root.toolIcon = icon;
        delayedOpen.restart();
    }

    function finishScreenshot(path: string): void {
        Quickshell.execDetached(["sh", "-c", "wl-copy --type image/png < \"$1\"", "sh", path]);
        preview.capture(path, ShellState.forActive()?.modelData ?? Quickshell.screens[0]);
    }

    Timer {
        id: delayedOpen

        interval: 350
        onTriggered: root.openPicker(root.tool, root.toolArgs, root.toolIcon)
    }

    CaptureOverlay {
        id: capture

        onSaved: path => {
            if (root.tool)
                Quickshell.execDetached(["bash", root.tool.startsWith("/") ? root.tool : `${Quickshell.shellDir}/assets/${root.tool}.sh`, path, ...root.toolArgs]);
            else
                root.finishScreenshot(path);
        }
        onFailed: Toaster.toast(Tr.tr("Failed to take screenshot"), "", "error", Toast.Error)
        onUnsupported: Toaster.toast(Tr.tr("Failed to take screenshot"), Tr.tr("Screen capture is not supported by the compositor"), "error", Toast.Error)
    }

    Connections {
        function onScreenshotRequested(freeze: bool): void {
            root.openPickerLater("", [], "");
        }

        function onRegionToolRequested(tool: string, args: list<string>, icon: string): void {
            root.openPickerLater(tool, args, icon);
        }

        function onScreenshotTaken(path: string): void {
            root.finishScreenshot(path);
        }

        target: ShellState
    }

    // The fork CLI's `caelestia screenshot -r` (and `-r -f`); the clipboard variants are kept for
    // old keybinds, as every capture goes to the clipboard now
    InternalIpc.Handler {
        function open(): void {
            root.openScreenshot();
        }

        function openFreeze(): void {
            root.openScreenshot();
        }

        function openClip(): void {
            root.openScreenshot();
        }

        function openFreezeClip(): void {
            root.openScreenshot();
        }

        target: "picker"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "screenshot"
        description: "Open screenshot tool"
        onPressed: root.openScreenshot()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "screenshotFreeze"
        description: "Open screenshot tool (freeze mode)"
        onPressed: root.openScreenshot()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "screenshotClip"
        description: "Open screenshot tool (clipboard)"
        onPressed: root.openScreenshot()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "screenshotFreezeClip"
        description: "Open screenshot tool (freeze mode, clipboard)"
        onPressed: root.openScreenshot()
    }

    ScreenshotPreview {
        id: preview
    }
}
