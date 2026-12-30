#pragma once

#include <qfuturewatcher.h>
#include <qlist.h>
#include <qqmlintegration.h>
#include <qstring.h>
#include <qtimer.h>
#include <qvariant.h>

#include <chrono>
#include <cstdint>
#include <string>
#include <unordered_map>
#include <vector>

#include "gpu.hpp"
#include "service.hpp"

namespace caelestia::shell::services {

class Processes : public Service {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QVariantList processes READ processes NOTIFY processesChanged)
    Q_PROPERTY(bool hasGpu READ hasGpu NOTIFY processesChanged)
    Q_PROPERTY(bool hasVram READ hasVram NOTIFY processesChanged)

public:
    explicit Processes(QObject* parent = nullptr);
    ~Processes() override;

    [[nodiscard]] QVariantList processes() const;
    [[nodiscard]] bool hasGpu() const;
    [[nodiscard]] bool hasVram() const;

    Q_INVOKABLE void refresh();
    Q_INVOKABLE [[nodiscard]] QVariantMap details(int pid) const;
    Q_INVOKABLE [[nodiscard]] int dbusServicePid(const QString& service) const;
    Q_INVOKABLE [[nodiscard]] bool sameProcessTree(int pidA, int pidB) const;

signals:
    void processesChanged();

private:
    struct CachedDrmFd {
        std::string fdName;
        std::string device;
        std::string clientId;
    };

    struct CachedSocketOwner {
        int pid = 0;
        std::uint64_t startTime = 0;
    };

    struct ProcPrev {
        std::uint64_t cpuTicks = 0;
        std::uint64_t ioBytes = 0;
        std::uint64_t netBytes = 0;

        bool hasOwner = false;
        bool mine = false;

        bool hasMetadata = false;
        bool kernel = false;
        std::string rawComm;
        std::uint64_t startCode = 0;
        std::string name;
        QString command;
        std::string app;

        bool ioDenied = false;
        bool fdDenied = false;
        bool pssDenied = false;

        bool hasPss = false;
        std::uint64_t pssBytes = 0;
        std::uint64_t pssRssBytes = 0;
        std::chrono::steady_clock::time_point nextPssRefresh;

        bool fdDiscovered = false;
        std::vector<CachedDrmFd> drmFds;
        std::chrono::steady_clock::time_point nextFdDiscovery;
    };

    struct DrmClientPrev {
        std::unordered_map<std::string, std::uint64_t> engines;
        std::unordered_map<std::string, std::uint64_t> cycles;
        std::unordered_map<std::string, std::uint64_t> totalCycles;
    };

    struct ProcKey {
        int pid = 0;
        std::uint64_t startTime = 0;

        bool operator==(const ProcKey& other) const = default;
    };

    struct ProcKeyHash {
        std::size_t operator()(const ProcKey& k) const noexcept;
    };

    struct DrmClientKey {
        int pid = 0;
        std::uint64_t startTime = 0;
        std::string device;
        std::string clientId;

        bool operator==(const DrmClientKey& other) const = default;
    };

    struct DrmClientKeyHash {
        std::size_t operator()(const DrmClientKey& k) const noexcept;
    };

    struct SnapshotState {
        std::unordered_map<ProcKey, ProcPrev, ProcKeyHash> previous;
        std::unordered_map<DrmClientKey, DrmClientPrev, DrmClientKeyHash> previousDrm;
        std::unordered_map<std::uint64_t, CachedSocketOwner> socketOwners;
        std::uint64_t previousCpuTotal = 0;
        bool hasPrevious = false;
        std::chrono::steady_clock::time_point previousTime{};
    };

    struct SnapshotResult {
        int generation = 0;
        bool publish = false;
        bool hasGpu = false;
        bool hasVram = false;
        QVariantList rows;
        SnapshotState nextState;
    };

    void start() override;
    void stop() override;

    void scheduleScan(bool publish);
    void onScanFinished();

    [[nodiscard]] static SnapshotResult takeSnapshot(SnapshotState state, int generation, bool publish,
        const QList<gpuutil::DrmCard>& drmPowerCards, const QString& ssExecutable, const QString& nvidiaSmiExecutable,
        const std::vector<std::string>& nvidiaRuntimeStatusFiles);

    QVariantList m_processes;
    bool m_hasGpu = false;
    bool m_hasVram = false;
    bool m_running = false;
    bool m_warmedUp = false;
    int m_generation = 0;

    QList<gpuutil::DrmCard> m_drmPowerCards;
    QString m_ssExecutable;
    QString m_nvidiaSmiExecutable;
    std::vector<std::string> m_nvidiaRuntimeStatusFiles;
    SnapshotState m_state;
    QTimer* const m_timer;
    QFutureWatcher<SnapshotResult>* const m_futureWatcher;
};

} // namespace caelestia::shell::services
