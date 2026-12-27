#pragma once

#include <qlist.h>
#include <qprocess.h>
#include <qqmlintegration.h>
#include <qstringlist.h>

#include <optional>

#include "config/enums.hpp"
#include "tickingservice.hpp"

namespace caelestia::shell::services {

using GpuType = config::GpuType::Enum;

namespace gpuutil {

struct DrmCard {
    QString pdev;
    QString busyFile;
    QStringList powerFiles;
    QStringList powerCapFiles;
};

struct CardPower {
    std::optional<qreal> watts;
    std::optional<qreal> capWatts;
};

[[nodiscard]] QList<DrmCard> discoverDrmCards();
[[nodiscard]] CardPower readCardPower(const DrmCard& card);
[[nodiscard]] qreal effectiveLoadFactor(std::optional<qreal> power, std::optional<qreal> powerLimit);

} // namespace gpuutil

class Gpu : public TickingService {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(caelestia::shell::config::GpuType::Enum type READ type NOTIFY typeChanged)
    Q_PROPERTY(QString name READ name NOTIFY nameChanged)
    Q_PROPERTY(bool detecting READ detecting NOTIFY detectingChanged)
    Q_PROPERTY(qreal percentage READ percentage NOTIFY percentageChanged)
    Q_PROPERTY(qreal effectivePercentage READ effectivePercentage NOTIFY effectivePercentageChanged)
    Q_PROPERTY(qreal temperature READ temperature NOTIFY temperatureChanged)
    // Board power draw in watts; 0 when the GPU can't report it
    Q_PROPERTY(qreal power READ power NOTIFY powerChanged)
    // Power cap/limit in watts; 0 when the GPU can't report it
    Q_PROPERTY(qreal powerLimit READ powerLimit NOTIFY powerLimitChanged)

public:
    explicit Gpu(QObject* parent = nullptr);

    [[nodiscard]] GpuType type() const;
    [[nodiscard]] QString name() const;
    [[nodiscard]] bool detecting() const;
    [[nodiscard]] qreal percentage() const;
    [[nodiscard]] qreal effectivePercentage() const;
    [[nodiscard]] qreal temperature() const;
    [[nodiscard]] qreal power() const;
    [[nodiscard]] qreal powerLimit() const;

signals:
    void typeChanged();
    void nameChanged();
    void detectingChanged();
    void percentageChanged();
    void effectivePercentageChanged();
    void temperatureChanged();
    void powerChanged();
    void powerLimitChanged();

protected:
    void tick() override;

private:
    [[nodiscard]] static QList<gpuutil::DrmCard> discoverGenericCards();

    // Applies the user override, or probes for the type when it is Auto. Supersedes any
    // chain still in flight and drops the old name until the new source answers.
    void resolveGpu();

    // One past the last name source the running chain may advance to
    [[nodiscard]] int probeEnd() const;

    void tryNameSource(int index, int generation);
    void finishNameSource(int index, int generation, QString name);

    void readGenericUsage();
    void startNvidiaUsage();
    void readGpuTemperature();
    void updateUsage(qreal rawUsage, qreal effectiveUsage);
    void updatePower(qreal power, qreal powerLimit);
    void syncDisplayedPercentage();
    void resetUsage();

    // Runs a one-shot process, delivering its stdout to callback exactly once (empty
    // output if it fails, crashes or never starts), then tears the process down.
    void runProcess(const QString& program, const QStringList& args, std::function<void(const QByteArray&)> callback);

    void setType(GpuType value);
    void setName(QString value);
    void setDetecting(bool value);

    // The config override, Auto meaning "resolve by probing". Read only to decide
    // whether to probe and which name sources apply; never exposed.
    GpuType m_userType = GpuType::Auto;
    GpuType m_type = GpuType::None;
    bool m_effectiveLoad = false;
    // The raw device name, empty while detecting and when there is no GPU to name
    QString m_name;
    bool m_detecting = false;
    qreal m_rawPercentage = 0.0;
    qreal m_effectivePercentage = 0.0;
    qreal m_percentage = 0.0;
    qreal m_temperature = 0.0;
    qreal m_power = 0.0;
    qreal m_powerLimit = 0.0;

    // /sys/class/drm cards with gpu_busy_percent (and optional hwmon power files),
    // enumerated once at construction and reused by resolution and the tick path.
    QList<gpuutil::DrmCard> m_genericCards;

    // Bumped per resolution so callbacks from a superseded probe are dropped
    int m_generation = 0;
    bool m_nvidiaQuerying = false;
};

} // namespace caelestia::shell::services
