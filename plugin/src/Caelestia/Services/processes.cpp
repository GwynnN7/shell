#include "processes.hpp"

#include <qdbusconnection.h>
#include <qdbusconnectioninterface.h>
#include <qdbusreply.h>
#include <qprocess.h>
#include <qstandardpaths.h>
#include <qtconcurrentrun.h>

#include <dirent.h>
#include <fcntl.h>
#include <linux/inet_diag.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <linux/sock_diag.h>
#include <linux/tcp.h>
#include <netinet/in.h>
#include <pwd.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cctype>
#include <cerrno>
#include <charconv>
#include <cmath>
#include <cstddef>
#include <cstring>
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
constexpr std::size_t k_maxCommandUtf8Bytes = static_cast<std::size_t>(k_maxCommandLength) * 4U;
constexpr int k_maxParentDepth = 4;
constexpr std::uint64_t k_pssMinRssBytes = 4ULL * 1024ULL * 1024ULL;
constexpr std::uint64_t k_pssRssDeltaBytes = 4ULL * 1024ULL * 1024ULL;
constexpr int k_pssRefreshIntervalMs = 30'000;
constexpr int k_fdDiscoveryIntervalMs = 20'000;
constexpr unsigned int k_tcpTimeWait = 6U;
constexpr unsigned int k_tcpClose = 7U;
constexpr unsigned int k_tcpListen = 10U;
constexpr double k_kib = 1024.0;
constexpr double k_mib = 1024.0 * 1024.0;
constexpr double k_gib = 1024.0 * 1024.0 * 1024.0;
constexpr double k_tib = 1024.0 * 1024.0 * 1024.0 * 1024.0;

class UniqueFd {
public:
    explicit UniqueFd(int fd = -1) noexcept
        : m_fd(fd) {}

    ~UniqueFd() {
        if (m_fd >= 0) {
            ::close(m_fd);
        }
    }

    UniqueFd(const UniqueFd&) = delete;
    UniqueFd& operator=(const UniqueFd&) = delete;

    UniqueFd(UniqueFd&& other) noexcept
        : m_fd(std::exchange(other.m_fd, -1)) {}

    UniqueFd& operator=(UniqueFd&& other) noexcept {
        if (this != &other) {
            if (m_fd >= 0) {
                ::close(m_fd);
            }
            m_fd = std::exchange(other.m_fd, -1);
        }
        return *this;
    }

    [[nodiscard]] int get() const noexcept { return m_fd; }

    [[nodiscard]] int release() noexcept { return std::exchange(m_fd, -1); }

    [[nodiscard]] explicit operator bool() const noexcept { return m_fd >= 0; }

private:
    int m_fd = -1;
};

[[nodiscard]] constexpr std::size_t alignUp4(std::size_t n) noexcept {
    return (n + 3U) & ~std::size_t{ 3U };
}

[[nodiscard]] std::chrono::milliseconds staggeredOffset(int pid, int maxMs) noexcept {
    const std::uint64_t h = static_cast<std::uint64_t>(std::max(0, pid)) * std::uint64_t{ 2654435761U };
    return std::chrono::milliseconds(static_cast<std::int64_t>(h % static_cast<std::uint64_t>(maxMs)));
}

[[nodiscard]] bool formatSubpath(char* dst, std::size_t cap, std::string_view a, std::string_view b) noexcept {
    if (a.size() + 1U + b.size() >= cap) {
        return false;
    }
    std::memcpy(dst, a.data(), a.size());
    dst[a.size()] = '/';
    std::memcpy(dst + a.size() + 1U, b.data(), b.size());
    dst[a.size() + 1U + b.size()] = '\0';
    return true;
}

[[nodiscard]] bool formatSubpath2(
    char* dst, std::size_t cap, std::string_view a, std::string_view b, std::string_view c) noexcept {
    if (a.size() + 1U + b.size() + 1U + c.size() >= cap) {
        return false;
    }
    std::size_t off = 0;
    std::memcpy(dst + off, a.data(), a.size());
    off += a.size();
    dst[off++] = '/';
    std::memcpy(dst + off, b.data(), b.size());
    off += b.size();
    dst[off++] = '/';
    std::memcpy(dst + off, c.data(), c.size());
    off += c.size();
    dst[off] = '\0';
    return true;
}

[[nodiscard]] bool isAccessDenied(int err) noexcept {
    return err == EACCES || err == EPERM;
}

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

[[nodiscard]] std::optional<std::size_t> readFdChunk(int fd, char* buf, std::size_t cap) {
    for (;;) {
        const ssize_t n = ::read(fd, buf, cap);
        if (n >= 0) {
            return static_cast<std::size_t>(n);
        }
        if (errno != EINTR) {
            return std::nullopt;
        }
    }
}

[[nodiscard]] bool readFdInto(
    int fd, std::string& out, std::size_t maxBytes = std::numeric_limits<std::size_t>::max()) {
    out.clear();
    char buf[4096];
    while (out.size() < maxBytes) {
        const std::size_t toRead = std::min(sizeof(buf), maxBytes - out.size());
        const ssize_t n = ::read(fd, buf, toRead);
        if (n > 0) {
            out.append(buf, static_cast<std::size_t>(n));
        } else if (n == 0) {
            return true;
        } else if (errno == EINTR) {
            continue;
        } else {
            return false;
        }
    }
    return true;
}

[[nodiscard]] bool readFileAtInto(
    int dirFd, const char* name, std::string& out, std::size_t maxBytes = std::numeric_limits<std::size_t>::max()) {
    const UniqueFd fd(::openat(dirFd, name, O_RDONLY | O_CLOEXEC));
    if (!fd) {
        return false;
    }
    return readFdInto(fd.get(), out, maxBytes);
}

[[nodiscard]] std::optional<std::string> readFileBytes(const char* path) {
    const UniqueFd fd(::open(path, O_RDONLY | O_CLOEXEC));
    if (!fd) {
        return std::nullopt;
    }

    std::string out;
    if (!readFdInto(fd.get(), out)) {
        return std::nullopt;
    }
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

[[nodiscard]] std::string_view nextWhitespaceToken(std::string_view& rest) {
    std::size_t i = 0;
    while (i < rest.size() && std::isspace(static_cast<unsigned char>(rest[i]))) {
        ++i;
    }
    const std::size_t start = i;
    while (i < rest.size() && !std::isspace(static_cast<unsigned char>(rest[i]))) {
        ++i;
    }
    const std::string_view tok = rest.substr(start, i - start);
    rest.remove_prefix(i);
    return tok;
}

[[nodiscard]] std::optional<std::uint64_t> parseScaledUint64(
    std::string_view raw, std::optional<double> (*unitLookup)(std::string_view)) {
    const std::string_view numTok = nextWhitespaceToken(raw);
    if (numTok.empty()) {
        return std::nullopt;
    }
    const auto val = parseDoubleExact(numTok);
    if (!val.has_value() || *val < 0.0) {
        return std::nullopt;
    }
    const std::string_view unitTok = nextWhitespaceToken(raw);
    const auto scale = unitLookup(unitTok);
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

[[nodiscard]] std::vector<std::string> discoverNvidiaRuntimeStatusFiles() {
    std::vector<std::string> files;
    DIR* const pciDir = ::opendir("/sys/bus/pci/devices");
    if (!pciDir) {
        return files;
    }
    const int pciDirFd = ::dirfd(pciDir);
    if (pciDirFd < 0) {
        ::closedir(pciDir);
        return files;
    }
    std::string scratch;
    while (const dirent* const entry = ::readdir(pciDir)) {
        if (entry->d_name[0] == '.') {
            continue;
        }
        const UniqueFd devFd(::openat(pciDirFd, entry->d_name, O_RDONLY | O_DIRECTORY | O_CLOEXEC));
        if (!devFd) {
            continue;
        }
        if (!readFileAtInto(devFd.get(), "vendor", scratch) || !equalsLowerAscii(trimView(scratch), "0x10de")) {
            continue;
        }
        if (!readFileAtInto(devFd.get(), "class", scratch)) {
            continue;
        }
        const std::string_view cls = trimView(scratch);
        // PCI class 0x03xxxx = display controller
        if (cls.size() < 4 || !equalsLowerAscii(cls.substr(0, 4), "0x03")) {
            continue;
        }
        files.push_back(std::string("/sys/bus/pci/devices/") + entry->d_name + "/power/runtime_status");
    }
    ::closedir(pciDir);
    return files;
}

[[nodiscard]] bool allNvidiaGpusSuspended(const std::vector<std::string>& runtimeStatusFiles) {
    if (runtimeStatusFiles.empty()) {
        return false;
    }
    char buf[64];
    for (const std::string& path : runtimeStatusFiles) {
        const UniqueFd fd(::open(path.c_str(), O_RDONLY | O_CLOEXEC));
        if (!fd) {
            return false;
        }
        const auto n = readFdChunk(fd.get(), buf, sizeof(buf));
        if (!n.has_value() || trimView(std::string_view(buf, *n)) != "suspended") {
            return false;
        }
    }
    return true;
}

[[nodiscard]] std::uint64_t readCpuTotal() {
    const UniqueFd fd(::open("/proc/stat", O_RDONLY | O_CLOEXEC));
    if (!fd) {
        return 0;
    }
    char buf[512];
    const auto n = readFdChunk(fd.get(), buf, sizeof(buf));
    if (!n.has_value() || *n == 0) {
        return 0;
    }
    std::string_view line(buf, *n);
    if (const std::size_t nl = line.find('\n'); nl != std::string_view::npos) {
        line = line.substr(0, nl);
    }
    // Skip leading "cpu" label
    (void)nextWhitespaceToken(line);
    std::uint64_t total = 0;
    for (;;) {
        const std::string_view tok = nextWhitespaceToken(line);
        if (tok.empty()) {
            break;
        }
        if (const auto v = parseUint64Exact(tok)) {
            total += *v;
        }
    }
    return total;
}

[[nodiscard]] std::uint64_t readMemoryTotal() {
    const UniqueFd fd(::open("/proc/meminfo", O_RDONLY | O_CLOEXEC));
    if (!fd) {
        return 1;
    }
    const auto parseMemTotal = [](std::string_view data) -> std::optional<std::uint64_t> {
        std::string_view rest = data;
        while (!rest.empty()) {
            const std::size_t nl = rest.find('\n');
            const std::string_view line = nl == std::string_view::npos ? rest : rest.substr(0, nl);
            if (line.starts_with("MemTotal:")) {
                std::string_view valRest = line.substr(9);
                const std::string_view tok = nextWhitespaceToken(valRest);
                if (const auto kib = parseUint64Exact(tok)) {
                    return *kib > 0 ? *kib * 1024ULL : 1ULL;
                }
                return 1ULL;
            }
            if (nl == std::string_view::npos) {
                break;
            }
            rest.remove_prefix(nl + 1);
        }
        return std::nullopt;
    };

    char buf[512];
    const auto n = readFdChunk(fd.get(), buf, sizeof(buf));
    if (!n.has_value() || *n == 0) {
        return 1;
    }
    if (const auto found = parseMemTotal(std::string_view(buf, *n))) {
        return *found;
    }
    // Fallback if MemTotal wasn't in the first chunk
    std::string full(buf, *n);
    char more[4096];
    for (;;) {
        const auto m = readFdChunk(fd.get(), more, sizeof(more));
        if (!m.has_value() || *m == 0) {
            break;
        }
        full.append(more, *m);
    }
    return parseMemTotal(full).value_or(1ULL);
}

[[nodiscard]] int queryTcpSockDiag(int sockFd, std::uint8_t family, std::uint32_t seq, std::vector<char>& buf,
    std::unordered_map<std::uint64_t, std::uint64_t>& out) {
    struct DiagRequest {
        nlmsghdr nlh;
        inet_diag_req_v2 req;
    };

    DiagRequest msg{};
    msg.nlh.nlmsg_len = sizeof(msg);
    msg.nlh.nlmsg_type = SOCK_DIAG_BY_FAMILY;
    msg.nlh.nlmsg_flags = NLM_F_REQUEST | NLM_F_DUMP;
    msg.nlh.nlmsg_seq = seq;
    msg.req.sdiag_family = family;
    msg.req.sdiag_protocol = IPPROTO_TCP;
    msg.req.idiag_ext = 1U << (INET_DIAG_INFO - 1U);
    msg.req.idiag_states = ~((1U << k_tcpTimeWait) | (1U << k_tcpClose) | (1U << k_tcpListen));

    sockaddr_nl dst{};
    dst.nl_family = AF_NETLINK;
    for (;;) {
        const ssize_t sent =
            ::sendto(sockFd, &msg, sizeof(msg), 0, reinterpret_cast<const sockaddr*>(&dst), sizeof(dst));
        if (sent >= 0) {
            break;
        }
        if (errno != EINTR) {
            return -errno;
        }
    }

    constexpr std::size_t k_nlHdrLen = alignUp4(sizeof(nlmsghdr));
    constexpr std::size_t k_diagHdrLen = alignUp4(sizeof(inet_diag_msg));
    constexpr std::size_t k_rtaHdrLen = alignUp4(sizeof(rtattr));
    constexpr std::size_t k_recvEnd = offsetof(tcp_info, tcpi_bytes_received) + sizeof(tcp_info::tcpi_bytes_received);
    constexpr std::size_t k_sentEnd = offsetof(tcp_info, tcpi_bytes_sent) + sizeof(tcp_info::tcpi_bytes_sent);

    for (;;) {
        const ssize_t received = ::recv(sockFd, buf.data(), buf.size(), 0);
        if (received < 0) {
            if (errno == EINTR) {
                continue;
            }
            return -errno;
        }
        if (received == 0) {
            return 0;
        }

        const auto totalBytes = static_cast<std::size_t>(received);
        std::size_t offset = 0;
        while (offset + sizeof(nlmsghdr) <= totalBytes) {
            nlmsghdr hdr{};
            std::memcpy(&hdr, buf.data() + offset, sizeof(hdr));
            if (hdr.nlmsg_len < k_nlHdrLen || hdr.nlmsg_len > totalBytes - offset) {
                break;
            }

            if (hdr.nlmsg_type == NLMSG_DONE) {
                return 0;
            }

            const std::size_t payloadOff = offset + k_nlHdrLen;
            const std::size_t payloadLen = hdr.nlmsg_len - k_nlHdrLen;

            if (hdr.nlmsg_type == NLMSG_ERROR) {
                if (payloadLen >= sizeof(nlmsgerr)) {
                    nlmsgerr err{};
                    std::memcpy(&err, buf.data() + payloadOff, sizeof(err));
                    if (err.error != 0) {
                        return err.error;
                    }
                }
                offset += alignUp4(hdr.nlmsg_len);
                continue;
            }

            if (payloadLen >= sizeof(inet_diag_msg)) {
                inet_diag_msg diag{};
                std::memcpy(&diag, buf.data() + payloadOff, sizeof(diag));
                if (diag.idiag_inode != 0) {
                    const std::size_t msgEnd = offset + hdr.nlmsg_len;
                    std::size_t attrOff = payloadOff + k_diagHdrLen;
                    while (attrOff + sizeof(rtattr) <= msgEnd) {
                        rtattr rta{};
                        std::memcpy(&rta, buf.data() + attrOff, sizeof(rta));
                        if (rta.rta_len < k_rtaHdrLen || rta.rta_len > msgEnd - attrOff) {
                            break;
                        }
                        if (rta.rta_type == INET_DIAG_INFO) {
                            const std::size_t dataOff = attrOff + k_rtaHdrLen;
                            const std::size_t dataLen = rta.rta_len - k_rtaHdrLen;
                            tcp_info info{};
                            std::memcpy(&info, buf.data() + dataOff, std::min(dataLen, sizeof(info)));
                            std::uint64_t bytes = 0;
                            if (dataLen >= k_recvEnd) {
                                bytes += info.tcpi_bytes_received;
                            }
                            if (dataLen >= k_sentEnd) {
                                bytes += info.tcpi_bytes_sent;
                            }
                            out[diag.idiag_inode] = bytes;
                            break;
                        }
                        attrOff += alignUp4(rta.rta_len);
                    }
                }
            }

            offset += alignUp4(hdr.nlmsg_len);
        }
    }
}

[[nodiscard]] std::optional<std::unordered_map<std::uint64_t, std::uint64_t>> readTcpBytesByInode() {
    const UniqueFd sock(::socket(AF_NETLINK, SOCK_DGRAM | SOCK_CLOEXEC, NETLINK_SOCK_DIAG));
    if (!sock) {
        return std::nullopt;
    }

    timeval tv{};
    tv.tv_usec = 500'000;
    (void)::setsockopt(sock.get(), SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

    std::unordered_map<std::uint64_t, std::uint64_t> bytesByInode;
    std::vector<char> buf(32768);

    const int rc4 = queryTcpSockDiag(sock.get(), AF_INET, 1U, buf, bytesByInode);
    if (rc4 < 0) {
        return std::nullopt;
    }
    const int rc6 = queryTcpSockDiag(sock.get(), AF_INET6, 2U, buf, bytesByInode);
    if (rc6 < 0 && rc6 != -EAFNOSUPPORT && rc6 != -ENOENT && rc6 != -EPROTONOSUPPORT) {
        return std::nullopt;
    }

    return bytesByInode;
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
    std::uint64_t memoryBytes = 0;
    double cpu = 0.0;
    std::uint64_t diskDelta = 0;
    double memory = 0.0;
    double diskRate = 0.0;
    double network = 0.0;
};

struct ParsedStat {
    std::string name;
    int ppid = 0;
    std::uint64_t utime = 0;
    std::uint64_t stime = 0;
    std::uint64_t startTime = 0;
    std::uint64_t vsize = 0;
    std::uint64_t rssPages = 0;
    std::uint64_t startCode = 0;
};

[[nodiscard]] bool parseProcStatView(std::string_view statView, ParsedStat& out) {
    const std::size_t openParen = statView.find('(');
    const std::size_t closeParen = statView.rfind(')');
    if (openParen == std::string_view::npos || closeParen == std::string_view::npos || closeParen <= openParen ||
        closeParen + 2 >= statView.size()) {
        return false;
    }

    std::string_view rest = statView.substr(closeParen + 2);
    std::optional<int> ppid;
    std::optional<std::uint64_t> utime;
    std::optional<std::uint64_t> stime;
    std::optional<std::uint64_t> startTime;
    std::optional<std::uint64_t> vsize;
    std::optional<std::uint64_t> rssPages;
    std::uint64_t startCode = 0;

    for (int idx = 0; idx <= 23; ++idx) {
        const std::string_view tok = nextWhitespaceToken(rest);
        if (tok.empty()) {
            if (idx <= 21) {
                return false;
            }
            break;
        }
        switch (idx) {
        case 1:
            ppid = parseIntPrefix(tok);
            break;
        case 11:
            utime = parseUint64Exact(tok);
            break;
        case 12:
            stime = parseUint64Exact(tok);
            break;
        case 19:
            startTime = parseUint64Exact(tok);
            break;
        case 20:
            vsize = parseUint64Exact(tok);
            break;
        case 21:
            rssPages = parseUint64Exact(tok);
            break;
        case 23:
            startCode = parseUint64Exact(tok).value_or(0ULL);
            break;
        default:
            break;
        }
    }

    if (!ppid.has_value() || !utime.has_value() || !stime.has_value() || !startTime.has_value() || !vsize.has_value() ||
        !rssPages.has_value()) {
        return false;
    }

    out.name.assign(statView.substr(openParen + 1, closeParen - openParen - 1));
    out.ppid = *ppid;
    out.utime = *utime;
    out.stime = *stime;
    out.startTime = *startTime;
    out.vsize = *vsize;
    out.rssPages = *rssPages;
    out.startCode = startCode;
    return true;
}

[[nodiscard]] bool readProcStatAt(int dirFd, const char* relPath, ParsedStat& out, std::string& scratch) {
    const UniqueFd fd(::openat(dirFd, relPath, O_RDONLY | O_CLOEXEC));
    if (!fd) {
        return false;
    }
    char buf[1024];
    const auto n = readFdChunk(fd.get(), buf, sizeof(buf));
    if (!n.has_value() || *n == 0) {
        return false;
    }
    if (buf[*n - 1] == '\n') {
        return parseProcStatView(std::string_view(buf, *n), out);
    }

    scratch.assign(buf, *n);
    char more[4096];
    for (;;) {
        const auto m = readFdChunk(fd.get(), more, sizeof(more));
        if (!m.has_value()) {
            return false;
        }
        if (*m == 0) {
            break;
        }
        scratch.append(more, *m);
    }
    return parseProcStatView(scratch, out);
}

[[nodiscard]] std::uint64_t readIoBytesAt(int dirFd, const char* relPath, std::string& scratch, bool& denied) {
    const UniqueFd fd(::openat(dirFd, relPath, O_RDONLY | O_CLOEXEC));
    if (!fd) {
        if (isAccessDenied(errno)) {
            denied = true;
        }
        return 0;
    }

    const auto parseIo = [](std::string_view data, bool requireNewline, std::uint64_t& totalOut) -> bool {
        bool sawRead = false;
        bool sawWrite = false;
        std::uint64_t total = 0;
        std::string_view rest = data;
        while (!rest.empty()) {
            const std::size_t nl = rest.find('\n');
            if (requireNewline && nl == std::string_view::npos) {
                break;
            }
            const std::string_view line = nl == std::string_view::npos ? rest : rest.substr(0, nl);
            if (line.starts_with("read_bytes:")) {
                if (const auto v = parseUint64Exact(trimView(line.substr(11)))) {
                    total += *v;
                }
                sawRead = true;
            } else if (line.starts_with("write_bytes:")) {
                if (const auto v = parseUint64Exact(trimView(line.substr(12)))) {
                    total += *v;
                }
                sawWrite = true;
            }
            if (nl == std::string_view::npos) {
                break;
            }
            rest.remove_prefix(nl + 1);
        }
        if (sawRead && sawWrite) {
            totalOut = total;
            return true;
        }
        if (!requireNewline) {
            totalOut = total;
            return true;
        }
        return false;
    };

    char buf[512];
    const auto n = readFdChunk(fd.get(), buf, sizeof(buf));
    if (!n.has_value() || *n == 0) {
        return 0;
    }
    std::uint64_t ioBytes = 0;
    if (parseIo(std::string_view(buf, *n), true, ioBytes)) {
        return ioBytes;
    }

    scratch.assign(buf, *n);
    char more[4096];
    for (;;) {
        const auto m = readFdChunk(fd.get(), more, sizeof(more));
        if (!m.has_value() || *m == 0) {
            break;
        }
        scratch.append(more, *m);
    }
    (void)parseIo(scratch, false, ioBytes);
    return ioBytes;
}

[[nodiscard]] std::optional<std::uint64_t> readPssBytesAt(
    int dirFd, const char* relPath, std::string& scratch, bool& denied) {
    const UniqueFd fd(::openat(dirFd, relPath, O_RDONLY | O_CLOEXEC));
    if (!fd) {
        if (isAccessDenied(errno)) {
            denied = true;
        }
        return std::nullopt;
    }

    const auto parsePss = [](std::string_view data, bool requireNewline) -> std::optional<std::uint64_t> {
        std::string_view rest = data;
        while (!rest.empty()) {
            const std::size_t nl = rest.find('\n');
            if (requireNewline && nl == std::string_view::npos) {
                break;
            }
            const std::string_view line = nl == std::string_view::npos ? rest : rest.substr(0, nl);
            if (line.starts_with("Pss:")) {
                return parseScaledUint64(trimView(line.substr(4)), &sizeUnitScale);
            }
            if (nl == std::string_view::npos) {
                break;
            }
            rest.remove_prefix(nl + 1);
        }
        return std::nullopt;
    };

    char buf[1024];
    const auto n = readFdChunk(fd.get(), buf, sizeof(buf));
    if (!n.has_value() || *n == 0) {
        return std::nullopt;
    }
    if (const auto pss = parsePss(std::string_view(buf, *n), true)) {
        return pss;
    }

    scratch.assign(buf, *n);
    char more[4096];
    for (;;) {
        const auto m = readFdChunk(fd.get(), more, sizeof(more));
        if (!m.has_value() || *m == 0) {
            break;
        }
        scratch.append(more, *m);
    }
    return parsePss(scratch, false);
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

[[nodiscard]] std::optional<ParsedFdinfo> parseDrmFdinfo(
    std::string_view text, std::string_view fdName, bool includeVram) {
    std::string driver;
    std::string pdev;
    std::string clientId;
    ParsedFdinfo out;

    std::optional<std::uint64_t> residentVram;
    std::optional<std::uint64_t> memoryVram;
    std::optional<std::uint64_t> totalVram;
    std::optional<std::uint64_t> sharedVram;

    std::string_view rest = text;
    while (!rest.empty()) {
        const std::size_t nl = rest.find('\n');
        std::string_view line = nl == std::string_view::npos ? rest : rest.substr(0, nl);
        rest = nl == std::string_view::npos ? std::string_view{} : rest.substr(nl + 1);

        while (!line.empty() && std::isspace(static_cast<unsigned char>(line.front()))) {
            line.remove_prefix(1);
        }
        if (!line.starts_with("drm-")) {
            continue;
        }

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
        } else if (includeVram) {
            if (key.starts_with("drm-resident-")) {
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
            } else if (key.starts_with("drm-shared-")) {
                const std::string_view region = key.substr(11);
                if (region.starts_with("vram") || region.starts_with("local")) {
                    if (const auto bytes = parseScaledUint64(value, &sizeUnitScale)) {
                        sharedVram = sharedVram.value_or(0) + *bytes;
                    }
                }
            }
        }
    }

    if (driver.empty()) {
        return std::nullopt;
    }

    out.device = !pdev.empty() ? std::move(pdev) : std::move(driver);
    out.clientId = !clientId.empty() ? std::move(clientId) : std::string(fdName);
    if (includeVram) {
        // Subtract shared DMA-BUF VRAM (e.g. client swapchains imported by the compositor) to avoid double-counting
        std::optional<std::uint64_t> baseVram;
        if (residentVram.has_value()) {
            baseVram = residentVram;
        } else if (memoryVram.has_value()) {
            baseVram = memoryVram;
        } else {
            baseVram = totalVram;
        }
        if (baseVram.has_value()) {
            const std::uint64_t shared = sharedVram.value_or(0);
            out.vram = *baseVram > shared ? (*baseVram - shared) : 0ULL;
        }
    }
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

[[nodiscard]] GpuSnapshot readNvidiaGpuUsage(const QString& nvidiaSmiExecutable) {
    GpuSnapshot out;
    const std::string output = runSubprocess(nvidiaSmiExecutable, { u"pmon"_s, u"-c"_s, u"1"_s, u"-s"_s, u"um"_s });
    if (output.empty()) {
        return out;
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
        return out;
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
    return out;
}

void mergeGpuSnapshot(const GpuSnapshot& src, GpuSnapshot& dst) {
    for (const auto& [pid, raw] : src.raw) {
        auto& slot = dst.raw[pid];
        slot = std::max(slot, raw);
    }
    for (const auto& [pid, eff] : src.effective) {
        auto& slot = dst.effective[pid];
        slot = std::max(slot, eff);
    }
    for (const auto& [pid, vram] : src.vram) {
        dst.vram[pid] += vram;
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
    , m_nvidiaRuntimeStatusFiles(
          m_nvidiaSmiExecutable.isEmpty() ? std::vector<std::string>{} : discoverNvidiaRuntimeStatusFiles())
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
    const auto nvStatusFiles = m_nvidiaRuntimeStatusFiles;
    SnapshotState state = std::move(m_state);
    m_state = {};

    m_futureWatcher->setFuture(QtConcurrent::run(
        [state = std::move(state), generation, publish, cards, ssExec, nvExec, nvStatusFiles]() mutable {
            return takeSnapshot(std::move(state), generation, publish, cards, ssExec, nvExec, nvStatusFiles);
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
    const QList<gpuutil::DrmCard>& drmPowerCards, const QString& ssExecutable, const QString& nvidiaSmiExecutable,
    const std::vector<std::string>& nvidiaRuntimeStatusFiles) {
    const std::uint64_t cpuTotal = readCpuTotal();
    const auto now = std::chrono::steady_clock::now();
    const double elapsed =
        state.hasPrevious ? std::max(0.001, std::chrono::duration<double>(now - state.previousTime).count()) : 1.0;
    const std::uint64_t memoryTotal = publish ? readMemoryTotal() : 1ULL;
    const std::uint64_t deltaTotal =
        state.hasPrevious && cpuTotal > state.previousCpuTotal ? cpuTotal - state.previousCpuTotal : 1ULL;
    const double elapsedNs = std::max(1.0, elapsed * 1'000'000'000.0);
    const std::uint64_t pageSize = pageSizeBytes();

    // Query per-socket TCP byte counters directly via NETLINK_SOCK_DIAG and reuse cached inode->PID
    // ownership across ticks; only newly appearing TCP socket inodes trigger an fd lookup.
    // Fall back to `ss` only if NETLINK_SOCK_DIAG is unavailable.
    const auto tcpBytesByInode = readTcpBytesByInode();
    std::unordered_map<int, std::uint64_t> fallbackNetUsage;
    if (!tcpBytesByInode.has_value()) {
        fallbackNetUsage = readNetworkUsage(ssExecutable);
    }

    SnapshotState nextState;
    nextState.previousCpuTotal = cpuTotal;
    nextState.hasPrevious = true;
    nextState.previousTime = now;
    nextState.previous.reserve(std::max<std::size_t>(256, state.previous.size() + 32));
    nextState.previousDrm.reserve(state.previousDrm.size() + 16);

    std::unordered_set<std::uint64_t> unknownSocketInodes;
    std::unordered_map<int, std::uint64_t> netBytesByPid;
    if (tcpBytesByInode.has_value()) {
        nextState.socketOwners.reserve(tcpBytesByInode->size());
        for (const auto& [inode, bytes] : *tcpBytesByInode) {
            (void)bytes;
            if (!state.socketOwners.contains(inode)) {
                unknownSocketInodes.insert(inode);
            }
        }
    }

    struct AliveProcInfo {
        int pid = 0;
        std::uint64_t startTime = 0;
        std::array<char, 16> pidName{};
        std::size_t pidNameLen = 0;
        std::size_t rowIndex = std::numeric_limits<std::size_t>::max();
        bool kernel = false;
        bool fdScannedThisTick = false;
    };

    std::vector<RawProcess> rows;
    if (publish) {
        rows.reserve(std::max<std::size_t>(256, state.previous.size() + 32));
    }

    std::vector<AliveProcInfo> aliveProcs;
    aliveProcs.reserve(std::max<std::size_t>(256, state.previous.size() + 32));
    std::unordered_map<int, std::uint64_t> aliveStartByPid;
    aliveStartByPid.reserve(std::max<std::size_t>(256, state.previous.size() + 32));

    GpuSnapshot gpu;
    std::unordered_map<std::string, double> drmScaleCache;
    std::uint64_t totalIo = 0;

    // Reusable scratch buffers across the single-threaded scan (zero per-PID heap churn)
    std::string scratch;
    scratch.reserve(4096);
    std::string cmdScratch;
    cmdScratch.reserve(4096);
    std::string fdinfoScratch;
    fdinfoScratch.reserve(2048);
    std::vector<std::string_view> args;
    args.reserve(32);

    std::unordered_set<ClientPairKey, ClientPairKeyHash> seenClients;
    std::unordered_set<std::string> seenEngineGpus;
    std::unordered_map<DevEngineKey, double, DevEngineKeyHash> enginePcts;
    std::vector<ParsedFdinfo> fastParsedDrm;
    fastParsedDrm.reserve(8);

    const auto commitDrmList = [&](int pid, std::uint64_t startTime, std::vector<ParsedFdinfo>& entries) {
        if (entries.empty()) {
            return;
        }
        seenEngineGpus.clear();
        enginePcts.clear();
        std::optional<std::uint64_t> vramTotal;

        for (auto& parsed : entries) {
            if (parsed.vram.has_value()) {
                vramTotal = vramTotal.value_or(0) + *parsed.vram;
            }

            DrmClientKey stateKey{
                .pid = pid,
                .startTime = startTime,
                .device = std::move(parsed.device),
                .clientId = std::move(parsed.clientId),
            };
            const auto oldIt = state.previousDrm.find(stateKey);

            if (publish) {
                if (!parsed.engines.empty()) {
                    seenEngineGpus.insert(stateKey.device);
                    if (oldIt != state.previousDrm.end()) {
                        const auto& oldEngines = oldIt->second.engines;
                        for (const auto& [eng, ns] : parsed.engines) {
                            const auto prevEng = oldEngines.find(eng);
                            if (prevEng != oldEngines.end()) {
                                const std::uint64_t deltaNs = ns > prevEng->second ? ns - prevEng->second : 0ULL;
                                const auto capIt = parsed.capacities.find(eng);
                                const std::uint64_t cap = capIt != parsed.capacities.end() ? capIt->second : 1ULL;
                                const double pct =
                                    static_cast<double>(deltaNs) / (elapsedNs * static_cast<double>(cap)) * 100.0;
                                enginePcts[{ .device = stateKey.device, .engine = eng }] += pct;
                            }
                        }
                    }
                }

                if (!parsed.cycles.empty() && !parsed.totalCycles.empty()) {
                    seenEngineGpus.insert(stateKey.device);
                    if (oldIt != state.previousDrm.end()) {
                        const auto& oldCycles = oldIt->second.cycles;
                        const auto& oldTotals = oldIt->second.totalCycles;
                        for (const auto& [eng, cyc] : parsed.cycles) {
                            const auto totIt = parsed.totalCycles.find(eng);
                            const auto prevCycIt = oldCycles.find(eng);
                            const auto prevTotIt = oldTotals.find(eng);
                            if (totIt != parsed.totalCycles.end() && prevCycIt != oldCycles.end() &&
                                prevTotIt != oldTotals.end() && totIt->second > prevTotIt->second) {
                                const std::uint64_t deltaCyc = cyc > prevCycIt->second ? cyc - prevCycIt->second : 0ULL;
                                const std::uint64_t deltaTot = totIt->second - prevTotIt->second;
                                const auto capIt = parsed.capacities.find(eng);
                                const std::uint64_t cap = capIt != parsed.capacities.end() ? capIt->second : 1ULL;
                                const double pct = static_cast<double>(deltaCyc) /
                                                   (static_cast<double>(deltaTot) * static_cast<double>(cap)) * 100.0;
                                enginePcts[{ .device = stateKey.device, .engine = eng }] += pct;
                            }
                        }
                    }
                }
            }

            nextState.previousDrm.emplace(std::move(stateKey), DrmClientPrev{
                                                                   .engines = std::move(parsed.engines),
                                                                   .cycles = std::move(parsed.cycles),
                                                                   .totalCycles = std::move(parsed.totalCycles),
                                                               });
        }

        if (publish) {
            if (!seenEngineGpus.empty()) {
                std::unordered_map<std::string, double> perGpu;
                perGpu.reserve(seenEngineGpus.size());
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
                    const double scale = drmPowerScaleFor(dev, drmPowerCards, drmScaleCache);
                    maxEff = std::max(maxEff, pct * scale);
                }
                gpu.raw[pid] = maxRaw;
                gpu.effective[pid] = maxEff;
            }
            if (vramTotal.has_value()) {
                gpu.vram[pid] = *vramTotal;
            }
        }
    };

    const UniqueFd procDirFd(::open("/proc", O_RDONLY | O_DIRECTORY | O_CLOEXEC));
    if (procDirFd) {
        const int dupFd = ::fcntl(procDirFd.get(), F_DUPFD_CLOEXEC, 0);
        if (dupFd >= 0) {
            if (DIR* const procDir = ::fdopendir(dupFd)) {
                char relPath[64];
                while (const dirent* const entry = ::readdir(procDir)) {
                    const std::string_view pidName(entry->d_name);
                    const auto pidOpt = parseUint64Exact(pidName);
                    if (!pidOpt.has_value() || *pidOpt <= 1 ||
                        *pidOpt > static_cast<std::uint64_t>(std::numeric_limits<int>::max())) {
                        continue;
                    }
                    const int pid = static_cast<int>(*pidOpt);

                    // Single-file steady-state read: open <pid>/stat directly relative to /proc
                    if (!formatSubpath(relPath, sizeof(relPath), pidName, "stat")) {
                        continue;
                    }
                    ParsedStat parsedStat;
                    if (!readProcStatAt(procDirFd.get(), relPath, parsedStat, scratch)) {
                        continue;
                    }

                    const ProcKey key{ .pid = pid, .startTime = parsedStat.startTime };
                    const auto oldIt = state.previous.find(key);
                    const ProcPrev* const oldPrev = oldIt != state.previous.end() ? &oldIt->second : nullptr;

                    const bool execChanged =
                        oldPrev != nullptr && oldPrev->hasMetadata &&
                        (oldPrev->rawComm != parsedStat.name || oldPrev->startCode != parsedStat.startCode);

                    ProcPrev nextPrev;
                    nextPrev.cpuTicks = parsedStat.utime + parsedStat.stime;

                    // Carry forward cached owner/access/metadata/PSS/DRM state when the process hasn't exec'd
                    if (oldPrev != nullptr && !execChanged) {
                        nextPrev.hasOwner = oldPrev->hasOwner;
                        nextPrev.mine = oldPrev->mine;
                        nextPrev.ioDenied = oldPrev->ioDenied;
                        nextPrev.fdDenied = oldPrev->fdDenied;
                        nextPrev.pssDenied = oldPrev->pssDenied;
                        nextPrev.hasPss = oldPrev->hasPss;
                        nextPrev.pssBytes = oldPrev->pssBytes;
                        nextPrev.pssRssBytes = oldPrev->pssRssBytes;
                        nextPrev.nextPssRefresh = oldPrev->nextPssRefresh;
                        nextPrev.fdDiscovered = oldPrev->fdDiscovered;
                        nextPrev.nextFdDiscovery = oldPrev->nextFdDiscovery;
                    }

                    if (!nextPrev.hasOwner) {
                        struct stat st{};
                        if (::fstatat(procDirFd.get(), entry->d_name, &st, 0) == 0) {
                            nextPrev.mine = st.st_uid == ownUid();
                            nextPrev.hasOwner = true;
                        }
                    }

                    bool isKernel = parsedStat.vsize == 0;

                    if (publish) {
                        if (oldPrev != nullptr && oldPrev->hasMetadata && !execChanged && oldPrev->kernel == isKernel) {
                            nextPrev.hasMetadata = true;
                            nextPrev.kernel = oldPrev->kernel;
                            nextPrev.rawComm = oldPrev->rawComm;
                            nextPrev.startCode = oldPrev->startCode;
                            nextPrev.name = oldPrev->name;
                            nextPrev.command = oldPrev->command;
                            nextPrev.app = oldPrev->app;
                        } else if (isKernel) {
                            nextPrev.hasMetadata = true;
                            nextPrev.kernel = true;
                            nextPrev.rawComm = parsedStat.name;
                            nextPrev.startCode = parsedStat.startCode;
                            nextPrev.name = parsedStat.name;
                            nextPrev.command = QString::fromUtf8(
                                parsedStat.name.data(), static_cast<qsizetype>(parsedStat.name.size()));
                        } else {
                            const bool isElectron = containsLowerAscii(parsedStat.name, "electron");
                            const std::size_t cmdReadLimit = isElectron
                                                                 ? std::numeric_limits<std::size_t>::max()
                                                                 : std::max<std::size_t>(4096, k_maxCommandUtf8Bytes);
                            if (!formatSubpath(relPath, sizeof(relPath), pidName, "cmdline") ||
                                !readFileAtInto(procDirFd.get(), relPath, cmdScratch, cmdReadLimit)) {
                                continue;
                            }

                            args.clear();
                            std::string_view rest(cmdScratch);
                            while (!rest.empty()) {
                                const std::size_t nul = rest.find('\0');
                                const std::string_view part =
                                    nul == std::string_view::npos ? rest : rest.substr(0, nul);
                                if (!part.empty()) {
                                    args.push_back(part);
                                }
                                if (nul == std::string_view::npos) {
                                    break;
                                }
                                rest.remove_prefix(nul + 1);
                            }

                            nextPrev.rawComm = parsedStat.name;
                            nextPrev.startCode = parsedStat.startCode;
                            nextPrev.hasMetadata = true;

                            if (!args.empty()) {
                                std::string fullCommand;
                                const std::size_t maxLen =
                                    isElectron ? std::numeric_limits<std::size_t>::max() : k_maxCommandUtf8Bytes;
                                for (std::size_t i = 0; i < args.size(); ++i) {
                                    if (fullCommand.size() >= maxLen) {
                                        break;
                                    }
                                    if (i > 0) {
                                        fullCommand.push_back(' ');
                                    }
                                    const std::size_t rem = maxLen - fullCommand.size();
                                    fullCommand.append(args[i].substr(0, rem));
                                }

                                if (isElectron) {
                                    nextPrev.app = extractElectronApp(fullCommand);
                                }

                                // Replace kernel-truncated 15-character names with the matching executable basename
                                std::string displayName = parsedStat.name;
                                if (displayName.size() >= 15) {
                                    std::string_view first = args[0];
                                    const std::size_t space = first.find(' ');
                                    if (space != std::string_view::npos) {
                                        first = first.substr(0, space);
                                    }
                                    const std::size_t slash = first.rfind('/');
                                    const std::string_view exe =
                                        slash == std::string_view::npos ? first : first.substr(slash + 1);
                                    if (exe.starts_with(displayName)) {
                                        displayName.assign(exe);
                                    }
                                }

                                nextPrev.kernel = false;
                                nextPrev.name = std::move(displayName);
                                nextPrev.command =
                                    QString::fromUtf8(fullCommand.data(), static_cast<qsizetype>(fullCommand.size()))
                                        .left(k_maxCommandLength);
                            } else {
                                isKernel = true;
                                nextPrev.kernel = true;
                                nextPrev.name = parsedStat.name;
                                nextPrev.command = QString::fromUtf8(
                                    parsedStat.name.data(), static_cast<qsizetype>(parsedStat.name.size()));
                            }
                        }
                    } else if (oldPrev != nullptr && !execChanged && oldPrev->hasMetadata) {
                        nextPrev.hasMetadata = true;
                        nextPrev.kernel = oldPrev->kernel;
                        nextPrev.rawComm = oldPrev->rawComm;
                        nextPrev.startCode = oldPrev->startCode;
                        nextPrev.name = oldPrev->name;
                        nextPrev.command = oldPrev->command;
                        nextPrev.app = oldPrev->app;
                    }

                    // Disk I/O: only readable for own/privileged processes; EACCES is cached per (pid, startTime)
                    std::uint64_t ioBytes = 0;
                    if (!isKernel && !nextPrev.ioDenied && formatSubpath(relPath, sizeof(relPath), pidName, "io")) {
                        ioBytes = readIoBytesAt(procDirFd.get(), relPath, scratch, nextPrev.ioDenied);
                    }
                    nextPrev.ioBytes = ioBytes;

                    // RSS-gated PSS caching:
                    // Skip PTE walks for tiny (<4 MiB) and unchanged processes, refreshing only on
                    // >=4 MiB or >=5% RSS delta or a staggered 30s budget.
                    std::uint64_t memoryBytes = parsedStat.rssPages * pageSize;
                    if (publish) {
                        const std::uint64_t rssBytes = memoryBytes;
                        if (nextPrev.mine && !isKernel && rssBytes >= k_pssMinRssBytes && !nextPrev.pssDenied) {
                            bool needPssRefresh = !nextPrev.hasPss || now >= nextPrev.nextPssRefresh;
                            if (!needPssRefresh) {
                                const std::uint64_t rssDelta = rssBytes > nextPrev.pssRssBytes
                                                                   ? rssBytes - nextPrev.pssRssBytes
                                                                   : nextPrev.pssRssBytes - rssBytes;
                                if (rssDelta >= k_pssRssDeltaBytes ||
                                    (nextPrev.pssRssBytes > 0 && rssDelta * 20ULL >= nextPrev.pssRssBytes)) {
                                    needPssRefresh = true;
                                }
                            }

                            if (needPssRefresh) {
                                const bool firstPss = !nextPrev.hasPss;
                                if (formatSubpath(relPath, sizeof(relPath), pidName, "smaps_rollup")) {
                                    if (const auto pss =
                                            readPssBytesAt(procDirFd.get(), relPath, scratch, nextPrev.pssDenied)) {
                                        memoryBytes = *pss;
                                        nextPrev.hasPss = true;
                                        nextPrev.pssBytes = *pss;
                                        nextPrev.pssRssBytes = rssBytes;
                                        nextPrev.nextPssRefresh =
                                            firstPss ? now + std::chrono::milliseconds(k_pssRefreshIntervalMs / 2) +
                                                           staggeredOffset(pid, k_pssRefreshIntervalMs / 2)
                                                     : now + std::chrono::milliseconds(k_pssRefreshIntervalMs);
                                    } else {
                                        nextPrev.hasPss = false;
                                    }
                                }
                            } else {
                                memoryBytes = std::min(nextPrev.pssBytes, rssBytes);
                            }
                        } else if (rssBytes < k_pssMinRssBytes) {
                            nextPrev.hasPss = false;
                        }
                    }

                    // Cached DRM FD list with instant invalidation on FD close/reuse and staggered 20s discovery
                    bool fdScannedThisTick = false;
                    if (!isKernel && !nextPrev.fdDenied) {
                        bool needFullFdScan = !nextPrev.fdDiscovered || now >= nextPrev.nextFdDiscovery;

                        if (!needFullFdScan && oldPrev != nullptr && !execChanged && !oldPrev->drmFds.empty()) {
                            fastParsedDrm.clear();
                            bool invalidated = false;
                            for (const CachedDrmFd& cached : oldPrev->drmFds) {
                                if (!formatSubpath2(relPath, sizeof(relPath), pidName, "fdinfo", cached.fdName) ||
                                    !readFileAtInto(procDirFd.get(), relPath, fdinfoScratch)) {
                                    invalidated = true;
                                    break;
                                }
                                auto parsed = parseDrmFdinfo(fdinfoScratch, cached.fdName, publish);
                                if (!parsed.has_value() || parsed->device != cached.device ||
                                    parsed->clientId != cached.clientId) {
                                    invalidated = true;
                                    break;
                                }
                                fastParsedDrm.push_back(std::move(*parsed));
                            }

                            if (invalidated) {
                                needFullFdScan = true;
                            } else {
                                nextPrev.drmFds = oldPrev->drmFds;
                                commitDrmList(pid, parsedStat.startTime, fastParsedDrm);
                            }
                        }

                        if (needFullFdScan && formatSubpath(relPath, sizeof(relPath), pidName, "fd")) {
                            UniqueFd fdDirFd(::openat(procDirFd.get(), relPath, O_RDONLY | O_DIRECTORY | O_CLOEXEC));
                            if (!fdDirFd) {
                                if (isAccessDenied(errno)) {
                                    nextPrev.fdDenied = true;
                                }
                            } else if (DIR* const fdDir = ::fdopendir(fdDirFd.get())) {
                                (void)fdDirFd.release();
                                const int dirFd = ::dirfd(fdDir);
                                fdScannedThisTick = true;

                                UniqueFd fdinfoDirFd;
                                bool fdinfoOpenAttempted = false;
                                bool hasDrm = false;
                                fastParsedDrm.clear();

                                char linkBuf[64];
                                while (const dirent* const fdEntry = ::readdir(fdDir)) {
                                    if (fdEntry->d_name[0] == '.') {
                                        continue;
                                    }
                                    const ssize_t len = ::readlinkat(dirFd, fdEntry->d_name, linkBuf, sizeof(linkBuf));
                                    if (len <= 0) {
                                        continue;
                                    }
                                    const std::string_view target(linkBuf, static_cast<std::size_t>(len));

                                    if (target.starts_with("/dev/dri/")) {
                                        if (!fdinfoOpenAttempted) {
                                            fdinfoOpenAttempted = true;
                                            if (formatSubpath(relPath, sizeof(relPath), pidName, "fdinfo")) {
                                                fdinfoDirFd = UniqueFd(::openat(
                                                    procDirFd.get(), relPath, O_RDONLY | O_DIRECTORY | O_CLOEXEC));
                                            }
                                        }
                                        if (!fdinfoDirFd ||
                                            !readFileAtInto(fdinfoDirFd.get(), fdEntry->d_name, fdinfoScratch)) {
                                            continue;
                                        }
                                        auto parsed = parseDrmFdinfo(fdinfoScratch, fdEntry->d_name, publish);
                                        if (!parsed.has_value()) {
                                            continue;
                                        }
                                        if (!hasDrm) {
                                            hasDrm = true;
                                            seenClients.clear();
                                        }
                                        const ClientPairKey pairKey{
                                            .device = parsed->device,
                                            .clientId = parsed->clientId,
                                        };
                                        if (!seenClients.insert(pairKey).second) {
                                            continue;
                                        }
                                        nextPrev.drmFds.push_back({
                                            .fdName = fdEntry->d_name,
                                            .device = parsed->device,
                                            .clientId = parsed->clientId,
                                        });
                                        fastParsedDrm.push_back(std::move(*parsed));
                                    } else if (!unknownSocketInodes.empty() && target.size() > 9 &&
                                               target.starts_with("socket:[") && target.back() == ']') {
                                        if (const auto inode = parseUint64Exact(target.substr(8, target.size() - 9))) {
                                            if (unknownSocketInodes.erase(*inode) > 0) {
                                                nextState.socketOwners[*inode] = {
                                                    .pid = pid,
                                                    .startTime = parsedStat.startTime,
                                                };
                                                netBytesByPid[pid] += tcpBytesByInode->at(*inode);
                                            }
                                        }
                                    }
                                }
                                ::closedir(fdDir);

                                const bool firstDiscovery = !nextPrev.fdDiscovered;
                                nextPrev.fdDiscovered = true;
                                nextPrev.nextFdDiscovery =
                                    firstDiscovery ? now + std::chrono::milliseconds(k_fdDiscoveryIntervalMs / 2) +
                                                         staggeredOffset(pid, k_fdDiscoveryIntervalMs / 2)
                                                   : now + std::chrono::milliseconds(k_fdDiscoveryIntervalMs);

                                if (hasDrm) {
                                    commitDrmList(pid, parsedStat.startTime, fastParsedDrm);
                                }
                            }
                        }
                    }

                    std::uint64_t deltaCpu = 0;
                    std::uint64_t deltaIo = 0;
                    if (oldPrev != nullptr) {
                        deltaCpu = nextPrev.cpuTicks > oldPrev->cpuTicks ? nextPrev.cpuTicks - oldPrev->cpuTicks : 0ULL;
                        deltaIo = ioBytes > oldPrev->ioBytes ? ioBytes - oldPrev->ioBytes : 0ULL;
                    }
                    totalIo += deltaIo;

                    AliveProcInfo alive;
                    alive.pid = pid;
                    alive.startTime = parsedStat.startTime;
                    if (pidName.size() < alive.pidName.size()) {
                        std::memcpy(alive.pidName.data(), pidName.data(), pidName.size() + 1);
                        alive.pidNameLen = pidName.size();
                    }
                    alive.kernel = isKernel;
                    alive.fdScannedThisTick = fdScannedThisTick;

                    if (publish) {
                        alive.rowIndex = rows.size();
                        RawProcess proc;
                        proc.pid = pid;
                        proc.ppid = parsedStat.ppid;
                        proc.name = nextPrev.name;
                        proc.command = nextPrev.command;
                        proc.kernel = isKernel;
                        proc.app = nextPrev.app;
                        proc.mine = nextPrev.mine;
                        proc.cpuTicks = nextPrev.cpuTicks;
                        proc.startTime = parsedStat.startTime;
                        proc.ioBytes = ioBytes;
                        proc.memoryBytes = memoryBytes;
                        // Share of the whole processor
                        proc.cpu =
                            std::min(100.0, static_cast<double>(deltaCpu) / static_cast<double>(deltaTotal) * 100.0);
                        proc.diskDelta = deltaIo;
                        proc.memory = static_cast<double>(memoryBytes) / static_cast<double>(memoryTotal) * 100.0;
                        proc.diskRate = static_cast<double>(deltaIo) / elapsed;
                        rows.push_back(std::move(proc));
                    }

                    aliveProcs.push_back(alive);
                    aliveStartByPid[pid] = parsedStat.startTime;
                    nextState.previous.emplace(key, std::move(nextPrev));
                }
                ::closedir(procDir);
            } else {
                ::close(dupFd);
            }
        }
    }

    // Resolve TCP socket ownership for live sockets:
    // 1. Validate cached socket->(pid, startTime) owners against alive processes
    // 2. Only if genuinely new/reassigned socket inodes exist, scan /proc/<pid>/fd with early exit
    // 3. Cache unresolved inodes (e.g. root/other-user sockets) as pid=0 so they never re-trigger scans
    if (tcpBytesByInode.has_value()) {
        for (const auto& [inode, bytes] : *tcpBytesByInode) {
            if (nextState.socketOwners.contains(inode)) {
                continue;
            }
            if (const auto cachedIt = state.socketOwners.find(inode); cachedIt != state.socketOwners.end()) {
                const CachedSocketOwner& owner = cachedIt->second;
                if (owner.pid == 0) {
                    nextState.socketOwners.emplace(inode, owner);
                } else {
                    const auto aliveIt = aliveStartByPid.find(owner.pid);
                    if (aliveIt != aliveStartByPid.end() && aliveIt->second == owner.startTime) {
                        nextState.socketOwners.emplace(inode, owner);
                        netBytesByPid[owner.pid] += bytes;
                    } else {
                        unknownSocketInodes.insert(inode);
                    }
                }
            }
        }

        if (!unknownSocketInodes.empty() && procDirFd) {
            char relPath[64];
            char linkBuf[64];
            for (const AliveProcInfo& info : aliveProcs) {
                if (unknownSocketInodes.empty()) {
                    break;
                }
                if (info.kernel || info.fdScannedThisTick || info.pidNameLen == 0) {
                    continue;
                }
                const ProcKey key{ .pid = info.pid, .startTime = info.startTime };
                const auto prevIt = nextState.previous.find(key);
                if (prevIt == nextState.previous.end() || prevIt->second.fdDenied) {
                    continue;
                }
                const std::string_view pidName(info.pidName.data(), info.pidNameLen);
                if (!formatSubpath(relPath, sizeof(relPath), pidName, "fd")) {
                    continue;
                }
                UniqueFd fdDirFd(::openat(procDirFd.get(), relPath, O_RDONLY | O_DIRECTORY | O_CLOEXEC));
                if (!fdDirFd) {
                    if (isAccessDenied(errno)) {
                        prevIt->second.fdDenied = true;
                    }
                    continue;
                }
                if (DIR* const fdDir = ::fdopendir(fdDirFd.get())) {
                    (void)fdDirFd.release();
                    const int dirFd = ::dirfd(fdDir);
                    while (const dirent* const fdEntry = ::readdir(fdDir)) {
                        if (fdEntry->d_name[0] == '.') {
                            continue;
                        }
                        const ssize_t len = ::readlinkat(dirFd, fdEntry->d_name, linkBuf, sizeof(linkBuf));
                        if (len <= 9) {
                            continue;
                        }
                        const std::string_view target(linkBuf, static_cast<std::size_t>(len));
                        if (!target.starts_with("socket:[") || target.back() != ']') {
                            continue;
                        }
                        if (const auto inode = parseUint64Exact(target.substr(8, target.size() - 9))) {
                            if (unknownSocketInodes.erase(*inode) > 0) {
                                nextState.socketOwners[*inode] = {
                                    .pid = info.pid,
                                    .startTime = info.startTime,
                                };
                                netBytesByPid[info.pid] += tcpBytesByInode->at(*inode);
                                if (unknownSocketInodes.empty()) {
                                    break;
                                }
                            }
                        }
                    }
                    ::closedir(fdDir);
                }
            }

            for (const std::uint64_t unresolved : unknownSocketInodes) {
                nextState.socketOwners[unresolved] = { .pid = 0, .startTime = 0 };
            }
        }
    }

    // Apply network totals & deltas
    const auto& activeNetMap = tcpBytesByInode.has_value() ? netBytesByPid : fallbackNetUsage;
    for (const AliveProcInfo& info : aliveProcs) {
        const ProcKey key{ .pid = info.pid, .startTime = info.startTime };
        const auto netIt = activeNetMap.find(info.pid);
        const std::uint64_t netBytes = netIt != activeNetMap.end() ? netIt->second : 0ULL;
        nextState.previous[key].netBytes = netBytes;

        if (publish && info.rowIndex < rows.size()) {
            std::uint64_t deltaNet = 0;
            if (const auto oldIt = state.previous.find(key); oldIt != state.previous.end()) {
                deltaNet = netBytes > oldIt->second.netBytes ? netBytes - oldIt->second.netBytes : 0ULL;
            }
            rows[info.rowIndex].network = static_cast<double>(deltaNet) / elapsed;
        }
    }

    SnapshotResult result;
    result.generation = generation;
    result.publish = publish;
    result.nextState = std::move(nextState);

    if (!publish) {
        return result;
    }

    if (!nvidiaSmiExecutable.isEmpty() && !allNvidiaGpusSuspended(nvidiaRuntimeStatusFiles)) {
        mergeGpuSnapshot(readNvidiaGpuUsage(nvidiaSmiExecutable), gpu);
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

    std::ranges::sort(rows, [](const RawProcess& a, const RawProcess& b) {
        if (a.cpu > b.cpu) {
            return true;
        }
        if (a.cpu < b.cpu) {
            return false;
        }
        if (a.network > b.network) {
            return true;
        }
        if (a.network < b.network) {
            return false;
        }
        return a.pid < b.pid;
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
        map.insert(u"memoryBytes"_s, static_cast<qreal>(proc.memoryBytes));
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
