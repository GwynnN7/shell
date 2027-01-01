pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components.misc
import qs.services

Singleton {
    id: root

    property list<var> ddcMonitors: []
    readonly property var ddcMonitorMap: {
        const map = {};
        for (const m of ddcMonitors)
            map[m.connector] = m;
        return map;
    }
    readonly property list<Monitor> monitors: variants.instances
    property bool appleDisplayPresent: false

    // Prints the backlight that lights a screen, with its current and highest level last. A laptop with two GPUs can
    // list one for each, and left to itself brightnessctl takes the first, which may not light anything.
    // In order: one run by the firmware, which the kernel only offers when it is in charge; the one on the
    // screen's own connector; for a built-in screen, one on the same GPU, as NVIDIA's is not tied to a
    // connector; and for a screen with none of its own, the one of the built-in screen. When nothing matches,
    // the name is "-" and the choice is brightnessctl's
    readonly property string backlightScript: `
        pick() {
            for b in /sys/class/backlight/*; do
                [ "$(cat "$b/type" 2>/dev/null)" = firmware ] && echo "\${b##*/}" && return
            done
            for l in /sys/class/drm/card*-"$1"/*/max_brightness; do
                [ -e "$l" ] && basename "\${l%/*}" && return
            done
            case $1 in eDP*|LVDS*|DSI*)
                for c in /sys/class/drm/card*-"$1"; do
                    [ "$(cat "$c/status" 2>/dev/null)" = connected ] || continue
                    gpu=$(readlink -f "$c/device/device")
                    for b in /sys/class/backlight/*; do
                        [ -e "$b/device" ] && [ "$(readlink -f "$b/device")" = "$gpu" ] && echo "\${b##*/}" && return
                    done
                done
            esac
            for l in /sys/class/drm/card*-*/*/max_brightness; do
                [ "$(cat "\${l%/*/*}/status" 2>/dev/null)" = connected ] && basename "\${l%/*}" && return
            done
        }
        dev=$(pick "$1")
        echo "\${dev:--} b c $(brightnessctl \${dev:+-d "$dev"} -c backlight g) $(brightnessctl \${dev:+-d "$dev"} -c backlight m)"
    `

    function getMonitorForScreen(screen: ShellScreen): var {
        return monitors.find(m => m.modelData === screen);
    }

    function getMonitor(query: string): var {
        if (query === "active") {
            return monitors.find(m => Hypr.monitorFor(m.modelData)?.focused);
        }

        if (query.startsWith("model:")) {
            const model = query.slice(6);
            return monitors.find(m => m.modelData.model === model);
        }

        if (query.startsWith("serial:")) {
            const serial = query.slice(7);
            return monitors.find(m => m.modelData.serialNumber === serial);
        }

        if (query.startsWith("id:")) {
            const id = parseInt(query.slice(3), 10);
            return monitors.find(m => Hypr.monitorFor(m.modelData)?.id === id);
        }

        return monitors.find(m => m.modelData.name === query);
    }

    // How bright a backlight level actually looks, 0-1. The backlight is linear in power, but the
    // eye is not: the bottom of the range carries most of the change you can see, so a step of a
    // tenth of it is a different size at every point - a jump down low, barely anything up high.
    // These are the CIE L* transfer functions, the same curve lightness is measured on, so a step
    // of a tenth here is a tenth of the visible range wherever it is taken from
    function perceived(value: real): real {
        const y = Math.max(0, Math.min(1, value));
        return (y > 0.008856 ? 116 * Math.cbrt(y) - 16 : 903.3 * y) / 100;
    }

    function fromPerceived(lightness: real): real {
        const l = Math.max(0, Math.min(1, lightness)) * 100;
        return l > 8 ? Math.pow((l + 16) / 116, 3) : l / 903.3;
    }

    // A step of `delta` of the visible range from `value`. The backlight is set in whole percent,
    // so a step that would land back on the percent it started from is nudged one further rather
    // than doing nothing - down at the dim end a tenth of the visible range is a percent or two
    function step(value: real, delta: real): real {
        const next = root.fromPerceived(root.perceived(value) + delta);
        if (delta > 0)
            return Math.max(next, value + 0.01);
        if (delta < 0)
            return Math.min(next, value - 0.01);
        return next;
    }

    function increaseBrightness(): void {
        getMonitor("active")?.stepBrightness(GlobalConfig.services.brightnessIncrement);
    }

    function decreaseBrightness(): void {
        getMonitor("active")?.stepBrightness(-GlobalConfig.services.brightnessIncrement);
    }

    onMonitorsChanged: {
        ddcMonitors = [];
        ddcProc.running = true;
    }

    Variants {
        id: variants

        model: Quickshell.screens // Don't respect excluded screens cause ipc

        Monitor {}
    }

    Process {
        running: true
        command: ["sh", "-c", "asdbctl get"] // To avoid warnings if asdbctl is not installed
        stdout: StdioCollector {
            onStreamFinished: root.appleDisplayPresent = text.trim().length > 0
        }
    }

    Process {
        id: ddcProc

        command: ["ddcutil", "detect", "--brief"]
        stdout: StdioCollector {
            onStreamFinished: root.ddcMonitors = text.trim().split("\n\n").filter(d => d.startsWith("Display ")).map(d => ({
                        busNum: d.match(/I2C bus:[ ]*\/dev\/i2c-([0-9]+)/)[1],
                        connector: d.match(/DRM connector:\s+(.*)/)[1].replace(/^card\d+-/, "") // strip "card1-"
                    }))
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "brightnessUp"
        description: "Increase brightness"
        onPressed: root.increaseBrightness()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "brightnessDown"
        description: "Decrease brightness"
        onPressed: root.decreaseBrightness()
    }

    InternalIpc.Handler {
        function get(): real {
            return getFor("active");
        }

        // Allows searching by active/model/serial/id/name
        function getFor(query: string): real {
            return root.getMonitor(query)?.brightness ?? -1;
        }

        function set(value: string): string {
            return setFor("active", value);
        }

        // Handles brightness value like brightnessctl: 0.1, +0.1, 0.1-, 10%, +10%, 10%-
        function setFor(query: string, value: string): string {
            const monitor = root.getMonitor(query);
            if (!monitor)
                return "Invalid monitor: " + query;

            let targetBrightness;
            if (value.endsWith("%-")) {
                const percent = parseFloat(value.slice(0, -2));
                targetBrightness = monitor.brightness - (percent / 100);
            } else if (value.startsWith("+") && value.endsWith("%")) {
                const percent = parseFloat(value.slice(1, -1));
                targetBrightness = monitor.brightness + (percent / 100);
            } else if (value.endsWith("%")) {
                const percent = parseFloat(value.slice(0, -1));
                targetBrightness = percent / 100;
            } else if (value.startsWith("+")) {
                const increment = parseFloat(value.slice(1));
                targetBrightness = monitor.brightness + increment;
            } else if (value.endsWith("-")) {
                const decrement = parseFloat(value.slice(0, -1));
                targetBrightness = monitor.brightness - decrement;
            } else if (value.includes("%") || value.includes("-") || value.includes("+")) {
                return `Invalid brightness format: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;
            } else {
                targetBrightness = parseFloat(value);
            }

            if (isNaN(targetBrightness))
                return `Failed to parse value: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;

            monitor.setBrightness(targetBrightness);

            return `Set monitor ${monitor.modelData.name} brightness to ${+monitor.brightness.toFixed(2)}`;
        }

        target: "brightness"
    }

    component Monitor: QtObject {
        id: monitor

        required property ShellScreen modelData
        readonly property var ddcInfo: root.ddcMonitorMap[modelData.name] ?? null
        readonly property bool isDdc: ddcInfo !== null
        readonly property string busNum: ddcInfo?.busNum ?? ""
        readonly property bool isAppleDisplay: root.appleDisplayPresent && modelData.model.startsWith("StudioDisplay")
        // The backlight to set, for a screen that is neither DDC nor Apple's (see backlightScript)
        property string backlight
        property real brightness
        property real queuedBrightness: NaN

        readonly property Process initProc: Process {
            stdout: StdioCollector {
                onStreamFinished: {
                    if (monitor.isAppleDisplay) {
                        const val = parseInt(text.trim());
                        monitor.brightness = val / 101;
                    } else {
                        // Both say the levels fourth and fifth, as a screen can turn out to be DDC mid-query
                        const [device, , , cur, max] = text.split(" ");
                        if (!monitor.isDdc)
                            monitor.backlight = device === "-" ? "" : device;
                        monitor.brightness = parseInt(cur) / parseInt(max);
                    }
                }
            }
        }

        readonly property Timer timer: Timer {
            interval: 500
            onTriggered: {
                if (!isNaN(monitor.queuedBrightness)) {
                    monitor.setBrightness(monitor.queuedBrightness);
                    monitor.queuedBrightness = NaN;
                }
            }
        }

        // Up or down by a share of the visible range rather than of the raw backlight (see step)
        function stepBrightness(delta: real): void {
            setBrightness(root.step(brightness, delta));
        }

        function setBrightness(value: real): void {
            value = Math.max(0, Math.min(1, value));
            const rounded = Math.round(value * 100);
            if (Math.round(brightness * 100) === rounded)
                return;

            if (isDdc && timer.running) {
                queuedBrightness = value;
                return;
            }

            brightness = value;

            if (isAppleDisplay)
                Quickshell.execDetached(["asdbctl", "set", rounded]);
            else if (isDdc)
                Quickshell.execDetached(["ddcutil", "-b", busNum, "setvcp", "10", rounded]);
            else
                Quickshell.execDetached(["brightnessctl", ...(backlight ? ["-d", backlight] : []), "-c", "backlight", "s", `${rounded}%`]);

            if (isDdc)
                timer.restart();
        }

        function initBrightness(): void {
            if (isAppleDisplay)
                initProc.command = ["asdbctl", "get"];
            else if (isDdc)
                initProc.command = ["ddcutil", "-b", busNum, "getvcp", "10", "--brief"];
            else
                initProc.command = ["sh", "-c", root.backlightScript, "sh", modelData.name];

            initProc.running = true;
        }

        onBusNumChanged: initBrightness()
        Component.onCompleted: initBrightness()
    }
}
