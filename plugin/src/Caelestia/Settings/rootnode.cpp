#include "rootnode.hpp"

#include <qjsonobject.h>

namespace caelestia::shell::settings {

RootNode::RootNode(bool watch, const QString& path, RootNode* fallback, QObject* parent)
    : ObjectNode(fallback, parent)
    , m_file(new SettingsFile(watch, path, this)) {
    QObject::connect(batcher(), &ChangeBatcher::dirtied, this, &RootNode::saveToFile);
    QObject::connect(m_file, &SettingsFile::changed, this, &RootNode::reloadFromFile);
    QObject::connect(m_file, &SettingsFile::readFailed, this, [this](const QString& error) {
        emit treeLoadFailed(this, error);
    });
    QObject::connect(m_file, &SettingsFile::writeFailed, this, [this](const QString& error) {
        emit treeSaveFailed(this, error);
    });
}

void RootNode::load() {
    if (m_file->load() != SettingsFile::LoadResult::Changed)
        reloadFromFile();
}

QList<Diagnostic> RootNode::diagnostics() const {
    return m_diagnostics;
}

bool RootNode::migrateJson(QJsonObject& json) {
    Q_UNUSED(json);
    return false;
}

void RootNode::reloadFromFile() {
    const auto oldDiagnostics = m_diagnostics;
    m_diagnostics.clear();

    auto json = m_file->read().value_or(QJsonObject());
    bool migrated = false;
    if (json.isObject()) {
        auto obj = json.toObject();
        migrated = migrateJson(obj);
        if (migrated)
            json = obj;
    }

    syncJson(json, m_diagnostics);

    if (migrated)
        m_file->write(json);

    if (m_diagnostics != oldDiagnostics)
        emit diagnosticsChanged();

    emit treeLoaded(this);
}

void RootNode::saveToFile() {
    m_file->write(toJson());
}

} // namespace caelestia::shell::settings
