#include "hyprextras.hpp"

#include <qdir.h>
#include <qjsonarray.h>
#include <qlocalsocket.h>
#include <qloggingcategory.h>
#include <qmetatype.h>
#include <qqmlengine.h>
#include <qsharedpointer.h>
#include <qvariant.h>

#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include <atomic>
#include <csignal>
#include <cstring>

#include "hyprdevices.hpp"

namespace {

using Qt::StringLiterals::operator""_s;

Q_LOGGING_CATEGORY(lcHypr, "caelestia.services.hypr", QtInfoMsg)

// Async-signal-safe batch command that clears active reserved areas on SIGTERM/SIGINT/SIGHUP
struct ReservedCleanupState {
    char socketPath[sizeof(sockaddr_un::sun_path)]{};
    char payload[2048]{};
    std::atomic<size_t> payloadLen{ 0 };
};

ReservedCleanupState g_reservedCleanup;

void sendUnixPayloadRaw(const char* socketPath, const char* data, size_t len) noexcept {
    if (!socketPath || socketPath[0] == '\0' || !data || len == 0)
        return;

    const int fd = ::socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0)
        return;

    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    const size_t pathLen = ::strnlen(socketPath, sizeof(addr.sun_path) - 1);
    std::memcpy(addr.sun_path, socketPath, pathLen);
    addr.sun_path[pathLen] = '\0';

    if (::connect(fd, reinterpret_cast<const sockaddr*>(&addr), sizeof(addr)) == 0) {
        size_t written = 0;
        while (written < len) {
            const ssize_t n = ::write(fd, data + written, len - written);
            if (n <= 0)
                break;
            written += static_cast<size_t>(n);
        }
        // Wait for Hyprland's reply before closing so the IPC server does not abort on POLLHUP
        ::shutdown(fd, SHUT_WR);
        timeval tv{};
        tv.tv_usec = 200000;
        ::setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        char reply[64];
        while (::read(fd, reply, sizeof(reply)) > 0) {
        }
    }

    ::close(fd);
}

struct sigaction g_prevSigTerm{};
struct sigaction g_prevSigInt{};
struct sigaction g_prevSigHup{};

void reservedCleanupSignalHandler(int sig) noexcept {
    const size_t len = g_reservedCleanup.payloadLen.exchange(0, std::memory_order_acq_rel);
    if (len > 0)
        sendUnixPayloadRaw(g_reservedCleanup.socketPath, g_reservedCleanup.payload, len);

    const struct sigaction* prev = nullptr;
    if (sig == SIGTERM)
        prev = &g_prevSigTerm;
    else if (sig == SIGINT)
        prev = &g_prevSigInt;
    else if (sig == SIGHUP)
        prev = &g_prevSigHup;

    if (prev) {
        ::sigaction(sig, prev, nullptr);
    } else {
        struct sigaction dfl{};
        dfl.sa_handler = SIG_DFL;
        sigemptyset(&dfl.sa_mask);
        ::sigaction(sig, &dfl, nullptr);
    }
    ::raise(sig);
}

void installReservedCleanupSignals() {
    static bool installed = false;
    if (installed)
        return;
    installed = true;

    struct sigaction sa{};
    sa.sa_handler = reservedCleanupSignalHandler;
    sigemptyset(&sa.sa_mask);
    sa.sa_flags = 0;
    ::sigaction(SIGTERM, &sa, &g_prevSigTerm);
    ::sigaction(SIGINT, &sa, &g_prevSigInt);
    ::sigaction(SIGHUP, &sa, &g_prevSigHup);
}

QString luaQuote(QString str) {
    str.replace(u'\\', u"\\\\"_s).replace(u'"', u"\\\""_s);
    return u'"' + str + u'"';
}

QString formatReservedLua(const QString& monitor, int top, int bottom, int left, int right) {
    return u"eval hl.monitor({ output = %1, reserved_area = { top = %2, bottom = %3, left = %4, right = %5 } })"_s
        .arg(luaQuote(monitor))
        .arg(top)
        .arg(bottom)
        .arg(left)
        .arg(right);
}

QString toLua(const QVariant& value) {
    switch (value.typeId()) {
    case QMetaType::Bool:
        return value.toBool() ? u"true"_s : u"false"_s;
    case QMetaType::Int:
    case QMetaType::LongLong:
    case QMetaType::Double:
        return value.toString();
    case QMetaType::QVariantMap: {
        QStringList fields;
        const auto map = value.toMap();
        for (auto it = map.constBegin(); it != map.constEnd(); ++it)
            fields << it.key() + u" = "_s + toLua(it.value());
        return u"{ "_s + fields.join(u", "_s) + u" }"_s;
    }
    default: {
        auto str = value.toString();
        str.replace(u'\\', u"\\\\"_s).replace(u'"', u"\\\""_s);
        return u'"' + str + u'"';
    }
    }
}

} // namespace

namespace caelestia::shell::services::hypr {

HyprExtras::HyprExtras(QObject* parent)
    : QObject(parent)
    , m_socket(nullptr)
    , m_socketValid(false)
    , m_devices(new HyprDevices(this)) {
    const auto his = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
    if (his.isEmpty()) {
        qCWarning(lcHypr) << "$HYPRLAND_INSTANCE_SIGNATURE is unset. Unable to connect to Hyprland socket.";
        return;
    }

    auto hyprDir = u"%1/hypr/%2"_s.arg(qEnvironmentVariable("XDG_RUNTIME_DIR"), his);
    if (!QDir(hyprDir).exists()) {
        hyprDir = u"/tmp/hypr/"_s + his;

        if (!QDir(hyprDir).exists()) {
            qCWarning(lcHypr) << "Hyprland socket directory does not exist. Unable to connect to Hyprland socket.";
            return;
        }
    }

    m_requestSocket = hyprDir + u"/.socket.sock"_s;
    m_eventSocket = hyprDir + u"/.socket2.sock"_s;

    refreshOptions();
    refreshDevices();

    m_socket = new QLocalSocket(this);

    QObject::connect(m_socket, &QLocalSocket::errorOccurred, this, &HyprExtras::socketError);
    QObject::connect(m_socket, &QLocalSocket::stateChanged, this, &HyprExtras::socketStateChanged);
    QObject::connect(m_socket, &QLocalSocket::readyRead, this, &HyprExtras::readEvent);

    m_socket->connectToServer(m_eventSocket, QLocalSocket::ReadOnly);
}

HyprExtras::~HyprExtras() {
    const size_t len = g_reservedCleanup.payloadLen.exchange(0, std::memory_order_acq_rel);
    if (len > 0)
        sendUnixPayloadRaw(g_reservedCleanup.socketPath, g_reservedCleanup.payload, len);
}

QVariantMap HyprExtras::options() const {
    return m_options;
}

HyprDevices* HyprExtras::devices() const {
    return m_devices;
}

void HyprExtras::message(const QString& message) {
    if (message.isEmpty())
        return;

    makeRequest(message, [](bool success, const QByteArray& res) {
        if (!success)
            qCWarning(lcHypr) << "message: request error:" << QString::fromUtf8(res);
    });
}

void HyprExtras::batchMessage(const QStringList& messages) {
    if (messages.isEmpty())
        return;

    makeRequest(u"[[BATCH]]"_s + messages.join(u";"_s), [](bool success, const QByteArray& res) {
        if (!success)
            qCWarning(lcHypr) << "batchMessage: request error:" << QString::fromUtf8(res);
    });
}

void HyprExtras::batchRequest(const QStringList& requests, const QJSValue& callback) {
    if (requests.isEmpty())
        return;

    makeRequest(u"[[BATCH]]"_s + requests.join(u';'), [callback, this](bool success, const QByteArray& res) {
        if (!success) {
            qCWarning(lcHypr) << "batchRequest: request error:" << QString::fromUtf8(res);
            return;
        }

        auto* const engine = qmlEngine(this);
        if (!engine)
            return;

        QJSValueList args;
        const auto replies = QString::fromUtf8(res.trimmed()).split(u"\n\n\n"_s);
        for (const auto& reply : replies) {
            QJsonParseError err{};
            const auto doc = QJsonDocument::fromJson(reply.toUtf8(), &err);
            args << (err.error == QJsonParseError::NoError ? engine->toScriptValue(doc.toVariant())
                                                           : engine->toScriptValue(reply));
        }

        callback.call(args);
    });
}

void HyprExtras::applyOptions(const QVariantMap& options) {
    if (options.isEmpty())
        return;

    QString request;
    request.reserve(12 + options.size() * 40);
    request += u"[[BATCH]]"_s;
    for (auto it = options.constBegin(); it != options.constEnd(); ++it) {
        const auto parts = it.key().split(u':');
        request += u"eval hl.config({ "_s + parts.join(u" = { "_s) + u" = "_s + toLua(it.value()) +
                   u" }"_s.repeated(parts.size() - 1) + u" });"_s;
    }

    makeRequest(request, [this](bool success, const QByteArray& res) {
        if (success)
            refreshOptions();
        else
            qCWarning(lcHypr) << "applyOptions: request error" << QString::fromUtf8(res);
    });
}

void HyprExtras::registerLayerRule(const QVariantMap& rule) {
    if (rule.isEmpty())
        return;

    const auto lua = u"hl.layer_rule("_s + toLua(rule) + u')';
    if (m_layerRules.contains(lua))
        return;

    m_layerRules << lua;
    message(u"eval "_s + lua);
}

void HyprExtras::setReservedArea(const QString& monitor, int top, int bottom, int left, int right) {
    if (monitor.isEmpty() || m_requestSocket.isEmpty())
        return;

    const bool nonZero = top > 0 || bottom > 0 || left > 0 || right > 0;
    if (nonZero)
        m_reservedAreas.insert(monitor, QMargins(left, top, right, bottom));
    else
        m_reservedAreas.remove(monitor);

    updateReservedCleanupPayload();
    message(formatReservedLua(monitor, top, bottom, left, right));
}

void HyprExtras::clearReservedArea(const QString& monitor) {
    if (monitor.isEmpty() || m_requestSocket.isEmpty())
        return;

    m_reservedAreas.remove(monitor);
    updateReservedCleanupPayload();

    const QByteArray sockPath = m_requestSocket.toUtf8();
    const QByteArray cmd = formatReservedLua(monitor, 0, 0, 0, 0).toUtf8();
    sendUnixPayloadRaw(sockPath.constData(), cmd.constData(), static_cast<size_t>(cmd.size()));
}

void HyprExtras::applyReservedAreas() {
    if (m_reservedAreas.isEmpty())
        return;

    QStringList cmds;
    cmds.reserve(m_reservedAreas.size());
    for (auto it = m_reservedAreas.cbegin(); it != m_reservedAreas.cend(); ++it) {
        const auto& m = it.value();
        cmds << formatReservedLua(it.key(), m.top(), m.bottom(), m.left(), m.right());
    }

    if (cmds.size() == 1)
        message(cmds.first());
    else
        batchMessage(cmds);
}

void HyprExtras::updateReservedCleanupPayload() const {
    g_reservedCleanup.payloadLen.store(0, std::memory_order_release);
    if (m_reservedAreas.isEmpty() || m_requestSocket.isEmpty())
        return;

    const QByteArray sockPath = m_requestSocket.toUtf8();
    if (static_cast<size_t>(sockPath.size()) >= sizeof(g_reservedCleanup.socketPath))
        return;

    QStringList cmds;
    cmds.reserve(m_reservedAreas.size());
    for (auto it = m_reservedAreas.cbegin(); it != m_reservedAreas.cend(); ++it)
        cmds << formatReservedLua(it.key(), 0, 0, 0, 0);

    const QByteArray batch = (cmds.size() == 1 ? cmds.first() : u"[[BATCH]]"_s + cmds.join(u';')).toUtf8();
    if (static_cast<size_t>(batch.size()) >= sizeof(g_reservedCleanup.payload))
        return;

    std::memcpy(g_reservedCleanup.socketPath, sockPath.constData(), static_cast<size_t>(sockPath.size()) + 1);
    std::memcpy(g_reservedCleanup.payload, batch.constData(), static_cast<size_t>(batch.size()));
    g_reservedCleanup.payloadLen.store(static_cast<size_t>(batch.size()), std::memory_order_release);
    installReservedCleanupSignals();
}

void HyprExtras::applyLayerRules() {
    if (m_layerRules.isEmpty())
        return;

    message(u"eval "_s + m_layerRules.join(u'\n'));
}

void HyprExtras::refreshOptions() {
    makeSingleRequestJson(m_optionsRefresh, u"descriptions"_s, [this](bool success, const QJsonDocument& response) {
        if (!success)
            return;

        const auto options = response.array();
        bool dirty = false;

        for (const auto& o : std::as_const(options)) {
            const auto obj = o.toObject();
            // NOTE(fork): Hyprland 0.57 flattened these to { name, current, ... }; older ones nest
            // them as { value, data: { current } }
            const auto key =
                obj.contains(u"name"_s) ? obj.value(u"name"_s).toString() : obj.value(u"value"_s).toString();
            const auto value = obj.contains(u"current"_s)
                                   ? obj.value(u"current"_s).toVariant()
                                   : obj.value(u"data"_s).toObject().value(u"current"_s).toVariant();
            if (m_options.value(key) != value) {
                dirty = true;
                m_options.insert(key, value);
            }
        }

        if (dirty)
            emit optionsChanged();
    });
}

void HyprExtras::refreshDevices() {
    makeSingleRequestJson(m_devicesRefresh, u"devices"_s, [this](bool success, const QJsonDocument& response) {
        if (success)
            m_devices->updateLastIpcObject(response.object());
    });
}

void HyprExtras::socketError(QLocalSocket::LocalSocketError error) const {
    if (!m_socketValid)
        qCWarning(lcHypr) << "socketError: unable to connect to Hyprland event socket:" << error;
    else
        qCWarning(lcHypr) << "socketError: Hyprland event socket error:" << error;
}

void HyprExtras::socketStateChanged(QLocalSocket::LocalSocketState state) {
    if (state == QLocalSocket::UnconnectedState && m_socketValid)
        qCWarning(lcHypr) << "socketStateChanged: Hyprland event socket disconnected.";

    m_socketValid = state == QLocalSocket::ConnectedState;
    if (m_socketValid)
        applyReservedAreas();
}

void HyprExtras::readEvent() {
    while (true) {
        auto rawEvent = m_socket->readLine();
        if (rawEvent.isEmpty())
            break;

        rawEvent.truncate(rawEvent.length() - 1); // Remove trailing \n
        const auto sep = rawEvent.indexOf(">>");
        if (sep < 0) {
            qCWarning(lcHypr) << "readEvent: malformed event (no >> separator):" << rawEvent;
            continue;
        }

        handleEvent(QString::fromUtf8(QByteArrayView(rawEvent.data(), sep)));
    }
}

void HyprExtras::handleEvent(const QString& event) {
    if (event == u"configreloaded") {
        applyLayerRules();
        applyReservedAreas();
        refreshOptions();
    } else if (event == u"monitoradded" || event == u"monitoraddedv2") {
        applyReservedAreas();
    } else if (event == u"activelayout") {
        refreshDevices();
    }
}

void HyprExtras::makeSingleRequestJson(
    SocketState& state, const QString& request, const std::function<void(bool, QJsonDocument)>& callback) {
    if (state.socket)
        state.socket->deleteLater();

    ++state.generation;
    const auto generation = state.generation;

    state.socket = makeRequestJson(request, [&state, generation, callback](bool success, const QJsonDocument& res) {
        if (generation == state.generation)
            callback(success, res);
    });
}

HyprExtras::SocketPtr HyprExtras::makeRequestJson(
    const QString& request, const std::function<void(bool, QJsonDocument)>& callback) {
    return makeRequest(u"j/"_s + request, [callback](bool success, const QByteArray& response) {
        QJsonParseError err{};
        const auto doc = QJsonDocument::fromJson(response, &err);
        callback(success && err.error == QJsonParseError::NoError, doc);
    });
}

HyprExtras::SocketPtr HyprExtras::makeRequest(
    const QString& request, const std::function<void(bool, QByteArray)>& callback) {
    if (m_requestSocket.isEmpty())
        return {};

    auto* const socket = new QLocalSocket(this);
    const auto buffer = QSharedPointer<QByteArray>::create();

    QObject::connect(socket, &QLocalSocket::connected, this, [socket, request] {
        socket->write(request.toUtf8());
        socket->flush();
    });

    QObject::connect(socket, &QLocalSocket::readyRead, this, [socket, buffer] {
        buffer->append(socket->readAll());
    });

    // Hyprland closes the socket once the full response is written
    QObject::connect(socket, &QLocalSocket::errorOccurred, this, [=](QLocalSocket::LocalSocketError err) {
        if (err == QLocalSocket::PeerClosedError) {
            buffer->append(socket->readAll());
            callback(true, std::move(*buffer));
        } else {
            qCWarning(lcHypr) << "makeRequest: error making request:" << err << "| request:" << request;
            callback(false, {});
        }
        socket->deleteLater();
    });

    socket->connectToServer(m_requestSocket);

    return socket;
}

} // namespace caelestia::shell::services::hypr
