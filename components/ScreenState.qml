import Quickshell

PersistentProperties {
    id: root

    required property ShellScreen modelData
    // Drawer visibilities
    property bool bar
    property bool osd
    property bool session
    // NOTE(fork): the session menu is up and wants what is behind it blurred (daemons/BlurController.qml)
    property bool sessionBlur
    property bool launcher
    property bool dashboard
    property bool utilities
    property bool sidebar
    property bool overview
    // NOTE(fork): the tray's shortcut has the bar out and the tray open, until it is pressed again or
    // the pointer has been to the bar and left
    property bool tray
    // NOTE(fork): Alt+Tab is cycling through the windows in the overview, and the address of the one
    // it is on (see modules/switcher/Switcher.qml). Empty when it is not
    property string switchPick
    // The phone whose storage the sidebar is browsing, empty while its tabs are showing. The file
    // explorer takes the card over rather than having a panel of its own (see
    // modules/notifpopout/Content.qml), and only for as long as the sidebar stays open
    property string pluginPanel
    property string pluginPanelArgument
    // The timer panel is showing in the sidebar in place of its tabs, opened from the timer button in the
    // utilities panel (see modules/notifpopout/Content.qml). Cleared as the sidebar closes, so it does not
    // greet the next open
    property bool timerPane
    // The dino game is up in place of the sidebar's empty notification dock, started with space
    // (see modules/notifpopout/Content.qml). Cleared as the sidebar closes, and kept here so the
    // drawer knows to take the keyboard for it
    property bool dinoGame
    // The dashboard's process list is open, so the drawer takes the keyboard for its search field
    // (see modules/dashboard/Performance.qml). Cleared as the list closes or its tab goes away
    property bool processList
    // The desktop's widget layout is being rearranged: the cards are draggable and snap to the grid
    property bool widgetEdit
    // NOTE(fork): the desktop editor - the whole desktop pulled back into a card with a toolbar and a
    // drawer round it, opened from the desktop's right-click menu (see modules/background/DeskEditor.qml).
    // It rearranges through widgetEdit above, so the cards inside the card drag exactly as they do on
    // the full-size desktop. Which drawer page to open with is a request the editor takes as it opens
    property bool deskEdit
    property string deskEditPage
    // Which panel the desk editor has open to customise ("dashboard", "utilities", ...), so the panel
    // can switch to its own editing for it
    property string deskEditPanel
    // NOTE(fork): a tile being dragged from the desk editor's drawer onto the dashboard. The drawer
    // and the dashboard are different windows, so the drawer, which keeps the pointer for as long as
    // the button is held, says what is being dragged and where (in screen coordinates, which both
    // windows share) and the dashboard places it (DeskDashTray.qml, DashGrid.qml)
    property string deskDragId
    property point deskDragPos
    property point deskDragGrab
    // Text to put in the launcher's search field as it opens, for the things that want the launcher
    // in one of its modes rather than on apps - press and hold on the wallpaper, which opens it on
    // the wallpaper switcher. The launcher clears this as it takes it (see modules/launcher/Content.qml),
    // so it is a request, not a setting
    property string launcherSearchRequest
    // Transient toggle for the compact clipboard popup in the launcher; cleared whenever the
    // launcher closes so it does not reopen in clipboard mode next time
    property bool launcherClipboardMode
    // NOTE(fork): the launcher was opened on its emoji picker by the shortcut, so a second press closes it
    property bool launcherEmojiMode
    // Which tab the sidebar's top card is showing, as one of the enabled tab keys (see
    // services/SidebarTabs.qml). Kept as a key rather than an index so turning a tab off doesn't
    // make the remembered position point at whichever tab took its place. Kept here so it
    // survives the sidebar closing, and so the swipe gestures can move it without reaching into
    // a panel
    property string notifPopoutTabKey: "notifications"
    // Dashboard state
    property int dashboardTab
    // NOTE(fork): the same tab by its id, which is what is remembered: reordering or hiding tabs
    // changes which one an index means. Set this one to open a particular tab
    property string dashboardTabId
    property date dashboardDate: new Date()

    signal deskDragDropped
    // Asks the overview to turn its page (-1 back, 1 forward), for the swipe gestures
    signal overviewPageRequested(int delta)
    // NOTE(fork): from the overview back to the switcher: the pointer or the arrow keys moved the pick,
    // or Enter took it
    signal switchPointed(string address)
    signal switchStepped(int delta)
    signal switchAccepted

    onLauncherChanged: {
        if (!root.launcher) {
            root.launcherClipboardMode = false;
            root.launcherEmojiMode = false;
        }
    }
}
