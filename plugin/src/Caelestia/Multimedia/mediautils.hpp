#pragma once

#include <qobject.h>
#include <qqmlintegration.h>

namespace caelestia::shell::multimedia {

class MediaUtils : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    Q_INVOKABLE static bool isSupported(const QString& path);
    Q_INVOKABLE static bool isImage(const QString& path);
    Q_INVOKABLE static bool isVideo(const QString& path);

    // Evicts unreferenced textures/images from Qt Quick's global QQuickPixmapCache.
    Q_INVOKABLE static void purgePixmapCache();
};

} // namespace caelestia::shell::multimedia
