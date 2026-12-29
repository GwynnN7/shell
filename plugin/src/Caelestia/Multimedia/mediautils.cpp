#include "mediautils.hpp"

// Qt exposes no public API to purge unreferenced entries from QQuickPixmapCache
#include <caelestia/media/analysis.hpp>
#include <private/qquickpixmapcache_p.h>

#include "util/mediatypes.hpp"

namespace caelestia::shell::multimedia {

bool MediaUtils::isSupported(const QString& path) {
    return media::isSupported(path);
}

bool MediaUtils::isImage(const QString& path) {
    return util::media::isImage(path);
}

bool MediaUtils::isVideo(const QString& path) {
    return util::media::isVideo(path);
}

void MediaUtils::purgePixmapCache() {
    QQuickPixmap::purgeCache();
}

} // namespace caelestia::shell::multimedia
