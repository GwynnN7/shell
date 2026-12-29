#include "wavyline.hpp"

#include <qmath.h>
#include <qquickwindow.h>
#include <qsgnode.h>
#include <qsgvertexcolormaterial.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <utility>
#include <vector>

namespace caelestia::shell::components {

namespace {

using Vertex = QSGGeometry::ColoredPoint2D;

inline Vertex makeVertex(float x, float y, unsigned char r, unsigned char g, unsigned char b, unsigned char a) {
    Vertex v;
    v.set(x, y, r, g, b, a);
    return v;
}

inline void appendTri(std::vector<Vertex>& out, const Vertex& a, const Vertex& b, const Vertex& c) {
    out.push_back(a);
    out.push_back(b);
    out.push_back(c);
}

inline void appendQuad(std::vector<Vertex>& out, const Vertex& a, const Vertex& b, const Vertex& c, const Vertex& d) {
    appendTri(out, a, b, c);
    appendTri(out, b, d, c);
}

void appendRoundCap(std::vector<Vertex>& out, const QPointF& center, float nx, float ny, float innerR, float outerR,
    unsigned char r, unsigned char g, unsigned char b, unsigned char a) {
    constexpr int k_capSteps = 8;
    const float baseAngle = std::atan2(ny, nx);
    const float cx = static_cast<float>(center.x());
    const float cy = static_cast<float>(center.y());
    const Vertex vc = makeVertex(cx, cy, r, g, b, a);

    for (int i = 0; i < k_capSteps; ++i) {
        const float a0 = baseAngle + static_cast<float>(M_PI) * static_cast<float>(i) / k_capSteps;
        const float a1 = baseAngle + static_cast<float>(M_PI) * static_cast<float>(i + 1) / k_capSteps;
        const float c0 = std::cos(a0);
        const float s0 = std::sin(a0);
        const float c1 = std::cos(a1);
        const float s1 = std::sin(a1);

        const Vertex vi0 = makeVertex(cx + innerR * c0, cy + innerR * s0, r, g, b, a);
        const Vertex vi1 = makeVertex(cx + innerR * c1, cy + innerR * s1, r, g, b, a);
        const Vertex vo0 = makeVertex(cx + outerR * c0, cy + outerR * s0, 0, 0, 0, 0);
        const Vertex vo1 = makeVertex(cx + outerR * c1, cy + outerR * s1, 0, 0, 0, 0);

        if (innerR > 0.0f)
            appendTri(out, vc, vi0, vi1);
        appendQuad(out, vi0, vo0, vi1, vo1);
    }
}

} // namespace

WavyLine::WavyLine(QQuickItem* parent)
    : QQuickItem(parent)
    , m_lineWidth(4)
    , m_amplitudeMultiplier(0.5)
    , m_frequency(6)
    , m_startX(0)
    , m_fullLength(0)
    , m_color(Qt::white)
    , m_waveProgress(0)
    , m_pathType(PathType::Linear)
    , m_startAngle(0)
    , m_fullAngle(360)
    , m_radius(-1)
    , m_value(1)
    , m_startAngleRad(0)
    , m_fullAngleRad(2 * M_PI) {
    setFlag(ItemHasContents, true);
}

int WavyLine::lineWidth() const {
    return m_lineWidth;
}

void WavyLine::setLineWidth(int lineWidth) {
    if (m_lineWidth != lineWidth) {
        m_lineWidth = lineWidth;
        emit lineWidthChanged();
        update();
    }
}

qreal WavyLine::amplitudeMultiplier() const {
    return m_amplitudeMultiplier;
}

void WavyLine::setAmplitudeMultiplier(qreal amplitudeMultiplier) {
    if (!qFuzzyCompare(m_amplitudeMultiplier + 1.0, amplitudeMultiplier + 1.0)) {
        m_amplitudeMultiplier = amplitudeMultiplier;
        emit amplitudeMultiplierChanged();
        update();
    }
}

int WavyLine::frequency() const {
    return m_frequency;
}

void WavyLine::setFrequency(int frequency) {
    if (m_frequency != frequency) {
        m_frequency = frequency;
        emit frequencyChanged();
        update();
    }
}

qreal WavyLine::startX() const {
    return m_startX;
}

void WavyLine::setStartX(qreal startX) {
    if (!qFuzzyCompare(m_startX + 1.0, startX + 1.0)) {
        m_startX = startX;
        emit startXChanged();
        update();
    }
}

qreal WavyLine::fullLength() const {
    return m_fullLength;
}

void WavyLine::setFullLength(qreal fullLength) {
    if (!qFuzzyCompare(m_fullLength + 1.0, fullLength + 1.0)) {
        m_fullLength = fullLength;
        emit fullLengthChanged();
        update();
    }
}

QColor WavyLine::color() const {
    return m_color;
}

void WavyLine::setColor(const QColor& color) {
    if (m_color != color) {
        m_color = color;
        emit colorChanged();
        update();
    }
}

qreal WavyLine::waveProgress() const {
    return m_waveProgress;
}

void WavyLine::setWaveProgress(qreal progress) {
    if (!qFuzzyCompare(m_waveProgress + 1.0, progress + 1.0)) {
        m_waveProgress = progress;
        emit waveProgressChanged();
        update();
    }
}

WavyLine::PathType WavyLine::pathType() const {
    return m_pathType;
}

void WavyLine::setPathType(PathType pathType) {
    if (m_pathType != pathType) {
        m_pathType = pathType;
        emit pathTypeChanged();
        update();
    }
}

qreal WavyLine::startAngle() const {
    return m_startAngle;
}

void WavyLine::setStartAngle(qreal startAngle) {
    if (!qFuzzyCompare(m_startAngle + 1.0, startAngle + 1.0)) {
        m_startAngle = startAngle;
        m_startAngleRad = startAngle * M_PI / 180.0;
        emit startAngleChanged();
        update();
    }
}

qreal WavyLine::fullAngle() const {
    return m_fullAngle;
}

void WavyLine::setFullAngle(qreal fullAngle) {
    if (!qFuzzyCompare(m_fullAngle + 1.0, fullAngle + 1.0)) {
        m_fullAngle = fullAngle;
        m_fullAngleRad = fullAngle * M_PI / 180.0;
        emit fullAngleChanged();
        update();
    }
}

qreal WavyLine::radius() const {
    return m_radius;
}

void WavyLine::setRadius(qreal radius) {
    if (!qFuzzyCompare(m_radius + 1.0, radius + 1.0)) {
        m_radius = radius;
        emit radiusChanged();
        update();
    }
}

qreal WavyLine::value() const {
    return m_value;
}

void WavyLine::setValue(qreal value) {
    if (!qFuzzyCompare(m_value + 1.0, value + 1.0)) {
        m_value = value;
        emit valueChanged();
        update();
    }
}

void WavyLine::geometryChange(const QRectF& newGeometry, const QRectF& oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size())
        update();
}

void WavyLine::buildLinearPoints(QList<QPointF>& points) const {
    const auto amplitude = m_lineWidth * m_amplitudeMultiplier;
    const auto phase = m_waveProgress * 2 * M_PI;
    const auto centerY = height() / 2.0;
    const auto len = m_fullLength > 0 ? m_fullLength : 1.0;
    const auto start = m_lineWidth / 2.0;
    const auto fullEnd = width() - m_lineWidth / 2.0;
    const auto drawEnd = start + (fullEnd - start) * m_value;

    if (drawEnd < start)
        return;

    const int count = qMax(1, qCeil(drawEnd - start));
    points.reserve(count + 1);
    for (int x = qFloor(start); x <= drawEnd; ++x) {
        const auto theta = m_frequency * 2 * M_PI * (x + m_startX) / len + phase;
        points.append(QPointF(x, centerY + amplitude * qSin(theta)));
    }
}

void WavyLine::buildArcPoints(QList<QPointF>& points) const {
    if (m_fullAngleRad <= 0)
        return;

    const auto amplitude = m_lineWidth * m_amplitudeMultiplier;
    const auto cx = width() / 2.0;
    const auto cy = height() / 2.0;
    const auto radius = m_radius > 0 ? m_radius : (qMin(width(), height()) - m_lineWidth - 2 * amplitude) / 2.0;
    if (radius <= 0)
        return;

    const auto phase = m_waveProgress * 2 * M_PI;
    const auto arcLen = radius * m_fullAngleRad;
    const auto len = m_fullLength > 0 ? m_fullLength : arcLen;
    const auto drawAngleRad = m_fullAngleRad * m_value;
    if (drawAngleRad <= 0)
        return;

    const int segments = qMax(64, qCeil(radius * drawAngleRad));
    const auto dTheta = drawAngleRad / segments;

    points.reserve(segments + 1);
    for (int i = 0; i <= segments; ++i) {
        const auto theta = m_startAngleRad + i * dTheta;
        const auto s = i * dTheta * radius;
        const auto phi = m_frequency * 2 * M_PI * (s + m_startX) / len + phase;
        const auto r = radius + amplitude * qSin(phi);
        points.append(QPointF(cx + r * qCos(theta), cy + r * qSin(theta)));
    }
}

QSGNode* WavyLine::updatePaintNode(QSGNode* oldNode, UpdatePaintNodeData* data) {
    Q_UNUSED(data);

    auto* node = static_cast<QSGGeometryNode*>(oldNode);
    if (!node) {
        node = new QSGGeometryNode();
        auto* const geom = new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0);
        geom->setDrawingMode(QSGGeometry::DrawTriangles);
        node->setGeometry(geom);
        node->setFlag(QSGNode::OwnsGeometry);
        node->setMaterial(new QSGVertexColorMaterial());
        node->setFlag(QSGNode::OwnsMaterial);
    }

    std::vector<Vertex> verts;
    if (m_lineWidth > 0 && m_color.alpha() > 0 && width() > 0 && height() > 0) {
        QList<QPointF> points;
        if (m_pathType == PathType::Arc)
            buildArcPoints(points);
        else
            buildLinearPoints(points);

        if (!points.isEmpty()) {
            const float alphaF = m_color.alphaF();
            const auto r =
                static_cast<unsigned char>(std::clamp(std::lround(m_color.redF() * alphaF * 255.0f), 0L, 255L));
            const auto g =
                static_cast<unsigned char>(std::clamp(std::lround(m_color.greenF() * alphaF * 255.0f), 0L, 255L));
            const auto b =
                static_cast<unsigned char>(std::clamp(std::lround(m_color.blueF() * alphaF * 255.0f), 0L, 255L));
            const auto a = static_cast<unsigned char>(std::clamp(std::lround(alphaF * 255.0f), 0L, 255L));

            const float dpr = window() ? static_cast<float>(window()->effectiveDevicePixelRatio()) : 1.0f;
            const float aa = 1.0f / std::max(1.0f, dpr);
            const float halfW = static_cast<float>(m_lineWidth) * 0.5f;
            const float innerHalf = std::max(0.0f, halfW - aa * 0.5f);
            const float outerHalf = halfW + aa * 0.5f;

            const auto n = points.size();
            verts.reserve(static_cast<size_t>(n) * 18 + 160);

            if (n == 1) {
                appendRoundCap(verts, points[0], 1.0f, 0.0f, innerHalf, outerHalf, r, g, b, a);
                appendRoundCap(verts, points[0], -1.0f, 0.0f, innerHalf, outerHalf, r, g, b, a);
            } else {
                auto normalAt = [&](qsizetype i) {
                    const QPointF& prev = points[i > 0 ? i - 1 : 0];
                    const QPointF& next = points[i + 1 < n ? i + 1 : n - 1];
                    const float tx = static_cast<float>(next.x() - prev.x());
                    const float ty = static_cast<float>(next.y() - prev.y());
                    const float len = std::hypot(tx, ty);
                    if (len < 1e-5f)
                        return std::pair<float, float>{ 0.0f, 1.0f };
                    return std::pair<float, float>{ -ty / len, tx / len };
                };

                auto [nx0, ny0] = normalAt(0);
                appendRoundCap(verts, points[0], nx0, ny0, innerHalf, outerHalf, r, g, b, a);

                float p0x = static_cast<float>(points[0].x());
                float p0y = static_cast<float>(points[0].y());
                Vertex po0 = makeVertex(p0x + nx0 * outerHalf, p0y + ny0 * outerHalf, 0, 0, 0, 0);
                Vertex pi0 = makeVertex(p0x + nx0 * innerHalf, p0y + ny0 * innerHalf, r, g, b, a);
                Vertex pi1 = makeVertex(p0x - nx0 * innerHalf, p0y - ny0 * innerHalf, r, g, b, a);
                Vertex po1 = makeVertex(p0x - nx0 * outerHalf, p0y - ny0 * outerHalf, 0, 0, 0, 0);

                float lastNx = nx0;
                float lastNy = ny0;
                for (qsizetype i = 1; i < n; ++i) {
                    const auto [nx, ny] = normalAt(i);
                    lastNx = nx;
                    lastNy = ny;
                    const float px = static_cast<float>(points[i].x());
                    const float py = static_cast<float>(points[i].y());
                    const Vertex co0 = makeVertex(px + nx * outerHalf, py + ny * outerHalf, 0, 0, 0, 0);
                    const Vertex ci0 = makeVertex(px + nx * innerHalf, py + ny * innerHalf, r, g, b, a);
                    const Vertex ci1 = makeVertex(px - nx * innerHalf, py - ny * innerHalf, r, g, b, a);
                    const Vertex co1 = makeVertex(px - nx * outerHalf, py - ny * outerHalf, 0, 0, 0, 0);

                    appendQuad(verts, po0, co0, pi0, ci0);
                    if (innerHalf > 0.0f)
                        appendQuad(verts, pi0, ci0, pi1, ci1);
                    appendQuad(verts, pi1, ci1, po1, co1);

                    po0 = co0;
                    pi0 = ci0;
                    pi1 = ci1;
                    po1 = co1;
                }

                appendRoundCap(verts, points[n - 1], -lastNx, -lastNy, innerHalf, outerHalf, r, g, b, a);
            }
        }
    }

    auto* const geom = node->geometry();
    geom->allocate(static_cast<int>(verts.size()));
    if (!verts.empty())
        std::memcpy(geom->vertexData(), verts.data(), verts.size() * sizeof(Vertex));
    node->markDirty(QSGNode::DirtyGeometry);
    return node;
}

} // namespace caelestia::shell::components
