pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services
import qs.utils

// Horizontal workspace strip used by top/bottom bars. Mirrors the vertical one: an indicator per
// workspace (shape, text or icon), the windows on it, an active pill and optional occupied backgrounds.
StyledRect {
    id: root

    required property ShellScreen screen
    required property bool fullscreen

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property int activeWsId: monitor?.activeWorkspace?.id ?? 1
    readonly property int shown: Math.max(1, Config.bar.workspaces.shown)
    readonly property int displayType: Config.bar.workspaces.displayType
    readonly property bool showWindows: Config.bar.workspaces.showWindows && Config.bar.workspaces.maxWindowIcons > 0
    // NOTE(fork): with the pointer on the strip the marks give way to the workspace numbers, so
    // they read at a glance without the display type having to be changed for it
    property bool hovered: false
    // The workspace a window dragged over the strip would go to, 0 for none
    property int dropWs: 0
    readonly property bool numbersShown: (root.hovered || root.dropWs > 0) && root.displayType === BarWorkspaceDisplay.Shapes

    readonly property var wsIds: {
        if (Config.bar.workspaces.showUnoccupied) {
            const offset = Math.floor((activeWsId - 1) / shown) * shown;
            return Array.from({
                length: shown
            }, (_, i) => offset + i + 1);
        }

        const allMonitors = !Config.bar.workspaces.perMonitor;
        const ignoredTags = GlobalConfig.bar.workspaces.ignoredTags;
        const workspaces = Hypr.workspaces.values.filter(w => w.id > 0 && (allMonitors || w.monitor === root.monitor) && (w.id === activeWsId || w.toplevels.values.some(t => !Hypr.isToplevelIgnored(t, ignoredTags))));
        const currentIdx = workspaces.findIndex(w => w.id === activeWsId);
        if (currentIdx < 0)
            return [];

        const end = Math.max(Math.min(shown, workspaces.length), Math.min(currentIdx + 1, workspaces.length));
        const start = Math.max(0, end - shown);
        return workspaces.slice(start, end).map(w => w.id);
    }

    // The workspace nearest a point along the strip, so the gaps between them belong to one as well
    function wsAt(x: real): int {
        const inRow = row.mapFromItem(root, x, 0).x;
        let nearest = Infinity;
        let ws = 0;
        for (const id of root.wsIds) {
            const cell = cells.itemAt(root.wsIds.indexOf(id));
            const away = cell ? Math.abs(cell.x + cell.width / 2 - inRow) - cell.width / 2 : Infinity;
            if (away < nearest) {
                nearest = away;
                ws = id;
            }
        }
        return ws;
    }

    implicitWidth: row.implicitWidth + Tokens.padding.extraSmall * 2
    implicitHeight: Tokens.sizes.bar.innerWidth

    color: Colours.tPalette.surfaceContainer
    radius: Tokens.rounding.full
    visible: !fullscreen

    HoverHandler {
        onHoveredChanged: root.hovered = hovered
    }

    // NOTE(fork): a window dragged over the strip lights the workspace it would go to, and goes there when
    // it is let go (see Hypr.draggingWindow)
    Connections {
        function onWindowDragPosChanged(): void {
            const pos = root.mapFromItem(null, Hypr.windowDragPos.x - root.screen.x, Hypr.windowDragPos.y - root.screen.y);
            root.dropWs = root.visible && root.contains(pos) ? root.wsAt(pos.x) : 0;
        }

        function onWindowDropped(address: string, floating: bool): void {
            Hypr.dropWindow(address, floating, root.dropWs);
        }

        function onDraggingWindowChanged(): void {
            if (!Hypr.draggingWindow)
                root.dropWs = 0;
        }

        target: Hypr
    }

    RowLayout {
        id: row

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        Repeater {
            id: cells

            model: ScriptModel {
                values: root.wsIds
            }

            Item {
                id: cell

                required property int modelData

                readonly property int ws: modelData
                readonly property list<HyprlandToplevel> toplevels: Hypr.toplevelsForWs(String(ws), GlobalConfig.bar.workspaces.ignoredTags)
                readonly property bool occupied: toplevels.length > 0
                readonly property bool focused: ws === root.activeWsId
                readonly property bool hasWindows: occupied && root.showWindows
                readonly property bool onOtherMonitor: {
                    if (Config.bar.workspaces.perMonitor)
                        return false;
                    const mon = Hypr.workspaces.values.find(w => w.id === ws)?.monitor;
                    return !!(mon && mon !== root.monitor);
                }
                readonly property bool pilled: focused && Config.bar.workspaces.activeIndicator
                readonly property color fgColour: {
                    if (pilled)
                        return Colours.palette.onPrimary;
                    if (root.dropWs === ws)
                        return Colours.palette.onPrimaryContainer;
                    if (onOtherMonitor)
                        return Colours.palette.outlineVariant;
                    if (focused || occupied || Config.bar.workspaces.occupiedBg)
                        return Colours.palette.onSurface;
                    return Colours.layer(Colours.palette.outlineVariant, 2);
                }
                readonly property string wsName: Hypr.workspaces.values.find(w => w.id === ws)?.name ?? String(ws)

                Layout.alignment: Qt.AlignVCenter
                implicitWidth: content.implicitWidth + Tokens.padding.small * 2
                implicitHeight: root.implicitHeight - Tokens.padding.small

                StyledRect {
                    anchors.fill: parent
                    radius: Tokens.rounding.full
                    color: cell.pilled ? Colours.palette.primary : root.dropWs === cell.ws ? Colours.palette.primaryContainer : Config.bar.workspaces.occupiedBg && cell.occupied ? Colours.layer(Colours.palette.surfaceContainerHighest, 2) : "transparent"
                }

                RowLayout {
                    id: content

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    Loader {
                        Layout.alignment: Qt.AlignVCenter
                        sourceComponent: {
                            if (root.displayType === BarWorkspaceDisplay.Icons && cell.ruleIcon)
                                return iconIndicator;
                            if (root.displayType === BarWorkspaceDisplay.Shapes)
                                return shapeIndicator;
                            return textIndicator;
                        }
                    }

                    Repeater {
                        model: ScriptModel {
                            values: cell.hasWindows ? cell.toplevels.slice(0, root.Config.bar.workspaces.maxWindowIcons) : []
                        }

                        MaterialIcon {
                            required property var modelData

                            Layout.alignment: Qt.AlignVCenter
                            grade: 0
                            text: Icons.getAppCategoryIcon(modelData.lastIpcObject.class, "terminal")
                            color: cell.pilled ? Colours.palette.onPrimary : cell.onOtherMonitor ? Colours.palette.outlineVariant : Colours.palette.onSurfaceVariant
                            fontStyle: Tokens.font.icon.small
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        // This bar's own screen, not whichever one has the focus (see Workspaces.qml)
                        const name = root.monitor?.name;
                        const focusedHere = !name || Hypr.focusedMonitor?.name === name;
                        if (root.activeWsId !== cell.ws) {
                            if (name && Config.bar.workspaces.perMonitor)
                                Hypr.focusWorkspaceOnMonitor(cell.ws, name);
                            else
                                Hypr.focusWorkspace(cell.ws);
                        } else if (!focusedHere)
                            Hypr.focusMonitor(name);
                        else if (Config.bar.workspaces.specialWorkspaces)
                            Hypr.toggleSpecial("special");
                    }
                }

                readonly property string ruleIcon: Icons.matchIconRuleList(Hypr.trimWsName(wsName), GlobalConfig.bar.workspaces.workspaceIcons)

                Component {
                    id: shapeIndicator

                    Item {
                        id: shapeWrap

                        // A number is a little wider than the dot it replaces, so the cell widens
                        // into the room it needs rather than clipping the digit
                        implicitWidth: Math.max(cell.focused ? 12 : cell.occupied ? 10 : 8, shapeNum.implicitWidth)
                        implicitHeight: cell.focused ? 12 : cell.occupied ? 10 : 8

                        StyledRect {
                            id: shapeMark

                            anchors.centerIn: parent
                            implicitWidth: cell.focused ? 12 : cell.occupied ? 10 : 8
                            implicitHeight: implicitWidth
                            radius: cell.occupied ? Tokens.rounding.extraSmall : Tokens.rounding.full
                            color: cell.fgColour
                            // The number takes the cell over as the pointer arrives, so the mark
                            // shrinks back into the middle of it rather than sitting beside it
                            opacity: root.numbersShown ? 0 : 1
                            scale: root.numbersShown ? 0.5 : 1

                            Behavior on implicitWidth {
                                Anim {}
                            }

                            Behavior on opacity {
                                Anim {
                                    type: Anim.DefaultEffects
                                }
                            }

                            Behavior on scale {
                                Anim {}
                            }
                        }

                        StyledText {
                            id: shapeNum

                            anchors.centerIn: parent
                            text: String(cell.ws)
                            color: cell.fgColour
                            font: Tokens.font.label.medium
                            opacity: root.numbersShown ? 1 : 0
                            scale: root.numbersShown ? 1 : 0.6

                            Behavior on opacity {
                                Anim {
                                    type: Anim.DefaultEffects
                                }
                            }

                            Behavior on scale {
                                Anim {}
                            }
                        }
                    }
                }

                Component {
                    id: textIndicator

                    StyledText {
                        animate: true
                        text: {
                            if (cell.focused && Config.bar.workspaces.activeLabel)
                                return Config.bar.workspaces.activeLabel;
                            if ((cell.focused || cell.occupied) && Config.bar.workspaces.occupiedLabel)
                                return Config.bar.workspaces.occupiedLabel;
                            if (Config.bar.workspaces.label)
                                return Config.bar.workspaces.label;

                            const name = cell.wsName == cell.ws ? cell.ws : Hypr.trimWsName(cell.wsName)[0];
                            const capitalisation = Config.bar.workspaces.capitalisation;
                            if (capitalisation === BarWorkspaceCapitalisation.Upper)
                                return String(name).toUpperCase();
                            if (capitalisation === BarWorkspaceCapitalisation.Lower)
                                return String(name).toLowerCase();
                            return name;
                        }
                        color: cell.fgColour
                        font: Tokens.font.label.medium
                    }
                }

                Component {
                    id: iconIndicator

                    MaterialIcon {
                        fill: 1
                        grade: 25
                        text: cell.ruleIcon
                        color: cell.fgColour
                    }
                }

                Behavior on implicitWidth {
                    Anim {}
                }
            }
        }
    }
}
