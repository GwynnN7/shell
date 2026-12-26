#include "rootnodes.hpp"

#include <qjsonobject.h>

#include "core/toaster.hpp"
#include "util/i18n.hpp"
#include "common.hpp"

namespace caelestia::shell::config {

using Qt::StringLiterals::operator""_s;

namespace detail {

using util::i18n::mark;
using util::i18n::markN;

void loaded(ConfigKind kind, settings::RootNode* layer, const QString& screen) {
    if (kind != ConfigKind::Shell || !screen.isEmpty())
        return;

    const auto* config = static_cast<ConfigRoot*>(layer);
    if (!config->utilities()->toasts()->configLoaded())
        return;

    const auto issues = static_cast<int>(config->diagnostics().count());
    const auto message = issues > 0
                             ? markN(u"Config loaded with %n issue."_s, u"Config loaded with %n issues."_s, issues)
                             : mark(u"Config loaded successfully!"_s);
    Toaster::instance()->toast(mark(u"Config loaded"_s), message, issues > 0 ? u"settings_alert"_s : u"rule_settings"_s,
        issues > 0 ? Toast::Type::Warning : Toast::Type::Info);
}

void loadFailed(ConfigKind kind, const QString& error, const QString& screen) {
    QString title;
    if (kind == ConfigKind::Tokens)
        title = screen.isEmpty() ? mark(u"Failed to parse token config"_s)
                                 // TRANSLATORS: %1 = a monitor name
                                 : mark(u"Failed to parse token config for %1"_s, { screen });
    else
        title =
            // TRANSLATORS: %1 = a monitor name
            screen.isEmpty() ? mark(u"Failed to parse config"_s) : mark(u"Failed to parse config for %1"_s, { screen });
    Toaster::instance()->toast(title, error, u"settings_alert"_s, Toast::Type::Warning);
}

void saveFailed(ConfigKind kind, const QString& error, const QString& screen) {
    if (kind != ConfigKind::Shell)
        return;

    const auto title =
        // TRANSLATORS: %1 = a monitor name
        screen.isEmpty() ? mark(u"Failed to save config"_s) : mark(u"Failed to save config for %1"_s, { screen });
    Toaster::instance()->toast(title, error, u"settings_alert"_s, Toast::Type::Error);
}

} // namespace detail

namespace {

bool migratePowerAndGameMode(QJsonObject& json) {
    bool changed = false;

    auto general = json.value(u"general"_s).toObject();
    auto battery = general.value(u"battery"_s).toObject();
    auto pm = battery.value(u"powerManagement"_s).toObject();
    auto behaviours = pm.value(u"profileBehaviors"_s).toObject();

    // Legacy powerManagement.pauseGraphInPowerSaver -> profileBehaviors.powerSaver.reducePolling
    if (pm.contains(u"pauseGraphInPowerSaver"_s)) {
        const auto val = pm.take(u"pauseGraphInPowerSaver"_s);
        if (val.isBool()) {
            auto ps = behaviours.value(u"powerSaver"_s).toObject();
            if (!ps.contains(u"reducePolling"_s))
                ps.insert(u"reducePolling"_s, val);
            behaviours.insert(u"powerSaver"_s, ps);
        }
        changed = true;
    }

    // Legacy powerManagement.pauseVisualisersInPowerSaver -> powerSaver.{pauseVisualisers, pauseWallpaper}
    if (pm.contains(u"pauseVisualisersInPowerSaver"_s)) {
        const auto val = pm.take(u"pauseVisualisersInPowerSaver"_s);
        if (val.isBool()) {
            auto ps = behaviours.value(u"powerSaver"_s).toObject();
            if (!ps.contains(u"pauseVisualisers"_s))
                ps.insert(u"pauseVisualisers"_s, val);
            if (!ps.contains(u"pauseWallpaper"_s))
                ps.insert(u"pauseWallpaper"_s, val);
            behaviours.insert(u"powerSaver"_s, ps);
        }
        changed = true;
    }

    // Legacy utilities.gameMode -> general.battery.powerManagement.profileBehaviors.gameMode
    auto utilities = json.value(u"utilities"_s).toObject();
    if (utilities.contains(u"gameMode"_s)) {
        const auto legacyGmVal = utilities.take(u"gameMode"_s);
        if (utilities.isEmpty())
            json.remove(u"utilities"_s);
        else
            json.insert(u"utilities"_s, utilities);

        if (legacyGmVal.isObject()) {
            const auto legacyGm = legacyGmVal.toObject();
            if (legacyGm.value(u"options"_s).isObject()) {
                auto gm = behaviours.value(u"gameMode"_s).toObject();
                auto remaining = legacyGm.value(u"options"_s).toObject();

                const auto extractEffect = [&](const QString& key, const QString& prop, bool allowEnable) {
                    QString state;
                    if (remaining.contains(key)) {
                        const auto v = remaining.value(key);
                        const bool isOff = (v.isDouble() && v.toInt() == 0) || (v.isBool() && !v.toBool());
                        const bool isOn = allowEnable && ((v.isDouble() && v.toInt() == 1) || (v.isBool() && v.toBool()));
                        if (isOff) {
                            state = u"disable"_s;
                            remaining.remove(key);
                        } else if (isOn) {
                            state = u"enable"_s;
                            remaining.remove(key);
                        }
                    }
                    if (!gm.contains(prop))
                        gm.insert(prop, state);
                };

                extractEffect(u"animations:enabled"_s, u"disableAnimations"_s, true);
                extractEffect(u"decoration:blur:enabled"_s, u"disableBlur"_s, true);
                extractEffect(u"decoration:shadow:enabled"_s, u"disableShadows"_s, true);
                extractEffect(u"decoration:rounding"_s, u"disableRounding"_s, false);

                if (!gm.contains(u"options"_s))
                    gm.insert(u"options"_s, remaining);

                behaviours.insert(u"gameMode"_s, gm);
            }
        }
        changed = true;
    }

    if (!changed)
        return false;

    if (behaviours.isEmpty())
        pm.remove(u"profileBehaviors"_s);
    else
        pm.insert(u"profileBehaviors"_s, behaviours);

    if (pm.isEmpty())
        battery.remove(u"powerManagement"_s);
    else
        battery.insert(u"powerManagement"_s, pm);

    if (battery.isEmpty())
        general.remove(u"battery"_s);
    else
        general.insert(u"battery"_s, battery);

    if (general.isEmpty())
        json.remove(u"general"_s);
    else
        json.insert(u"general"_s, general);

    return true;
}

} // namespace

ConfigRoot::ConfigRoot(const QString& path, ConfigRoot* fallback, QObject* parent)
    : RootNode(true, path, fallback, parent)
    , m_fontTokens(new FontTokens(this)) {
    bindTokens();
}

const FontTokens* ConfigRoot::fontTokens() const {
    return m_fontTokens;
}

bool ConfigRoot::migrateJson(QJsonObject& json) {
    // Only migrate the global shell.json layer; per-monitor overlays do not carry these keys
    if (fallbackNode())
        return false;

    bool changed = false;
    changed |= migratePowerAndGameMode(json);
    return changed;
}

void ConfigRoot::bindTokens() {
    const auto* tokens = TokensSingleton::instance()->appearance();
    m_appearance->rounding()->bindTokens(tokens->rounding());
    m_appearance->spacing()->bindTokens(tokens->spacing());
    m_appearance->padding()->bindTokens(tokens->padding());
    if (!fallbackNode())
        m_appearance->anim()->durations()->bindTokens(tokens->animDurations());

    m_fontTokens->bindFont(m_appearance->font());
}

TokensRoot::TokensRoot(const QString& path, TokensRoot* fallback, QObject* parent)
    : RootNode(true, path, fallback, parent) {}

SETTINGS_SINGLETON_IMPL(ConfigSingleton, ConfigRoot, configDir(), monitorConfigDir(), u"shell.json"_s,
    detail::Handler<detail::ConfigKind::Shell>)
SETTINGS_SINGLETON_IMPL(TokensSingleton, TokensRoot, configDir(), monitorConfigDir(), u"shell-tokens.json"_s,
    detail::Handler<detail::ConfigKind::Tokens>)

} // namespace caelestia::shell::config
