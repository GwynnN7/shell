#include "visualanalyser.hpp"

#include <qqmlengine.h>
#include <qrect.h>
#include <qsize.h>
#include <qtconcurrentrun.h>

#include "remotecache.hpp"

namespace caelestia::shell::multimedia {

namespace {

constexpr QSize k_providerSize(64, 64);

} // namespace

VisualAnalyser::VisualAnalyser(QObject* parent)
    : QObject(parent) {
    QObject::connect(RemoteCache::instance(), &RemoteCache::updated, this, [this](const QUrl& url, const QUrl& file) {
        if (QUrl(m_source) == url)
            analyse(file.toLocalFile());
    });
}

VisualAnalyser::~VisualAnalyser() {
    m_pixmap.clear(this);
}

QString VisualAnalyser::source() const {
    return m_source;
}

void VisualAnalyser::setSource(const QString& source) {
    if (m_source == source)
        return;

    m_source = source;
    emit sourceChanged();

    if (m_complete)
        resolve();
}

void VisualAnalyser::classBegin() {}

void VisualAnalyser::componentComplete() {
    m_complete = true;
    resolve();
}

void VisualAnalyser::resolve() {
    m_pixmap.clear(this);

    if (m_source.isEmpty())
        return;

    const QUrl url(m_source);
    if (RemoteCache::isRemote(url)) {
        RemoteCache::instance()->fetch(url).then(this, [this, url](const QUrl& file) {
            if (QUrl(m_source) == url)
                analyse(file.toLocalFile());
        });
    } else if (url.scheme() == u"image") {
        analyseProvider(url);
    } else {
        analyse(url.isLocalFile() ? url.toLocalFile() : m_source);
    }
}

void VisualAnalyser::analyse(const QString& path) {
    apply(media::analyseForPath(path));
}

void VisualAnalyser::analyseProvider(const QUrl& url) {
    auto* const engine = qmlEngine(this);
    if (!engine)
        return;

    m_pixmap.load(engine, url, QRect(), k_providerSize, QQuickPixmap::Cache | QQuickPixmap::Asynchronous);
    if (m_pixmap.isReady())
        onPixmapLoaded();
    else if (m_pixmap.isLoading())
        m_pixmap.connectFinished(this, SLOT(onPixmapLoaded()));
}

void VisualAnalyser::onPixmapLoaded() {
    if (!m_pixmap.isReady())
        return;

    auto image = m_pixmap.image();
    m_pixmap.clear(this);
    if (image.isNull())
        return;

    apply(QtConcurrent::run([image = std::move(image)] {
        return media::analyseImage(image);
    }));
}

void VisualAnalyser::apply(QFuture<media::Analysis> future) {
    future.then(this, [this, source = m_source](media::Analysis analysis) {
        if (source != m_source)
            return;

        m_analysis = std::move(analysis);
        emit dominantColourChanged();
        emit luminanceChanged();
    });
}

QColor VisualAnalyser::dominantColour() const {
    return m_analysis.dominant;
}

qreal VisualAnalyser::luminance() const {
    return m_analysis.luminance;
}

} // namespace caelestia::shell::multimedia
