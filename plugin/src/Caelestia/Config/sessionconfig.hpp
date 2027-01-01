#pragma once

#include <qstring.h>
#include <qstringlist.h>
#include <qvariantlist.h>

#include "settings/objectnode.hpp"
#include "common.hpp"
#include "enums.hpp"

namespace caelestia::shell::config {

using Qt::StringLiterals::operator""_s;

class SessionIcons : public settings::ObjectNode {
    CONFIG_NODE(SessionIcons, settings::ObjectNode)

    CONFIG_PROPERTY(QString, logout, u"logout"_s)
    CONFIG_PROPERTY(QString, shutdown, u"power_settings_new"_s)
    CONFIG_PROPERTY(QString, sleep, u"bedtime"_s)
    CONFIG_PROPERTY(QString, hibernate, u"mode_standby"_s)
    CONFIG_PROPERTY(QString, reboot, u"cached"_s)
};

class SessionCommands : public settings::ObjectNode {
    CONFIG_NODE(SessionCommands, settings::ObjectNode)

    CONFIG_PROPERTY(QStringList, logout, { u"logout"_s })
    CONFIG_PROPERTY(QStringList, shutdown, { u"poweroff"_s })
    CONFIG_PROPERTY(QStringList, sleep, { u"suspend"_s })
    CONFIG_PROPERTY(QStringList, hibernate, { u"hibernate"_s })
    CONFIG_PROPERTY(QStringList, reboot, { u"reboot"_s })
};

class SessionConfig : public settings::ObjectNode {
    CONFIG_NODE(SessionConfig, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_ENUM_PROPERTY(SessionStyle, style, SessionStyle::Dial)
    // Which edge of the screen it can be dragged open from, and where the classic menu sits
    CONFIG_ENUM_PROPERTY(PanelSide, side, PanelSide::Right)
    CONFIG_PROPERTY(int, dragThreshold, 30)
    CONFIG_PROPERTY(bool, vimKeybinds, false)
    CONFIG_SUBOBJECT(SessionIcons, icons)
    CONFIG_SUBOBJECT(SessionCommands, commands)
    // Which actions are on the session menu, from the top down (ids: lock, logout, shutdown, sleep,
    // hibernate, reboot). Hibernating needs swap set up for it, so it is off until switched on
    CONFIG_LIST(EntryList, entries,
        DEFAULT_ARG({
            LIST_ENTRY(lock, true),
            LIST_ENTRY(logout, true),
            LIST_ENTRY(shutdown, true),
            LIST_ENTRY(sleep, true),
            LIST_ENTRY(hibernate, false),
            LIST_ENTRY(reboot, true),
        }))
};

} // namespace caelestia::shell::config
