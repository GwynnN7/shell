#include "processes.hpp"

#include <qdbusconnection.h>
#include <qdbusconnectioninterface.h>
#include <qdbusreply.h>
#include <qprocess.h>
#include <qstandardpaths.h>
#include <qtconcurrentrun.h>

#include <dirent.h>
#include <fcntl.h>
#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cctype>
#include <cerrno>
#include <charconv>
#include <cmath>
#include <limits>
#include <optional>
#include <string>
#include <string_view>
#include <unordered_set>
#include <utility>
#include <vector>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr int k_warmupMs = 500;
constexpr int k_pollIntervalMs = 2000;
constexpr int k_subprocessTimeoutMs = 1200;
constexpr qsizetype k_maxCommandLength = 300;
constexpr int k_maxParentDepth = 4;
constexpr double k_kib = 1024.0;
constexpr double k_mib = 1024.0 * 1024.0;
constexpr double k_gib = 1024.0 * 1024.0 * 1024.0;
constexpr double k_tib = 1024.0 * 1024.0 * 1024.0 * 1024.0;

[[nodiscard]] std::uint64_t pageSizeBytes() {
    static const std::uint64_t k_pageSize = [] {
        const long v = ::sysconf(_SC_PAGESIZE);
        return v > 0 ? static_cast<std::uint64_t>(v) : std::uint64_t{ 4096 };
    }();
    return k_pageSize;
}

[[nodiscard]] uid_t ownUid() {
    static const uid_t k_uid = ::getuid();
    return k_uid;
}

[[nodiscard]] double clockTicksPerSecond() {
    static const double k_ticks = [] {
        const long v = ::sysconf(_SC_CLK_TCK);
        return v > 0 ? static_cast<double>(v) : 100.0;
    }();
    return k_ticks;
}

[[nodiscard]] std::string readSymlinkTarget(const char* path) {
    std::array<char, 4096> buf{};
    const ssize_t len = ::readlink(path, buf.data(), buf.size() - 1);
    if (len <= 0) {
        return {};
    }
    return { buf.data(), static_cast<std::size_t>(len) };
}

[[nodiscard]] QString userNameForUid(uid_t uid) {
    long bufSize = ::sysconf(_SC_GETPW_R_SIZE_MAX);
    if (bufSize <= 0) {
        bufSize = 16384;
    }
    std::vector<char> buf(static_cast<std::size_t>(bufSize));
    passwd pwd{};
    passwd* result = nullptr;
    if (::getpwuid_r(uid, &pwd, buf.data(), buf.size(), &result) == 0 && result && result->pw_name) {
        return QString::fromUtf8(result->pw_name);
    }
    return QString::number(uid);
}

[[nodiscard]] int countOpenFds(int pid) {
    const std::string fdDirPath = "/proc/" + std::to_string(pid) + "/fd";
    DIR* const dir = ::opendir(fdDirPath.c_str());
    if (!dir) {
        return -1;
    }
    int count = 0;
    while (const dirent* const entry = ::readdir(dir)) {
        if (entry->d_name[0] == '.' &&
            (entry->d_name[1] == '\0' || (entry->d_name[1] == '.' && entry->d_name[2] == '\0'))) {
            continue;
        }
        ++count;
    }
    ::closedir(dir);
    return count;
}

[[nodiscard]] std::optional<std::string> readFileBytes(const char* path) {
    const int fd = ::open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        return std::nullopt;
    }

    std::string out;
    std::array<char, 4096> buf{};
    for (;;) {
        const ssize_t n = ::read(fd, buf.data(), buf.size());
        if (n > 0) {
            out.append(buf.data(), static_cast<std::size_t>(n));
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            break;
        }
    }
    ::close(fd);
    return out;
}

[[nodiscard]] std::string_view trimView(std::string_view sv) {
    while (!sv.empty() && std::isspace(static_cast<unsigned char>(sv.front()))) {
        sv.remove_prefix(1);
    }
    while (!sv.empty() && std::isspace(static_cast<unsigned char>(sv.back()))) {
        sv.remove_suffix(1);
    }
    return sv;
}

[[nodiscard]] std::string toLowerAscii(std::string_view sv) {
    std::string out;
    out.reserve(sv.size());
    for (char c : sv) {
        out.push_back(static_cast<char>(std::tolower(static_cast<unsigned char>(c))));
    }
    return out;
}

[[nodiscard]] bool equalsLowerAscii(std::string_view sv, std::string_view lowerTarget) {
    if (sv.size() != lowerTarget.size()) {
        return false;
    }
    for (std::size_t i = 0; i < sv.size(); ++i) {
        if (static_cast<char>(std::tolower(static_cast<unsigned char>(sv[i]))) != lowerTarget[i]) {
            return false;
        }
    }
    return true;
}

[[nodiscard]] bool containsLowerAscii(std::string_view haystack, std::string_view lowerNeedle) {
    if (lowerNeedle.empty() || haystack.size() < lowerNeedle.size()) {
        return false;
    }
    for (std::size_t i = 0; i + lowerNeedle.size() <= haystack.size(); ++i) {
        if (equalsLowerAscii(haystack.substr(i, lowerNeedle.size()), lowerNeedle)) {
            return true;
        }
    }
    return false;
}

[[nodiscard]] std::optional<std::uint64_t> parseUint64Exact(std::string_view sv) {
    if (sv.empty()) {
        return std::nullopt;
    }
    std::uint64_t value = 0;
    const auto [ptr, ec] = std::from_chars(sv.data(), sv.data() + sv.size(), value);
    if (ec != std::errc{} || ptr != sv.data() + sv.size()) {
        return std::nullopt;
    }
    return value;
}

[[nodiscard]] std::optional<int> parseIntPrefix(std::string_view sv) {
    if (sv.empty()) {
        return std::nullopt;
    }
    int value = 0;
    const auto [ptr, ec] = std::from_chars(sv.data(), sv.data() + sv.size(), value);
    if (ec != std::errc{} || ptr == sv.data()) {
        return std::nullopt;
    }
    return value;
}

[[nodiscard]] std::optional<std::uint64_t> parseUint64Prefix(std::string_view sv) {
    if (sv.empty()) {
        return std::nullopt;
    }
    std::uint64_t value = 0;
    const auto [ptr, ec] = std::from_chars(sv.data(), sv.data() + sv.size(), value);
    if (ec != std::errc{} || ptr == sv.data()) {
        return std::nullopt;
    }
    return value;
}

[[nodiscard]] std::optional<double> parseDoubleExact(std::string_view sv) {
    if (sv.empty()) {
        return std::nullopt;
    }
    double value = 0.0;
    const auto [ptr, ec] = std::from_chars(sv.data(), sv.data() + sv.size(), value);
    if (ec != std::errc{} || ptr != sv.data() + sv.size() || !std::isfinite(value)) {
        return std::nullopt;
    }
    return value;
}

[[nodiscard]] std::vector<std::string_view> splitWhitespace(std::string_view sv) {
    std::vector<std::string_view> parts;
    std::size_t i = 0;
    while (i < sv.size()) {
        while (i < sv.size() && std::isspace(static_cast<unsigned char>(sv[i]))) {
            ++i;
        }
        const std::size_t start = i;
        while (i < sv.size() && !std::isspace(static_cast<unsigned char>(sv[i]))) {
            ++i;
        }
        if (i > start) {
            parts.push_back(sv.substr(start, i - start));
        }
    }
    return parts;
}

[[nodiscard]] std::optional<double> sizeUnitScale(std::string_view unit) {
    if (unit.empty() || equalsLowerAscii(unit, "b")) {
        return 1.0;
    }
    if (equalsLowerAscii(unit, "kib") || equalsLowerAscii(unit, "kb")) {
        return k_kib;
    }
    if (equalsLowerAscii(unit, "mib") || equalsLowerAscii(unit, "mb")) {
        return k_mib;
    }
    if (equalsLowerAscii(unit, "gib") || equalsLowerAscii(unit, "gb")) {
        return k_gib;
    }
    if (equalsLowerAscii(unit, "tib") || equalsLowerAscii(unit, "tb")) {
        return k_tib;
    }
    return std::nullopt;
}

[[nodiscard]] std::optional<double> timeUnitScaleNs(std::string_view unit) {
    if (unit.empty() || equalsLowerAscii(unit, "ns")) {
        return 1.0;
    }
    if (equalsLowerAscii(unit, "us")) {
        return 1'000.0;
    }
    if (equalsLowerAscii(unit, "ms")) {
        return 1'000'000.0;
    }
    if (equalsLowerAscii(unit, "s")) {
        return 1'000'000'000.0;
    }
    return std::nullopt;
}

[[nodiscard]] std::optional<std::uint64_t> parseScaledUint64(
    std::string_view raw, std::optional<double> (*unitLookup)(std::string_view)) {
    const auto parts = splitWhitespace(raw);
    if (parts.empty()) {
        return std::nullopt;
    }
    const auto val = parseDoubleExact(parts[0]);
    if (!val.has_value() || *val < 0.0) {
        return std::nullopt;
    }
    const auto scale = unitLookup(parts.size() > 1 ? parts[1] : std::string_view{});
    if (!scale.has_value()) {
        return std::nullopt;
    }
    const double scaled = *val * *scale;
    if (scaled >= static_cast<double>(std::numeric_limits<std::uint64_t>::max())) {
        return std::numeric_limits<std::uint64_t>::max();
    }
    return static_cast<std::uint64_t>(scaled);
}

[[nodiscard]] std::string runSubprocess(const QString& program, const QStringList& args) {
    if (program.isEmpty()) {
        return {};
    }
    QProcess proc;
    proc.setProcessChannelMode(QProcess::SeparateChannels);
    proc.setStandardErrorFile(QProcess::nullDevice());
    proc.start(program, args);
    if (!proc.waitForStarted(k_subprocessTimeoutMs)) {
        return {};
    }
    if (!proc.waitForFinished(k_subprocessTimeoutMs)) {
        proc.kill();
        proc.waitForFinished(200);
        return {};
    }
    if (proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0) {
        return {};
    }
    const QByteArray out = proc.readAllStandardOutput();
    return { out.constData(), static_cast<std::size_t>(out.size()) };
}

[[nodiscard]] bool allNvidiaGpusSuspended() {
    DIR* const pciDir = ::opendir("/sys/bus/pci/devices");
    if (!pciDir) {
        return false;
    }
    bool foundNvidiaGpu = false;
    bool allSuspended = true;
    while (const dirent* const entry = ::readdir(pciDir)) {
        if (entry->d_name[0] == '.') {
            continue;
        }
        const std::string base = std::string("/sys/bus/pci/devices/") + entry->d_name;
        const auto vendor = readFileBytes((base + "/vendor").c_str());
        if (!vendor.has_value() || !equalsLowerAscii(trimView(*vendor), "0x10de")) {
            continue;
        }
        const auto pciClass = readFileBytes((base + "/class").c_str());
        if (!pciClass.has_value()) {
            continue;
        }
        const std::string_view cls = trimView(*pciClass);
        // PCI class 0x03xxxx = display controller
        if (cls.size() < 4 || !equalsLowerAscii(cls.substr(0, 4), "0x03")) {
            continue;
        }
        foundNvidiaGpu = true;
        const auto status = readFileBytes((base + "/power/runtime_status").c_str());
        if (!status.has_value() || trimView(*status) != "suspended") {
            allSuspended = false;
            break;
        }
    }
    ::closedir(pciDir);
    return foundNvidiaGpu && allSuspended;
}

[[nodiscard]] std::uint64_t readCpuTotal() {
    const auto data = readFileBytes("/proc/stat");
    if (!data.has_value()) {
        return 0;
    }
    const std::string_view view(*data);
    const std::size_t nl = view.find('\n');
    const auto parts = splitWhitespace(nl == std::string_view::npos ? view : view.substr(0, nl));
    std::uint64_t total = 0;
    for (std::size_t i = 1; i < parts.size(); ++i) {
        if (const auto v = parseUint64Exact(parts[i])) {
            total += *v;
        }
    }
    return total;
}

[[nodiscard]] std::uint64_t readMemoryTotal() {
    const auto data = readFileBytes("/proc/meminfo");
    if (!data.has_value()) {
        return 1;
    }
    std::string_view rest(*data);
    while (!rest.empty()) {
        const std::size_t nl = rest.find('\n');
        const std::string_view line = nl == std::string_view::npos ? rest : rest.substr(0, nl);
        rest = nl == std::string_view::npos ? std::string_view{} : rest.substr(nl + 1);
        if (line.starts_with("MemTotal:")) {
            const auto parts = splitWhitespace(line.substr(9));
            if (!parts.empty()) {
                if (const auto kib = parseUint64Exact(parts[0])) {
                    return *kib > 0 ? *kib * 1024ULL : 1ULL;
                }
            }
            break;
        }
    }
    return 1;
}

[[nodiscard]] bool isWordChar(char c) {
    return std::isalnum(static_cast<unsigned char>(c)) || c == '_';
}

[[nodiscard]] std::unordered_map<int, std::uint64_t> readNetworkUsage(const QString& ssExecutable) {
    std::unordered_map<int, std::uint64_t> usage;
    const std::string output = runSubprocess(ssExecutable, { u"-tinpH"_s });
    if (output.empty()) {
        return usage;
    }

    int currentPid = -1;
    std::string_view rest(output);
    while (!rest.empty()) {
        const std::size_t nl = rest.find('\n');
        const std::string_view line = nl == std::string_view::npos ? rest : rest.substr(0, nl);
        rest = nl == std::string_view::npos ? std::string_view{} : rest.substr(nl + 1);

        if (!line.empty() && !std::isspace(static_cast<unsigned char>(line.front()))) {
            currentPid = -1;
            const std::size_t pos = line.find("pid=");
            if (pos != std::string_view::npos) {
                if (const auto pid = parseIntPrefix(line.substr(pos + 4))) {
                    currentPid = *pid;
                }
            }
        }
        if (currentPid <= 0) {
            continue;
        }

        for (const std::string_view key : { std::string_view("bytes_sent:"), std::string_view("bytes_received:") }) {
            std::size_t pos = 0;
            while ((pos = line.find(key, pos)) != std::string_view::npos) {
                if (pos == 0 || !isWordChar(line[pos - 1])) {
                    if (const auto bytes = parseUint64Prefix(line.substr(pos + key.size()))) {
                        usage[currentPid] += *bytes;
                    }
                }
                pos += key.size();
            }
        }
    }
    return usage;
}

[[nodiscard]] std::string extractElectronApp(std::string_view fullCommand) {
    // 1. --app-path=<...>/lib/<app>(/...)
    if (const std::size_t flagPos = fullCommand.find("--app-path="); flagPos != std::string_view::npos) {
        std::string_view token = fullCommand.substr(flagPos + 11);
        std::size_t end = 0;
        while (end < token.size() && !std::isspace(static_cast<unsigned char>(token[end]))) {
            ++end;
        }
        token = token.substr(0, end);
        if (const std::size_t libPos = token.rfind("/lib/"); libPos != std::string_view::npos) {
            std::string_view after = token.substr(libPos + 5);
            const std::size_t slash = after.find('/');
            if (slash != std::string_view::npos) {
                after = after.substr(0, slash);
            }
            if (!after.empty()) {
                return std::string(after);
            }
        }
    }

    // 2. /lib/<app>/app.asar
    std::size_t searchPos = 0;
    std::size_t asarPos = 0;
    while ((asarPos = fullCommand.find("/app.asar", searchPos)) != std::string_view::npos) {
        const std::string_view before = fullCommand.substr(0, asarPos);
        const std::size_t libPos = before.rfind("/lib/");
        if (libPos != std::string_view::npos) {
            const std::string_view app = before.substr(libPos + 5);
            const bool valid = !app.empty() && app.find('/') == std::string_view::npos &&
                               std::none_of(app.begin(), app.end(), [](char c) {
                                   return std::isspace(static_cast<unsigned char>(c));
                               });
            if (valid) {
                return std::string(app);
            }
        }
        searchPos = asarPos + 9;
    }

    return {};
}

struct RawProcess {
    int pid = 0;
    int ppid = 0;
    std::string name;
    QString command;
    bool kernel = false;
    std::string app;
    bool mine = false;
    std::uint64_t cpuTicks = 0;
    std::uint64_t startTime = 0;
    std::uint64_t ioBytes = 0;
    std::uint64_t rssBytes = 0;
    double cpu = 0.0;
    std::uint64_t diskDelta = 0;
    double memory = 0.0;
    double diskRate = 0.0;
    double network = 0.0;
};

[[nodiscard]] std::optional<RawProcess> readProcess(int pid) {
    const std::string procDir = "/proc/" + std::to_string(pid);
    const auto statData = readFileBytes((procDir + "/stat").c_str());
    if (!statData.has_value()) {
        return std::nullopt;
    }

    const std::string_view statView(*statData);
    const std::size_t openParen = statView.find('(');
    const std::size_t closeParen = statView.rfind(')');
    if (openParen == std::string_view::npos || closeParen == std::string_view::npos || closeParen <= openParen ||
        closeParen + 2 >= statView.size()) {
        return std::nullopt;
    }

    std::string name(statView.substr(openParen + 1, closeParen - openParen - 1));
    const auto fields = splitWhitespace(statView.substr(closeParen + 2));
    if (fields.size() <= 19) {
        return std::nullopt;
    }

    const auto ppid = parseIntPrefix(fields[1]);
    const auto utime = parseUint64Exact(fields[11]);
    const auto stime = parseUint64Exact(fields[12]);
    const auto startTime = parseUint64Exact(fields[19]);
    if (!ppid.has_value() || !utime.has_value() || !stime.has_value() || !startTime.has_value()) {
        return std::nullopt;
    }

    // /proc/<pid>/io is only readable for own processes
    std::uint64_t ioBytes = 0;
    if (const auto ioData = readFileBytes((procDir + "/io").c_str())) {
        std::string_view rest(*ioData);
        while (!rest.empty()) {
            const std::size_t nl = rest.find('\n');
            const std::string_view line = nl == std::string_view::npos ? rest : rest.substr(0, nl);
            rest = nl == std::string_view::npos ? std::string_view{} : rest.substr(nl + 1);
            if (line.starts_with("read_bytes:")) {
                if (const auto v = parseUint64Exact(trimView(line.substr(11)))) {
                    ioBytes += *v;
                }
            } else if (line.starts_with("write_bytes:")) {
                if (const auto v = parseUint64Exact(trimView(line.substr(12)))) {
                    ioBytes += *v;
                }
            }
        }
    }

    const auto cmdData = readFileBytes((procDir + "/cmdline").c_str());
    const auto statmData = readFileBytes((procDir + "/statm").c_str());
    if (!cmdData.has_value() || !statmData.has_value()) {
        return std::nullopt;
    }

    const auto statmFields = splitWhitespace(*statmData);
    if (statmFields.size() < 2) {
        return std::nullopt;
    }
    const auto rssPages = parseUint64Exact(statmFields[1]);
    if (!rssPages.has_value()) {
        return std::nullopt;
    }

    std::vector<std::string_view> args;
    {
        std::string_view rest(*cmdData);
        while (!rest.empty()) {
            const std::size_t nul = rest.find('\0');
            const std::string_view part = nul == std::string_view::npos ? rest : rest.substr(0, nul);
            if (!part.empty()) {
                args.push_back(part);
            }
            if (nul == std::string_view::npos) {
                break;
            }
            rest = rest.substr(nul + 1);
        }
    }

    std::string fullCommand;
    if (!args.empty()) {
        for (std::size_t i = 0; i < args.size(); ++i) {
            if (i > 0) {
                fullCommand.push_back(' ');
            }
            fullCommand.append(args[i]);
        }
    } else {
        fullCommand = name;
    }

    std::string app;
    if (containsLowerAscii(name, "electron")) {
        app = extractElectronApp(fullCommand);
    }

    // Replace kernel-truncated 15-character names with the matching executable basename
    if (name.size() >= 15 && !args.empty()) {
        std::string_view first = args[0];
        const std::size_t space = first.find(' ');
        if (space != std::string_view::npos) {
            first = first.substr(0, space);
        }
        const std::size_t slash = first.rfind('/');
        const std::string_view exe = slash == std::string_view::npos ? first : first.substr(slash + 1);
        if (exe.starts_with(name)) {
            name = std::string(exe);
        }
    }

    bool mine = false;
    struct stat st{};
    if (::stat(procDir.c_str(), &st) == 0) {
        mine = st.st_uid == ownUid();
    }

    RawProcess proc;
    proc.pid = pid;
    proc.ppid = *ppid;
    proc.name = std::move(name);
    proc.command =
        QString::fromUtf8(fullCommand.data(), static_cast<qsizetype>(fullCommand.size())).left(k_maxCommandLength);
    proc.kernel = args.empty();
    proc.app = std::move(app);
    proc.mine = mine;
    proc.cpuTicks = *utime + *stime;
    proc.startTime = *startTime;
    proc.ioBytes = ioBytes;
    proc.rssBytes = *rssPages * pageSizeBytes();
    return proc;
}

struct ParsedFdinfo {
    std::string device;
    std::string clientId;
    std::unordered_map<std::string, std::uint64_t> engines;
    std::unordered_map<std::string, std::uint64_t> capacities;
    std::unordered_map<std::string, std::uint64_t> cycles;
    std::unordered_map<std::string, std::uint64_t> totalCycles;
    std::optional<std::uint64_t> vram;
};

[[nodiscard]] std::optional<ParsedFdinfo> parseDrmFdinfo(std::string_view text, std::string_view fdName) {
    std::string driver;
    std::string pdev;
    std::string clientId;
    ParsedFdinfo out;

    std::optional<std::uint64_t> residentVram;
    std::optional<std::uint64_t> memoryVram;
    std::optional<std::uint64_t> totalVram;

    std::string_view rest = text;
    while (!rest.empty()) {
        const std::size_t nl = rest.find('\n');
        const std::string_view line = nl == std::string_view::npos ? rest : rest.substr(0, nl);
        rest = nl == std::string_view::npos ? std::string_view{} : rest.substr(nl + 1);

        const std::size_t colon = line.find(':');
        if (colon == std::string_view::npos) {
            continue;
        }
        const std::string_view key = trimView(line.substr(0, colon));
        const std::string_view value = trimView(line.substr(colon + 1));

        if (key == "drm-driver") {
            driver = std::string(value);
        } else if (key == "drm-pdev") {
            pdev = toLowerAscii(value);
        } else if (key == "drm-client-id") {
            clientId = std::string(value);
        } else if (key.starts_with("drm-engine-capacity-")) {
            if (const auto cap = parseUint64Exact(value)) {
                out.capacities[std::string(key.substr(20))] = std::max<std::uint64_t>(1, *cap);
            }
        } else if (key.starts_with("drm-engine-")) {
            if (const auto ns = parseScaledUint64(value, &timeUnitScaleNs)) {
                out.engines[std::string(key.substr(11))] = *ns;
            }
        } else if (key.starts_with("drm-cycles-")) {
            if (const auto cyc = parseUint64Exact(value)) {
                out.cycles[std::string(key.substr(11))] = *cyc;
            }
        } else if (key.starts_with("drm-total-cycles-")) {
            if (const auto tot = parseUint64Exact(value)) {
                out.totalCycles[std::string(key.substr(17))] = *tot;
            }
        } else if (key.starts_with("drm-resident-")) {
            const std::string_view region = key.substr(13);
            if (region.starts_with("vram") || region.starts_with("local")) {
                if (const auto bytes = parseScaledUint64(value, &sizeUnitScale)) {
                    residentVram = residentVram.value_or(0) + *bytes;
                }
            }
        } else if (key.starts_with("drm-memory-")) {
            const std::string_view region = key.substr(11);
            if (region.starts_with("vram") || region.starts_with("local")) {
                if (const auto bytes = parseScaledUint64(value, &sizeUnitScale)) {
                    memoryVram = memoryVram.value_or(0) + *bytes;
                }
            }
        } else if (key.starts_with("drm-total-")) {
            const std::string_view region = key.substr(10);
            if (region.starts_with("vram") || region.starts_with("local")) {
                if (const auto bytes = parseScaledUint64(value, &sizeUnitScale)) {
                    totalVram = totalVram.value_or(0) + *bytes;
                }
            }
        }
    }

    if (driver.empty()) {
        return std::nullopt;
    }

    out.device = !pdev.empty() ? std::move(pdev) : std::move(driver);
    out.clientId = !clientId.empty() ? std::move(clientId) : std::string(fdName);
    out.vram = residentVram.has_value() ? residentVram : (memoryVram.has_value() ? memoryVram : totalVram);
    return out;
}

struct DevEngineKey {
    std::string device;
    std::string engine;

    bool operator==(const DevEngineKey& other) const = default;
};

struct DevEngineKeyHash {
    std::size_t operator()(const DevEngineKey& k) const noexcept {
        const std::size_t h1 = std::hash<std::string>{}(k.device);
        const std::size_t h2 = std::hash<std::string>{}(k.engine);
        return h1 ^ (h2 + 0x9e3779b9U + (h1 << 6U) + (h1 >> 2U));
    }
};

struct ClientPairKey {
    std::string device;
    std::string clientId;

    bool operator==(const ClientPairKey& other) const = default;
};

struct ClientPairKeyHash {
    std::size_t operator()(const ClientPairKey& k) const noexcept {
        const std::size_t h1 = std::hash<std::string>{}(k.device);
        const std::size_t h2 = std::hash<std::string>{}(k.clientId);
        return h1 ^ (h2 + 0x9e3779b9U + (h1 << 6U) + (h1 >> 2U));
    }
};

struct GpuSnapshot {
    std::unordered_map<int, double> raw;
    std::unordered_map<int, double> effective;
    std::unordered_map<int, std::uint64_t> vram;
};

[[nodiscard]] double drmPowerScaleFor(const std::string& pdev, const QList<gpuutil::DrmCard>& drmPowerCards,
    std::unordered_map<std::string, double>& cache) {
    if (const auto it = cache.find(pdev); it != cache.end()) {
        return it->second;
    }
    double scale = 1.0;
    for (const gpuutil::DrmCard& card : std::as_const(drmPowerCards)) {
        if (card.pdev.toStdString() == pdev) {
            const gpuutil::CardPower power = gpuutil::readCardPower(card);
            scale = gpuutil::effectiveLoadFactor(power.watts, power.capWatts);
            break;
        }
    }
    cache[pdev] = scale;
    return scale;
}

[[nodiscard]] std::unordered_map<std::string, double> readNvidiaPowerScales(const QString& nvidiaSmiExecutable) {
    std::unordered_map<std::string, double> scales;
    const std::string output = runSubprocess(
        nvidiaSmiExecutable, { u"--query-gpu=index,power.draw,power.limit"_s, u"--format=csv,noheader,nounits"_s });
    if (output.empty()) {
        return scales;
    }

    std::string_view rest(output);
    while (!rest.empty()) {
        const std::size_t nl = rest.find('\n');
        const std::string_view line = nl == std::string_view::npos ? rest : rest.substr(0, nl);
        rest = nl == std::string_view::npos ? std::string_view{} : rest.substr(nl + 1);

        const std::size_t c1 = line.find(',');
        if (c1 == std::string_view::npos) {
            continue;
        }
        const std::size_t c2 = line.find(',', c1 + 1);
        if (c2 == std::string_view::npos) {
            continue;
        }

        const std::string_view idx = trimView(line.substr(0, c1));
        const auto power = parseDoubleExact(trimView(line.substr(c1 + 1, c2 - c1 - 1)));
        const auto limit = parseDoubleExact(trimView(line.substr(c2 + 1)));
        if (!idx.empty() && power.has_value() && limit.has_value()) {
            scales[std::string(idx)] = gpuutil::effectiveLoadFactor(power, limit);
        }
    }
    return scales;
}

void mergeNvidiaGpuUsage(const QString& nvidiaSmiExecutable, GpuSnapshot& out) {
    if (nvidiaSmiExecutable.isEmpty() || allNvidiaGpusSuspended()) {
        return;
    }
    const std::string output = runSubprocess(nvidiaSmiExecutable, { u"pmon"_s, u"-c"_s, u"1"_s, u"-s"_s, u"um"_s });
    if (output.empty()) {
        return;
    }

    std::optional<std::size_t> gpuCol = 0;
    std::optional<std::size_t> pidCol = 1;
    std::optional<std::size_t> smCol = 3;
    std::optional<std::size_t> fbCol;
    double fbScale = k_mib;
    bool sawHeader = false;

    struct SmSample {
        int pid = 0;
        std::string gpuIdx;
        double sm = 0.0;
    };

    std::vector<SmSample> smSamples;

    std::string_view rest(output);
    while (!rest.empty()) {
        const std::size_t nl = rest.find('\n');
        const std::string_view line = nl == std::string_view::npos ? rest : rest.substr(0, nl);
        rest = nl == std::string_view::npos ? std::string_view{} : rest.substr(nl + 1);

        std::string_view trimmed = trimView(line);
        if (trimmed.empty()) {
            continue;
        }

        if (trimmed.front() == '#') {
            while (!trimmed.empty() && trimmed.front() == '#') {
                trimmed.remove_prefix(1);
            }
            const auto cols = splitWhitespace(trimmed);
            if (!sawHeader) {
                std::optional<std::size_t> foundPid;
                for (std::size_t i = 0; i < cols.size(); ++i) {
                    if (equalsLowerAscii(cols[i], "pid")) {
                        foundPid = i;
                        break;
                    }
                }
                if (foundPid.has_value()) {
                    pidCol = foundPid;
                    gpuCol = std::nullopt;
                    smCol = std::nullopt;
                    fbCol = std::nullopt;
                    for (std::size_t i = 0; i < cols.size(); ++i) {
                        if (equalsLowerAscii(cols[i], "gpu")) {
                            gpuCol = i;
                        } else if (equalsLowerAscii(cols[i], "sm")) {
                            smCol = i;
                        } else if (equalsLowerAscii(cols[i], "fb")) {
                            fbCol = i;
                        }
                    }
                    sawHeader = true;
                }
            } else if (fbCol.has_value() && *fbCol < cols.size()) {
                if (const auto s = sizeUnitScale(cols[*fbCol])) {
                    fbScale = *s;
                }
            }
            continue;
        }

        const auto fields = splitWhitespace(trimmed);
        if (!pidCol.has_value() || *pidCol >= fields.size()) {
            continue;
        }
        const auto pid = parseUint64Exact(fields[*pidCol]);
        if (!pid.has_value() || *pid > static_cast<std::uint64_t>(std::numeric_limits<int>::max())) {
            continue;
        }
        const int pidInt = static_cast<int>(*pid);
        const std::string gpuIdx = (gpuCol.has_value() && *gpuCol < fields.size()) ? std::string(fields[*gpuCol]) : "0";

        if (smCol.has_value() && *smCol < fields.size() && fields[*smCol] != "-") {
            if (const auto sm = parseDoubleExact(fields[*smCol]); sm.has_value() && *sm >= 0.0) {
                smSamples.push_back({ .pid = pidInt, .gpuIdx = gpuIdx, .sm = *sm });
            }
        }

        if (fbCol.has_value() && *fbCol < fields.size() && fields[*fbCol] != "-") {
            if (const auto fb = parseDoubleExact(fields[*fbCol]); fb.has_value() && *fb >= 0.0) {
                out.vram[pidInt] += static_cast<std::uint64_t>(*fb * fbScale);
            }
        }
    }

    if (smSamples.empty()) {
        return;
    }

    const auto nvScales = readNvidiaPowerScales(nvidiaSmiExecutable);
    for (const auto& s : smSamples) {
        const auto scaleIt = nvScales.find(s.gpuIdx);
        const double scale = scaleIt != nvScales.end() ? scaleIt->second : 1.0;

        auto& rawSlot = out.raw[s.pid];
        rawSlot = std::max(rawSlot, s.sm);

        auto& effSlot = out.effective[s.pid];
        effSlot = std::max(effSlot, s.sm * scale);
    }
}

} // namespace

std::size_t Processes::ProcKeyHash::operator()(const ProcKey& k) const noexcept {
    const std::size_t h1 = std::hash<int>{}(k.pid);
    const std::size_t h2 = std::hash<std::uint64_t>{}(k.startTime);
    return h1 ^ (h2 + 0x9e3779b9U + (h1 << 6U) + (h1 >> 2U));
}

std::size_t Processes::DrmClientKeyHash::operator()(const DrmClientKey& k) const noexcept {
    std::size_t h = std::hash<int>{}(k.pid);
    const auto mix = [&h](std::size_t v) {
        h ^= v + 0x9e3779b9U + (h << 6U) + (h >> 2U);
    };
    mix(std::hash<std::uint64_t>{}(k.startTime));
    mix(std::hash<std::string>{}(k.device));
    mix(std::hash<std::string>{}(k.clientId));
    return h;
}

Processes::Processes(QObject* parent)
    : Service(parent)
    , m_ssExecutable(QStandardPaths::findExecutable(u"ss"_s))
    , m_nvidiaSmiExecutable(QStandardPaths::findExecutable(u"nvidia-smi"_s))
    , m_timer(new QTimer(this))
    , m_futureWatcher(new QFutureWatcher<SnapshotResult>(this)) {
    const auto allCards = gpuutil::discoverDrmCards();
    for (const auto& card : allCards) {
        if (!card.powerFiles.isEmpty() && !card.powerCapFiles.isEmpty() && !card.pdev.isEmpty()) {
            m_drmPowerCards << card;
        }
    }

    m_timer->setSingleShot(true);
    QObject::connect(m_timer, &QTimer::timeout, this, [this] {
        if (m_running) {
            scheduleScan(true);
        }
    });
    QObject::connect(m_futureWatcher, &QFutureWatcher<SnapshotResult>::finished, this, &Processes::onScanFinished);
}

Processes::~Processes() {
    m_running = false;
    ++m_generation;
    m_timer->stop();
    if (m_futureWatcher->isRunning()) {
        m_futureWatcher->waitForFinished();
    }
}

QVariantList Processes::processes() const {
    return m_processes;
}

bool Processes::hasGpu() const {
    return m_hasGpu;
}

bool Processes::hasVram() const {
    return m_hasVram;
}

void Processes::refresh() {
    if (!m_running || !m_warmedUp || m_futureWatcher->isRunning()) {
        return;
    }
    m_timer->stop();
    scheduleScan(true);
}

namespace {

[[nodiscard]] int readParentPid(int pid) {
    if (pid <= 1) {
        return 0;
    }
    const std::string statPath = "/proc/" + std::to_string(pid) + "/stat";
    const auto statData = readFileBytes(statPath.c_str());
    if (!statData.has_value()) {
        return 0;
    }
    const std::string_view statView(*statData);
    const std::size_t closeParen = statView.rfind(')');
    if (closeParen == std::string_view::npos || closeParen + 2 >= statView.size()) {
        return 0;
    }
    const auto fields = splitWhitespace(statView.substr(closeParen + 2));
    if (fields.size() < 2) {
        return 0;
    }
    return parseIntPrefix(fields[1]).value_or(0);
}

[[nodiscard]] bool isAncestor(int childPid, int ancestorPid) {
    int cur = childPid;
    for (int depth = 0; depth < 6 && cur > 1; ++depth) {
        cur = readParentPid(cur);
        if (cur == ancestorPid) {
            return true;
        }
    }
    return false;
}

} // namespace

int Processes::dbusServicePid(const QString& service) const {
    if (service.isEmpty()) {
        return 0;
    }
    auto* const iface = QDBusConnection::sessionBus().interface();
    if (!iface) {
        return 0;
    }
    const QDBusReply<uint> reply = iface->servicePid(service);
    return reply.isValid() ? static_cast<int>(reply.value()) : 0;
}

bool Processes::sameProcessTree(int pidA, int pidB) const {
    if (pidA <= 0 || pidB <= 0) {
        return false;
    }
    if (pidA == pidB) {
        return true;
    }
    return isAncestor(pidA, pidB) || isAncestor(pidB, pidA);
}

QVariantMap Processes::details(int pid) const {
    if (pid <= 0) {
        return {};
    }
    const std::string procDir = "/proc/" + std::to_string(pid);
    const auto statData = readFileBytes((procDir + "/stat").c_str());
    if (!statData.has_value()) {
        return {};
    }

    const std::string_view statView(*statData);
    const std::size_t openParen = statView.find('(');
    const std::size_t closeParen = statView.rfind(')');
    if (openParen == std::string_view::npos || closeParen == std::string_view::npos || closeParen <= openParen ||
        closeParen + 2 >= statView.size()) {
        return {};
    }

    std::string name(statView.substr(openParen + 1, closeParen - openParen - 1));
    const auto fields = splitWhitespace(statView.substr(closeParen + 2));
    if (fields.size() <= 19) {
        return {};
    }

    const std::string_view stateChar = fields[0];
    const auto ppid = parseIntPrefix(fields[1]);
    const auto niceVal = parseIntPrefix(fields[16]);
    const auto threads = parseIntPrefix(fields[17]);
    const auto startTime = parseUint64Exact(fields[19]);

    std::vector<std::string_view> args;
    std::string fullCommand;
    if (const auto cmdData = readFileBytes((procDir + "/cmdline").c_str())) {
        std::string_view rest(*cmdData);
        while (!rest.empty()) {
            const std::size_t nul = rest.find('\0');
            const std::string_view part = nul == std::string_view::npos ? rest : rest.substr(0, nul);
            if (!part.empty()) {
                args.push_back(part);
            }
            if (nul == std::string_view::npos) {
                break;
            }
            rest = rest.substr(nul + 1);
        }
        for (std::size_t i = 0; i < args.size(); ++i) {
            if (i > 0) {
                fullCommand.push_back(' ');
            }
            fullCommand.append(args[i]);
        }
    }
    if (fullCommand.empty()) {
        fullCommand = name;
    }

    if (name.size() >= 15 && !args.empty()) {
        std::string_view first = args[0];
        const std::size_t space = first.find(' ');
        if (space != std::string_view::npos) {
            first = first.substr(0, space);
        }
        const std::size_t slash = first.rfind('/');
        const std::string_view exeName = slash == std::string_view::npos ? first : first.substr(slash + 1);
        if (exeName.starts_with(name)) {
            name = std::string(exeName);
        }
    }

    QVariantMap out;
    out.insert(u"pid"_s, pid);
    out.insert(u"name"_s, QString::fromUtf8(name.data(), static_cast<qsizetype>(name.size())));
    out.insert(u"command"_s, QString::fromUtf8(fullCommand.data(), static_cast<qsizetype>(fullCommand.size())));
    out.insert(u"state"_s, QString::fromLatin1(stateChar.data(), static_cast<qsizetype>(stateChar.size())));
    if (ppid.has_value()) {
        out.insert(u"ppid"_s, *ppid);
    }
    if (niceVal.has_value()) {
        out.insert(u"nice"_s, *niceVal);
    }
    if (threads.has_value()) {
        out.insert(u"threads"_s, *threads);
    }

    if (const std::string exe = readSymlinkTarget((procDir + "/exe").c_str()); !exe.empty()) {
        out.insert(u"exe"_s, QString::fromUtf8(exe.data(), static_cast<qsizetype>(exe.size())));
    }
    if (const std::string cwd = readSymlinkTarget((procDir + "/cwd").c_str()); !cwd.empty()) {
        out.insert(u"cwd"_s, QString::fromUtf8(cwd.data(), static_cast<qsizetype>(cwd.size())));
    }

    struct stat st{};
    if (::stat(procDir.c_str(), &st) == 0) {
        out.insert(u"user"_s, userNameForUid(st.st_uid));
    }

    if (startTime.has_value()) {
        if (const auto uptimeData = readFileBytes("/proc/uptime")) {
            const auto parts = splitWhitespace(*uptimeData);
            if (!parts.empty()) {
                if (const auto sysUptime = parseDoubleExact(parts[0])) {
                    const double startedSec = static_cast<double>(*startTime) / clockTicksPerSecond();
                    out.insert(u"uptimeSeconds"_s, std::max(0.0, *sysUptime - startedSec));
                }
            }
        }
    }

    const int fds = countOpenFds(pid);
    if (fds >= 0) {
        out.insert(u"fdCount"_s, fds);
    }

    return out;
}

void Processes::start() {
    m_running = true;
    m_warmedUp = false;
    ++m_generation;
    m_timer->stop();
    m_state = {};
    scheduleScan(false);
}

void Processes::stop() {
    m_running = false;
    m_warmedUp = false;
    ++m_generation;
    m_timer->stop();
    m_state = {};
    if (!m_processes.isEmpty() || m_hasGpu || m_hasVram) {
        m_processes.clear();
        m_hasGpu = false;
        m_hasVram = false;
        emit processesChanged();
    }
}

void Processes::scheduleScan(bool publish) {
    if (m_futureWatcher->isRunning()) {
        return;
    }

    const int generation = m_generation;
    const auto cards = m_drmPowerCards;
    const QString ssExec = m_ssExecutable;
    const QString nvExec = m_nvidiaSmiExecutable;
    SnapshotState state = std::move(m_state);
    m_state = {};

    m_futureWatcher->setFuture(
        QtConcurrent::run([state = std::move(state), generation, publish, cards, ssExec, nvExec]() mutable {
            return takeSnapshot(std::move(state), generation, publish, cards, ssExec, nvExec);
        }));
}

void Processes::onScanFinished() {
    SnapshotResult result = m_futureWatcher->result();
    if (!m_running) {
        return;
    }
    if (result.generation != m_generation) {
        // Restart baseline for a newer generation
        scheduleScan(false);
        return;
    }

    m_state = std::move(result.nextState);

    if (result.publish) {
        m_warmedUp = true;
        m_processes = std::move(result.rows);
        m_hasGpu = result.hasGpu;
        m_hasVram = result.hasVram;
        emit processesChanged();
        m_timer->start(k_pollIntervalMs);
    } else {
        m_timer->start(k_warmupMs);
    }
}

Processes::SnapshotResult Processes::takeSnapshot(SnapshotState state, int generation, bool publish,
    const QList<gpuutil::DrmCard>& drmPowerCards, const QString& ssExecutable, const QString& nvidiaSmiExecutable) {
    const std::uint64_t cpuTotal = readCpuTotal();
    const auto now = std::chrono::steady_clock::now();
    const double elapsed =
        state.hasPrevious ? std::max(0.001, std::chrono::duration<double>(now - state.previousTime).count()) : 1.0;
    const std::uint64_t memoryTotal = readMemoryTotal();
    const auto networkUsage = readNetworkUsage(ssExecutable);
    const std::uint64_t deltaTotal =
        state.hasPrevious && cpuTotal > state.previousCpuTotal ? cpuTotal - state.previousCpuTotal : 1ULL;

    std::vector<RawProcess> rows;
    rows.reserve(256);

    SnapshotState nextState;
    nextState.previousCpuTotal = cpuTotal;
    nextState.hasPrevious = true;
    nextState.previousTime = now;

    std::uint64_t totalIo = 0;

    if (DIR* const procDir = ::opendir("/proc")) {
        while (const dirent* const entry = ::readdir(procDir)) {
            const auto pidOpt = parseUint64Exact(entry->d_name);
            if (!pidOpt.has_value() || *pidOpt <= 1 ||
                *pidOpt > static_cast<std::uint64_t>(std::numeric_limits<int>::max())) {
                continue;
            }
            const int pid = static_cast<int>(*pidOpt);

            auto procOpt = readProcess(pid);
            if (!procOpt.has_value()) {
                continue;
            }
            RawProcess& proc = *procOpt;

            const ProcKey key{ .pid = pid, .startTime = proc.startTime };
            const auto oldIt = state.previous.find(key);
            const std::uint64_t netBytes = networkUsage.contains(pid) ? networkUsage.at(pid) : 0ULL;

            std::uint64_t deltaCpu = 0;
            std::uint64_t deltaIo = 0;
            std::uint64_t deltaNet = 0;
            if (oldIt != state.previous.end()) {
                const ProcPrev& old = oldIt->second;
                deltaCpu = proc.cpuTicks > old.cpuTicks ? proc.cpuTicks - old.cpuTicks : 0ULL;
                deltaIo = proc.ioBytes > old.ioBytes ? proc.ioBytes - old.ioBytes : 0ULL;
                deltaNet = netBytes > old.netBytes ? netBytes - old.netBytes : 0ULL;
            }

            nextState.previous[key] = { .cpuTicks = proc.cpuTicks, .ioBytes = proc.ioBytes, .netBytes = netBytes };
            totalIo += deltaIo;

            // Share of the whole processor
            proc.cpu = std::min(100.0, static_cast<double>(deltaCpu) / static_cast<double>(deltaTotal) * 100.0);
            proc.diskDelta = deltaIo;
            proc.memory = static_cast<double>(proc.rssBytes) / static_cast<double>(memoryTotal) * 100.0;
            proc.diskRate = static_cast<double>(deltaIo) / elapsed;
            proc.network = static_cast<double>(deltaNet) / elapsed;
            rows.push_back(std::move(proc));
        }
        ::closedir(procDir);
    }

    // Propagate Electron app name to helper processes (zygote, GPU, utility)
    std::unordered_map<int, std::size_t> byPid;
    byPid.reserve(rows.size());
    for (std::size_t i = 0; i < rows.size(); ++i) {
        byPid[rows[i].pid] = i;
    }
    for (auto& proc : rows) {
        int parentPid = proc.ppid;
        int depth = 0;
        while (proc.app.empty() && depth < k_maxParentDepth) {
            const auto it = byPid.find(parentPid);
            if (it == byPid.end()) {
                break;
            }
            proc.app = rows[it->second].app;
            parentPid = rows[it->second].ppid;
            ++depth;
        }
    }

    // Per-process DRM fdinfo GPU usage and VRAM
    GpuSnapshot gpu;
    const double elapsedNs = std::max(1.0, elapsed * 1'000'000'000.0);
    std::unordered_map<std::string, double> drmScaleCache;

    for (const auto& proc : rows) {
        if (proc.kernel) {
            continue;
        }
        const std::string fdDirPath = "/proc/" + std::to_string(proc.pid) + "/fd";
        DIR* const fdDir = ::opendir(fdDirPath.c_str());
        if (!fdDir) {
            continue;
        }
        const int dirFd = ::dirfd(fdDir);

        std::unordered_set<ClientPairKey, ClientPairKeyHash> seenClients;
        std::unordered_set<std::string> seenEngineGpus;
        std::unordered_map<DevEngineKey, double, DevEngineKeyHash> enginePcts;
        std::optional<std::uint64_t> vramTotal;

        std::array<char, 256> linkBuf{};
        while (const dirent* const entry = ::readdir(fdDir)) {
            if (entry->d_name[0] == '.') {
                continue;
            }
            const ssize_t len = ::readlinkat(dirFd, entry->d_name, linkBuf.data(), linkBuf.size() - 1);
            if (len <= 0) {
                continue;
            }
            const std::string_view target(linkBuf.data(), static_cast<std::size_t>(len));
            if (!target.starts_with("/dev/dri/")) {
                continue;
            }

            const std::string fdinfoPath = "/proc/" + std::to_string(proc.pid) + "/fdinfo/" + entry->d_name;
            const auto fdinfoData = readFileBytes(fdinfoPath.c_str());
            if (!fdinfoData.has_value()) {
                continue;
            }
            const auto parsed = parseDrmFdinfo(*fdinfoData, entry->d_name);
            if (!parsed.has_value()) {
                continue;
            }

            const ClientPairKey pairKey{ .device = parsed->device, .clientId = parsed->clientId };
            if (!seenClients.insert(pairKey).second) {
                continue;
            }

            if (parsed->vram.has_value()) {
                vramTotal = vramTotal.value_or(0) + *parsed->vram;
            }

            const DrmClientKey stateKey{
                .pid = proc.pid,
                .startTime = proc.startTime,
                .device = parsed->device,
                .clientId = parsed->clientId,
            };
            const auto oldIt = state.previousDrm.find(stateKey);
            nextState.previousDrm[stateKey] = {
                .engines = parsed->engines,
                .cycles = parsed->cycles,
                .totalCycles = parsed->totalCycles,
            };

            if (!parsed->engines.empty()) {
                seenEngineGpus.insert(parsed->device);
                if (oldIt != state.previousDrm.end()) {
                    const auto& oldEngines = oldIt->second.engines;
                    for (const auto& [eng, ns] : parsed->engines) {
                        const auto prevEng = oldEngines.find(eng);
                        if (prevEng != oldEngines.end()) {
                            const std::uint64_t deltaNs = ns > prevEng->second ? ns - prevEng->second : 0ULL;
                            const auto capIt = parsed->capacities.find(eng);
                            const std::uint64_t cap = capIt != parsed->capacities.end() ? capIt->second : 1ULL;
                            const double pct =
                                static_cast<double>(deltaNs) / (elapsedNs * static_cast<double>(cap)) * 100.0;
                            enginePcts[{ .device = parsed->device, .engine = eng }] += pct;
                        }
                    }
                }
            }

            if (!parsed->cycles.empty() && !parsed->totalCycles.empty()) {
                seenEngineGpus.insert(parsed->device);
                if (oldIt != state.previousDrm.end()) {
                    const auto& oldCycles = oldIt->second.cycles;
                    const auto& oldTotals = oldIt->second.totalCycles;
                    for (const auto& [eng, cyc] : parsed->cycles) {
                        const auto totIt = parsed->totalCycles.find(eng);
                        const auto prevCycIt = oldCycles.find(eng);
                        const auto prevTotIt = oldTotals.find(eng);
                        if (totIt != parsed->totalCycles.end() && prevCycIt != oldCycles.end() &&
                            prevTotIt != oldTotals.end() && totIt->second > prevTotIt->second) {
                            const std::uint64_t deltaCyc = cyc > prevCycIt->second ? cyc - prevCycIt->second : 0ULL;
                            const std::uint64_t deltaTot = totIt->second - prevTotIt->second;
                            const auto capIt = parsed->capacities.find(eng);
                            const std::uint64_t cap = capIt != parsed->capacities.end() ? capIt->second : 1ULL;
                            const double pct = static_cast<double>(deltaCyc) /
                                               (static_cast<double>(deltaTot) * static_cast<double>(cap)) * 100.0;
                            enginePcts[{ .device = parsed->device, .engine = eng }] += pct;
                        }
                    }
                }
            }
        }
        ::closedir(fdDir);

        if (!seenEngineGpus.empty()) {
            std::unordered_map<std::string, double> perGpu;
            for (const auto& dev : seenEngineGpus) {
                perGpu[dev] = 0.0;
            }
            for (const auto& [devEng, pct] : enginePcts) {
                auto& slot = perGpu[devEng.device];
                slot = std::max(slot, std::min(100.0, pct));
            }

            double maxRaw = 0.0;
            double maxEff = 0.0;
            for (const auto& [dev, pct] : perGpu) {
                maxRaw = std::max(maxRaw, pct);
                const double scale = publish ? drmPowerScaleFor(dev, drmPowerCards, drmScaleCache) : 1.0;
                maxEff = std::max(maxEff, pct * scale);
            }
            gpu.raw[proc.pid] = maxRaw;
            gpu.effective[proc.pid] = maxEff;
        }

        if (vramTotal.has_value()) {
            gpu.vram[proc.pid] = *vramTotal;
        }
    }

    if (publish) {
        mergeNvidiaGpuUsage(nvidiaSmiExecutable, gpu);
    }

    SnapshotResult result;
    result.generation = generation;
    result.publish = publish;
    result.nextState = std::move(nextState);

    if (!publish) {
        return result;
    }

    std::ranges::sort(rows, [](const RawProcess& a, const RawProcess& b) {
        if (a.cpu > b.cpu) {
            return true;
        }
        if (a.cpu < b.cpu) {
            return false;
        }
        return a.network > b.network;
    });

    result.rows.reserve(static_cast<qsizetype>(rows.size()));
    for (const auto& proc : rows) {
        QVariantMap map;
        map.insert(u"pid"_s, proc.pid);
        map.insert(u"ppid"_s, proc.ppid);
        map.insert(u"name"_s, QString::fromUtf8(proc.name.data(), static_cast<qsizetype>(proc.name.size())));
        map.insert(u"command"_s, proc.command);
        map.insert(u"kernel"_s, proc.kernel);
        map.insert(u"app"_s, QString::fromUtf8(proc.app.data(), static_cast<qsizetype>(proc.app.size())));
        map.insert(u"mine"_s, proc.mine);
        map.insert(u"cpu"_s, proc.cpu);
        map.insert(u"memoryBytes"_s, static_cast<qreal>(proc.rssBytes));
        map.insert(u"memory"_s, proc.memory);
        map.insert(u"diskRate"_s, proc.diskRate);
        map.insert(
            u"disk"_s, totalIo > 0 ? static_cast<double>(proc.diskDelta) / static_cast<double>(totalIo) * 100.0 : 0.0);
        map.insert(u"network"_s, proc.network);

        if (const auto it = gpu.raw.find(proc.pid); it != gpu.raw.end()) {
            map.insert(u"gpu"_s, it->second);
            result.hasGpu = true;
        }
        if (const auto it = gpu.effective.find(proc.pid); it != gpu.effective.end()) {
            map.insert(u"gpuEffective"_s, it->second);
        }
        if (const auto it = gpu.vram.find(proc.pid); it != gpu.vram.end()) {
            map.insert(u"vramBytes"_s, static_cast<qreal>(it->second));
            if (it->second > 0) {
                result.hasVram = true;
            }
        }

        result.rows.append(std::move(map));
    }

    return result;
}

} // namespace caelestia::shell::services
