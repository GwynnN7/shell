#include "sparklineitem.hpp"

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

void premultiply(
    const QColor& color, float alphaScale, unsigned char& r, unsigned char& g, unsigned char& b, unsigned char& a) {
    const float alphaF = std::clamp(color.alphaF() * alphaScale, 0.0f, 1.0f);
    r = static_cast<unsigned char>(std::clamp(std::lround(color.redF() * alphaF * 255.0f), 0L, 255L));
    g = static_cast<unsigned char>(std::clamp(std::lround(color.greenF() * alphaF * 255.0f), 0L, 255L));
    b = static_cast<unsigned char>(std::clamp(std::lround(color.blueF() * alphaF * 255.0f), 0L, 255L));
    a = static_cast<unsigned char>(std::clamp(std::lround(alphaF * 255.0f), 0L, 255L));
}

void appendRoundDisc(std::vector<Vertex>& out, float cx, float cy, float innerR, float outerR, unsigned char r,
    unsigned char g, unsigned char b, unsigned char a) {
    constexpr int k_steps = 10;
    const Vertex vc = makeVertex(cx, cy, r, g, b, a);
    for (int i = 0; i < k_steps; ++i) {
        const float a0 = static_cast<float>(2.0 * M_PI) * static_cast<float>(i) / k_steps;
        const float a1 = static_cast<float>(2.0 * M_PI) * static_cast<float>(i + 1) / k_steps;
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

void appendSeries(std::vector<Vertex>& out, const CircularBuffer* buffer, const QColor& color, qreal fillAlpha,
    qreal width, qreal height, int historyLength, qreal maxValue, qreal slideProgress, qreal lineWidth, float dpr) {
    if (!buffer || buffer->count() < 2 || historyLength < 2 || maxValue <= 0.0 || width <= 0.0 || height <= 0.0)
        return;

    const int len = buffer->count();
    const qreal stepX = width / static_cast<qreal>(historyLength - 1);
    const qreal startX = width - (len - 1) * stepX - stepX * slideProgress + stepX;
    const float h = static_cast<float>(height);

    std::vector<std::pair<float, float>> pts;
    pts.reserve(static_cast<size_t>(len));
    for (int i = 0; i < len; ++i) {
        const float x = static_cast<float>(startX + i * stepX);
        const float y = static_cast<float>(height - (buffer->at(i) / maxValue) * height);
        pts.emplace_back(x, y);
    }

    // Filled area under the curve
    if (fillAlpha > 0.0) {
        unsigned char fr = 0;
        unsigned char fg = 0;
        unsigned char fb = 0;
        unsigned char fa = 0;
        premultiply(color, static_cast<float>(fillAlpha), fr, fg, fb, fa);
        for (size_t i = 1; i < pts.size(); ++i) {
            const auto [x0, y0] = pts[i - 1];
            const auto [x1, y1] = pts[i];
            appendQuad(out, makeVertex(x0, y0, fr, fg, fb, fa), makeVertex(x1, y1, fr, fg, fb, fa),
                makeVertex(x0, h, fr, fg, fb, fa), makeVertex(x1, h, fr, fg, fb, fa));
        }
    }

    // Anti-aliased per-segment stroke with round joins/caps so sharp peaks keep full thickness
    if (lineWidth > 0.0) {
        unsigned char sr = 0;
        unsigned char sg = 0;
        unsigned char sb = 0;
        unsigned char sa = 0;
        premultiply(color, 1.0f, sr, sg, sb, sa);

        const float aa = 1.0f / std::max(1.0f, dpr);
        const float halfW = static_cast<float>(lineWidth) * 0.5f;
        const float innerHalf = std::max(0.0f, halfW - aa * 0.5f);
        const float outerHalf = halfW + aa * 0.5f;

        for (size_t i = 1; i < pts.size(); ++i) {
            const auto [x0, y0] = pts[i - 1];
            const auto [x1, y1] = pts[i];
            const float dx = x1 - x0;
            const float dy = y1 - y0;
            const float d = std::hypot(dx, dy);
            if (d < 1e-5f)
                continue;

            const float nx = -dy / d;
            const float ny = dx / d;

            const Vertex aO0 = makeVertex(x0 + nx * outerHalf, y0 + ny * outerHalf, 0, 0, 0, 0);
            const Vertex aI0 = makeVertex(x0 + nx * innerHalf, y0 + ny * innerHalf, sr, sg, sb, sa);
            const Vertex aI1 = makeVertex(x0 - nx * innerHalf, y0 - ny * innerHalf, sr, sg, sb, sa);
            const Vertex aO1 = makeVertex(x0 - nx * outerHalf, y0 - ny * outerHalf, 0, 0, 0, 0);

            const Vertex bO0 = makeVertex(x1 + nx * outerHalf, y1 + ny * outerHalf, 0, 0, 0, 0);
            const Vertex bI0 = makeVertex(x1 + nx * innerHalf, y1 + ny * innerHalf, sr, sg, sb, sa);
            const Vertex bI1 = makeVertex(x1 - nx * innerHalf, y1 - ny * innerHalf, sr, sg, sb, sa);
            const Vertex bO1 = makeVertex(x1 - nx * outerHalf, y1 - ny * outerHalf, 0, 0, 0, 0);

            appendQuad(out, aO0, bO0, aI0, bI0);
            if (innerHalf > 0.0f)
                appendQuad(out, aI0, bI0, aI1, bI1);
            appendQuad(out, aI1, bI1, aO1, bO1);
        }

        for (const auto& [px, py] : pts)
            appendRoundDisc(out, px, py, innerHalf, outerHalf, sr, sg, sb, sa);
    }
}

} // namespace

SparklineItem::SparklineItem(QQuickItem* parent)
    : QQuickItem(parent) {
    setFlag(ItemHasContents, true);
    setClip(true);
}

void SparklineItem::geometryChange(const QRectF& newGeometry, const QRectF& oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size())
        update();
}

QSGNode* SparklineItem::updatePaintNode(QSGNode* oldNode, UpdatePaintNodeData* data) {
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
    const float dpr = window() ? static_cast<float>(window()->effectiveDevicePixelRatio()) : 1.0f;
    // Draw line1 first (behind), then line2 (in front)
    appendSeries(verts, m_line1, m_line1Color, m_line1FillAlpha, width(), height(), m_historyLength, m_maxValue,
        m_slideProgress, m_lineWidth, dpr);
    appendSeries(verts, m_line2, m_line2Color, m_line2FillAlpha, width(), height(), m_historyLength, m_maxValue,
        m_slideProgress, m_lineWidth, dpr);

    auto* const geom = node->geometry();
    geom->allocate(static_cast<int>(verts.size()));
    if (!verts.empty())
        std::memcpy(geom->vertexData(), verts.data(), verts.size() * sizeof(Vertex));
    node->markDirty(QSGNode::DirtyGeometry);
    return node;
}

void SparklineItem::connectBuffer(CircularBuffer* buffer) {
    if (!buffer)
        return;

    connect(buffer, &CircularBuffer::valuesChanged, this, [this] {
        update();
    });
    connect(buffer, &QObject::destroyed, this, [this, buffer] {
        if (m_line1 == buffer) {
            m_line1 = nullptr;
            emit line1Changed();
        }
        if (m_line2 == buffer) {
            m_line2 = nullptr;
            emit line2Changed();
        }
        update();
    });
}

CircularBuffer* SparklineItem::line1() const {
    return m_line1;
}

void SparklineItem::setLine1(CircularBuffer* buffer) {
    if (m_line1 == buffer)
        return;
    if (m_line1)
        disconnect(m_line1, nullptr, this, nullptr);
    m_line1 = buffer;
    connectBuffer(buffer);
    emit line1Changed();
    update();
}

CircularBuffer* SparklineItem::line2() const {
    return m_line2;
}

void SparklineItem::setLine2(CircularBuffer* buffer) {
    if (m_line2 == buffer)
        return;
    if (m_line2)
        disconnect(m_line2, nullptr, this, nullptr);
    m_line2 = buffer;
    connectBuffer(buffer);
    emit line2Changed();
    update();
}

QColor SparklineItem::line1Color() const {
    return m_line1Color;
}

void SparklineItem::setLine1Color(const QColor& color) {
    if (m_line1Color == color)
        return;
    m_line1Color = color;
    emit line1ColorChanged();
    update();
}

QColor SparklineItem::line2Color() const {
    return m_line2Color;
}

void SparklineItem::setLine2Color(const QColor& color) {
    if (m_line2Color == color)
        return;
    m_line2Color = color;
    emit line2ColorChanged();
    update();
}

qreal SparklineItem::line1FillAlpha() const {
    return m_line1FillAlpha;
}

void SparklineItem::setLine1FillAlpha(qreal alpha) {
    if (qFuzzyCompare(m_line1FillAlpha, alpha))
        return;
    m_line1FillAlpha = alpha;
    emit line1FillAlphaChanged();
    update();
}

qreal SparklineItem::line2FillAlpha() const {
    return m_line2FillAlpha;
}

void SparklineItem::setLine2FillAlpha(qreal alpha) {
    if (qFuzzyCompare(m_line2FillAlpha, alpha))
        return;
    m_line2FillAlpha = alpha;
    emit line2FillAlphaChanged();
    update();
}

qreal SparklineItem::maxValue() const {
    return m_maxValue;
}

void SparklineItem::setMaxValue(qreal value) {
    if (qFuzzyCompare(m_maxValue, value))
        return;
    m_maxValue = value;
    emit maxValueChanged();
    update();
}

qreal SparklineItem::slideProgress() const {
    return m_slideProgress;
}

void SparklineItem::setSlideProgress(qreal progress) {
    if (qFuzzyCompare(m_slideProgress, progress))
        return;
    m_slideProgress = progress;
    emit slideProgressChanged();
    update();
}

int SparklineItem::historyLength() const {
    return m_historyLength;
}

void SparklineItem::setHistoryLength(int length) {
    if (m_historyLength == length)
        return;
    m_historyLength = length;
    emit historyLengthChanged();
    update();
}

qreal SparklineItem::lineWidth() const {
    return m_lineWidth;
}

void SparklineItem::setLineWidth(qreal width) {
    if (qFuzzyCompare(m_lineWidth, width))
        return;
    m_lineWidth = width;
    emit lineWidthChanged();
    update();
}

} // namespace caelestia::shell::components
