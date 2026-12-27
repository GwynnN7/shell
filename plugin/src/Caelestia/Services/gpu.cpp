#include "gpu.hpp"

#include <qdir.h>
#include <qdiriterator.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qregularexpression.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <optional>
#include <utility>

#include "config/rootnodes.hpp"
#include "config/serviceconfig.hpp"
#include "sensorslib.hpp"

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr qreal k_microwattsPerWatt = 1'000'000.0;

std::optional<qreal> readDouble(const QString& path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return std::nullopt;
    }
    bool ok = false;
    const qreal v = f.readAll().trimmed().toDouble(&ok);
    f.close();
    return ok ? std::optional<qreal>(v) : std::nullopt;
}

std::optional<qreal> readFirstDouble(const QStringList& paths, bool requirePositive = false) {
    for (const QString& path : paths) {
        const auto v = readDouble(path);
        if (!v.has_value()) {
            continue;
        }
        if (requirePositive ? *v > 0.0 : *v >= 0.0) {
            return v;
        }
    }
    return std::nullopt;
}

qreal computeEffectiveLoad(qreal rawUsage, std::optional<qreal> power, std::optional<qreal> powerLimit) {
    return rawUsage * gpuutil::effectiveLoadFactor(power, powerLimit);
}

bool hasPrefixAndDigits(QStringView name, QLatin1StringView prefix) {
    if (name.size() <= prefix.size() || !name.startsWith(prefix)) {
        return false;
    }
    for (qsizetype i = prefix.size(); i < name.size(); ++i) {
        if (name[i] < u'0' || name[i] > u'9') {
            return false;
        }
    }
    return true;
}

QString cleanName(QString s) {
    static const QRegularExpression k_noise(u"\\(R\\)|\\(TM\\)|Graphics"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression k_spaces(u"\\s+"_s);
    s.replace(k_noise, {});
    s.replace(k_spaces, u" "_s);
    return s.trimmed();
}

QString parseNvidiaName(const QByteArray& out) {
    const QString first = QString::fromUtf8(out).split(u'\n').value(0).trimmed();
    return first.isEmpty() ? QString() : cleanName(first);
}

QString parseGlxinfoName(const QByteArray& out) {
    const QStringList lines = QString::fromUtf8(out).split(u'\n');
    for (const QString& line : lines) {
        const qsizetype idx = line.indexOf(u"Device:");
        if (idx < 0) {
            continue;
        }

        QString rest = line.mid(idx + 7);
        const qsizetype paren = rest.indexOf(u'(');
        if (paren >= 0) {
            rest = rest.left(paren);
        }

        const QString cleaned = cleanName(rest);
        if (!cleaned.isEmpty()) {
            return cleaned;
        }
    }

    return {};
}

QString parseLspciName(const QByteArray& out) {
    static const QRegularExpression k_lineRe(u"vga|3d controller|display"_s, QRegularExpression::CaseInsensitiveOption);

    const QStringList lines = QString::fromUtf8(out).split(u'\n');
    QString match;
    for (const QString& line : lines) {
        if (k_lineRe.match(line).hasMatch()) {
            match = line;
            break;
        }
    }

    if (match.isEmpty()) {
        return {};
    }

    static const QRegularExpression k_bracketRe(u"\\[([^\\]]+)\\][^\\[]*$"_s);
    const auto bracket = k_bracketRe.match(match);
    if (bracket.hasMatch()) {
        return cleanName(bracket.captured(1));
    }

    // Split on a colon followed by whitespace so the PCI slot ("00:02.0") is not
    // mistaken for the class/name separator ("controller: Device").
    static const QRegularExpression k_colonRe(u":\\s+(.+)"_s);
    const auto colon = k_colonRe.match(match);
    if (colon.hasMatch()) {
        return cleanName(colon.captured(1));
    }

    return {};
}

struct NameSource {
    QString program;
    QStringList args;
    QString (*parse)(const QByteArray&);
};

// Name probes in priority order; the first non-empty result wins. Which of them run
// depends on the resolved type.
const std::array<NameSource, 3>& nameSources() {
    static const std::array<NameSource, 3> k_sources = {
        {
            {
                .program = u"nvidia-smi"_s,
                .args = { u"--query-gpu=name"_s, u"--format=csv,noheader"_s },
                .parse = &parseNvidiaName,
            },
            {
                .program = u"glxinfo"_s,
                .args = { u"-B"_s },
                .parse = &parseGlxinfoName,
            },
            {
                .program = u"lspci"_s,
                .args = {},
                .parse = &parseLspciName,
            },
        },
    };
    return k_sources;
}

// Indices within nameSources(): nvidia-smi, then the driver-agnostic probes.
constexpr int k_nvidiaSource = 0;
constexpr int k_firstGenericSource = 1;

} // namespace

namespace gpuutil {

QList<DrmCard> discoverDrmCards() {
    static const std::array<QLatin1StringView, 2> k_powerNames = {
        QLatin1StringView("power1_average"),
        QLatin1StringView("power1_input"),
    };
    static const std::array<QLatin1StringView, 3> k_powerCapNames = {
        QLatin1StringView("power1_cap"),
        QLatin1StringView("power1_cap_default"),
        QLatin1StringView("power1_cap_max"),
    };

    QList<DrmCard> cards;
    QDirIterator it(u"/sys/class/drm"_s, QDir::Dirs | QDir::NoDotAndDotDot);
    while (it.hasNext()) {
        const QString path = it.next();
        if (!hasPrefixAndDigits(it.fileName(), QLatin1StringView("card"))) {
            continue;
        }
        const QString deviceDir = path + u"/device"_s;
        const QString busy = deviceDir + u"/gpu_busy_percent"_s;

        DrmCard card;
        if (QFile::exists(busy)) {
            card.busyFile = busy;
        }

        QDirIterator hwIt(deviceDir + u"/hwmon"_s, QDir::Dirs | QDir::NoDotAndDotDot);
        while (hwIt.hasNext()) {
            const QString hwDir = hwIt.next();
            if (!hasPrefixAndDigits(hwIt.fileName(), QLatin1StringView("hwmon"))) {
                continue;
            }
            QStringList powerFiles;
            for (const auto name : k_powerNames) {
                const QString candidate = hwDir + u'/' + name;
                if (QFile::exists(candidate)) {
                    powerFiles << candidate;
                }
            }
            QStringList powerCapFiles;
            for (const auto name : k_powerCapNames) {
                const QString candidate = hwDir + u'/' + name;
                if (QFile::exists(candidate)) {
                    powerCapFiles << candidate;
                }
            }
            // Only pair power draw with a power cap to avoid mixing package sensors into GPU power
            if (!powerFiles.isEmpty() && !powerCapFiles.isEmpty()) {
                card.powerFiles = std::move(powerFiles);
                card.powerCapFiles = std::move(powerCapFiles);
                break;
            }
        }

        if (card.busyFile.isEmpty() && card.powerFiles.isEmpty()) {
            continue;
        }

        const QString canonical = QFileInfo(deviceDir).canonicalFilePath();
        const qsizetype slash = canonical.lastIndexOf(u'/');
        card.pdev = (slash >= 0 ? canonical.mid(slash + 1) : canonical).toLower();
        cards << std::move(card);
    }
    return cards;
}

CardPower readCardPower(const DrmCard& card) {
    const auto powerUw = readFirstDouble(card.powerFiles);
    const auto capUw = readFirstDouble(card.powerCapFiles, true);
    return {
        .watts = powerUw.has_value() ? std::optional<qreal>(*powerUw / k_microwattsPerWatt) : std::nullopt,
        .capWatts = capUw.has_value() ? std::optional<qreal>(*capUw / k_microwattsPerWatt) : std::nullopt,
    };
}

qreal effectiveLoadFactor(std::optional<qreal> power, std::optional<qreal> powerLimit) {
    if (!power.has_value() || !powerLimit.has_value() || *power < 0.0 || *powerLimit <= 0.0) {
        return 1.0;
    }
    return std::clamp(*power / *powerLimit, 0.0, 1.0);
}

} // namespace gpuutil

QList<gpuutil::DrmCard> Gpu::discoverGenericCards() {
    QList<gpuutil::DrmCard> cards;
    const auto allCards = gpuutil::discoverDrmCards();
    for (const auto& card : allCards) {
        if (!card.busyFile.isEmpty()) {
            cards << card;
        }
    }
    return cards;
}

Gpu::Gpu(QObject* parent)
    : TickingService(parent) {
    m_genericCards = discoverGenericCards();

    const auto* svc = caelestia::shell::config::ConfigSingleton::instance()->services();
    m_userType = svc->gpuType();
    m_effectiveLoad = svc->effectiveGpuLoad();
    QObject::connect(svc, &caelestia::shell::config::ServiceConfig::gpuTypeChanged, this, [this, svc] {
        const GpuType value = svc->gpuType();
        if (value == m_userType) {
            return;
        }
        m_userType = value;
        resolveGpu();
    });
    QObject::connect(svc, &caelestia::shell::config::ServiceConfig::effectiveGpuLoadChanged, this, [this, svc] {
        const bool value = svc->effectiveGpuLoad();
        if (value == m_effectiveLoad) {
            return;
        }
        m_effectiveLoad = value;
        syncDisplayedPercentage();
    });

    resolveGpu();
}

GpuType Gpu::type() const {
    return m_type;
}

QString Gpu::name() const {
    return m_name;
}

bool Gpu::detecting() const {
    return m_detecting;
}

qreal Gpu::percentage() const {
    return m_percentage;
}

qreal Gpu::effectivePercentage() const {
    return m_effectivePercentage;
}

qreal Gpu::temperature() const {
    return m_temperature;
}

qreal Gpu::power() const {
    return m_power;
}

qreal Gpu::powerLimit() const {
    return m_powerLimit;
}

void Gpu::setType(GpuType value) {
    if (value == m_type) {
        return;
    }
    m_type = value;
    if (m_type == GpuType::None) {
        resetUsage();
    }
    emit typeChanged();
}

void Gpu::setName(QString value) {
    if (value == m_name) {
        return;
    }
    m_name = std::move(value);
    emit nameChanged();
}

void Gpu::setDetecting(bool value) {
    if (value == m_detecting) {
        return;
    }
    m_detecting = value;
    emit detectingChanged();
}

void Gpu::tick() {
    if (m_type == GpuType::Generic) {
        readGenericUsage();
        readGpuTemperature();
    } else if (m_type == GpuType::Nvidia) {
        startNvidiaUsage();
    } else {
        resetUsage();
    }
}

void Gpu::resolveGpu() {
    // Supersede any chain still in flight so its callbacks cannot write stale state
    const int generation = ++m_generation;

    if (m_userType != GpuType::Auto) {
        setType(m_userType);
    }

    if (m_userType == GpuType::None) {
        setName({});
        setDetecting(false);
        return;
    }

    setName({});
    setDetecting(true);
    tryNameSource(m_userType == GpuType::Generic ? k_firstGenericSource : k_nvidiaSource, generation);
}

int Gpu::probeEnd() const {
    return m_userType == GpuType::Nvidia ? k_firstGenericSource : static_cast<int>(nameSources().size());
}

void Gpu::tryNameSource(int index, int generation) {
    const NameSource& src = nameSources().at(static_cast<std::size_t>(index));
    runProcess(src.program, src.args, [this, index, generation, parse = src.parse](const QByteArray& out) {
        finishNameSource(index, generation, parse(out));
    });
}

void Gpu::finishNameSource(int index, int generation, QString name) {
    if (generation != m_generation) {
        return; // superseded by a newer resolution
    }

    // Under Auto the NVIDIA name probe doubles as the type probe: a non-empty result
    // means an NVIDIA GPU is present and queryable.
    if (m_userType == GpuType::Auto && index == k_nvidiaSource) {
        if (!name.isEmpty())
            setType(GpuType::Nvidia);
        else
            setType(m_genericCards.isEmpty() ? GpuType::None : GpuType::Generic);

        if (m_type == GpuType::None) {
            setName({});
            setDetecting(false);
            return;
        }
    }

    if (!name.isEmpty()) {
        setName(std::move(name));
        setDetecting(false);
        return;
    }

    // Fall through to the next applicable source
    const int next = index + 1;
    if (next < probeEnd()) {
        tryNameSource(next, generation);
    } else {
        setName({});
        setDetecting(false);
    }
}

void Gpu::runProcess(const QString& program, const QStringList& args, std::function<void(const QByteArray&)> callback) {
    auto* proc = new QProcess(this);
    proc->setStandardErrorFile(QProcess::nullDevice());

    // Deliver the result exactly once, then tear the process down. A crash, a missing
    // binary or a failed run yields empty output so the caller can fall through
    // gracefully: only FailedToStart skips finished(), and a crash reports CrashExit there.
    const auto finish = [proc, callback = std::move(callback)](const QByteArray& out) {
        callback(out);
        proc->deleteLater();
    };

    QObject::connect(proc, &QProcess::finished, this, [finish, proc](int code, QProcess::ExitStatus status) {
        const bool ok = status == QProcess::NormalExit && code == 0; // Fail on crashes and non-zero exit codes
        finish(ok ? proc->readAllStandardOutput() : QByteArray());
    });
    QObject::connect(proc, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError err) {
        if (err == QProcess::FailedToStart) {
            finish(QByteArray());
        }
    });

    proc->start(program, args);
}

void Gpu::readGenericUsage() {
    qreal rawSum = 0.0;
    qreal effectiveSum = 0.0;
    int count = 0;
    qreal powerSum = 0.0;
    qreal capSum = 0.0;

    for (const gpuutil::DrmCard& card : std::as_const(m_genericCards)) {
        const auto busy = readDouble(card.busyFile);
        if (!busy.has_value()) {
            continue;
        }
        const qreal raw = std::clamp(*busy / 100.0, 0.0, 1.0);
        const gpuutil::CardPower power = gpuutil::readCardPower(card);

        // Only count cards that report both power draw and a power cap
        if (power.watts.has_value() && power.capWatts.has_value()) {
            powerSum += *power.watts;
            capSum += *power.capWatts;
        }

        rawSum += raw;
        effectiveSum += computeEffectiveLoad(raw, power.watts, power.capWatts);
        ++count;
    }

    const qreal newRaw = count > 0 ? rawSum / count : 0.0;
    const qreal newEffective = count > 0 ? effectiveSum / count : 0.0;
    updateUsage(newRaw, newEffective);
    updatePower(powerSum, capSum);
}

void Gpu::startNvidiaUsage() {
    if (m_nvidiaQuerying) {
        return;
    }
    m_nvidiaQuerying = true;
    const int generation = m_generation;
    runProcess(u"nvidia-smi"_s,
        { u"--query-gpu=utilization.gpu,temperature.gpu,power.draw,power.limit"_s, u"--format=csv,noheader,nounits"_s },
        [this, generation](const QByteArray& out) {
            m_nvidiaQuerying = false;

            // The type moved out from under the sample, so it no longer describes the GPU
            if (generation != m_generation) {
                return;
            }

            const QByteArray firstLine = out.trimmed().split('\n').value(0);
            const QList<QByteArray> parts = firstLine.split(',');
            if (parts.size() < 2) {
                return;
            }
            bool ok1 = false;
            bool ok2 = false;
            const qreal rawUsage = std::clamp(parts.at(0).trimmed().toDouble(&ok1) / 100.0, 0.0, 1.0);
            const qreal temp = parts.at(1).trimmed().toDouble(&ok2);

            // Absent or "[N/A]" on boards that don't report power or power limit
            bool okPower = false;
            const qreal parsedPower = parts.size() > 2 ? parts.at(2).trimmed().toDouble(&okPower) : 0.0;
            const std::optional<qreal> power =
                okPower && parsedPower >= 0.0 ? std::optional<qreal>(parsedPower) : std::nullopt;

            bool okLimit = false;
            const qreal parsedLimit = parts.size() > 3 ? parts.at(3).trimmed().toDouble(&okLimit) : 0.0;
            const std::optional<qreal> limit =
                okLimit && parsedLimit > 0.0 ? std::optional<qreal>(parsedLimit) : std::nullopt;

            if (ok1) {
                updateUsage(rawUsage, computeEffectiveLoad(rawUsage, power, limit));
            }
            if (ok2 && std::abs(temp - m_temperature) > 0.05) {
                m_temperature = temp;
                emit temperatureChanged();
            }
            updatePower(power.value_or(0.0), limit.value_or(0.0));
        });
}

void Gpu::readGpuTemperature() {
    const auto t = sensorslib::gpuPciAverageTemp();
    const qreal newTemp = t.value_or(0.0);
    if (std::abs(newTemp - m_temperature) > 0.05) {
        m_temperature = newTemp;
        emit temperatureChanged();
    }
}

void Gpu::updateUsage(qreal rawUsage, qreal effectiveUsage) {
    m_rawPercentage = rawUsage;
    if (std::abs(effectiveUsage - m_effectivePercentage) > 0.0001) {
        m_effectivePercentage = effectiveUsage;
        emit effectivePercentageChanged();
    }
    syncDisplayedPercentage();
}

void Gpu::updatePower(qreal power, qreal powerLimit) {
    if (std::abs(power - m_power) > 0.05) {
        m_power = power;
        emit powerChanged();
    }
    if (std::abs(powerLimit - m_powerLimit) > 0.05) {
        m_powerLimit = powerLimit;
        emit powerLimitChanged();
    }
}

void Gpu::syncDisplayedPercentage() {
    const qreal target = m_effectiveLoad ? m_effectivePercentage : m_rawPercentage;
    if (std::abs(target - m_percentage) > 0.0001) {
        m_percentage = target;
        emit percentageChanged();
    }
}

void Gpu::resetUsage() {
    updateUsage(0.0, 0.0);
    if (std::abs(m_temperature) > 0.05) {
        m_temperature = 0.0;
        emit temperatureChanged();
    }
    updatePower(0.0, 0.0);
}

} // namespace caelestia::shell::services
