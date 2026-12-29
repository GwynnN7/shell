#include "visualiserbars.hpp"

#include <qquickwindow.h>
#include <qsgnode.h>
#include <qsgvertexcolormaterial.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

namespace caelestia::shell::components {

namespace {

using Vertex = QSGGeometry::ColoredPoint2D;

struct Gradient {
    float pR, pG, pB, pA;
    float sR, sG, sB, sA;
    float baseline;
    float invMaxH;
    bool mirrored;

    Vertex vertex(float x, float y, bool transparent = false) const {
        Vertex v;
        if (transparent) {
            v.set(x, y, 0, 0, 0, 0);
            return v;
        }
        const float dist = mirrored ? std::abs(y - baseline) : (baseline - y);
        const float t = std::clamp(dist * invMaxH, 0.0f, 1.0f);
        const float r = sR + (pR - sR) * t;
        const float g = sG + (pG - sG) * t;
        const float b = sB + (pB - sB) * t;
        const float a = sA + (pA - sA) * t;
        v.set(x, y, static_cast<unsigned char>(std::clamp(std::lround(r * a * 255.0f), 0L, 255L)),
            static_cast<unsigned char>(std::clamp(std::lround(g * a * 255.0f), 0L, 255L)),
            static_cast<unsigned char>(std::clamp(std::lround(b * a * 255.0f), 0L, 255L)),
            static_cast<unsigned char>(std::clamp(std::lround(a * 255.0f), 0L, 255L)));
        return v;
    }
};

struct Slice {
    float dist;
    float halfW;
    float nx;
    float ny;
};

inline void appendTri(std::vector<Vertex>& out, const Vertex& a, const Vertex& b, const Vertex& c) {
    out.push_back(a);
    out.push_back(b);
    out.push_back(c);
}

inline void appendQuad(std::vector<Vertex>& out, const Vertex& a, const Vertex& b, const Vertex& c, const Vertex& d) {
    appendTri(out, a, b, c);
    appendTri(out, b, d, c);
}

// Appends one convex half-bar as horizontal strips so the vertical gradient interpolates
// cleanly across the bar (including the clamp at maxBarHeight) without diagonal seams.
void appendHalfBar(std::vector<Vertex>& out, const Gradient& grad, float x0, float x1, float yBase, float yTip,
    float maxBarHeight, float radius, float aa, bool skipBaseAA) {
    constexpr int k_arcSteps = 5;
    const float w = x1 - x0;
    const float h = std::abs(yBase - yTip);
    if (w <= 0.0f || h <= 0.0f)
        return;

    const float dir = yTip < yBase ? -1.0f : 1.0f;
    const float cx = (x0 + x1) * 0.5f;
    const float hw = w * 0.5f;
    const float r = std::min({ radius, hw, h });
    const float inset = std::min(aa * 0.5f, std::min(w * 0.25f, h * 0.25f));
    const float outset = aa * 0.5f;

    std::vector<Slice> slices;
    slices.reserve(k_arcSteps + 4);
    slices.push_back({ 0.0f, hw, 1.0f, skipBaseAA ? 0.0f : -1.0f });

    const bool hasClamp = maxBarHeight > 0.0f && maxBarHeight < h;
    if (r > 0.25f) {
        const float arcStart = h - r;
        if (hasClamp && maxBarHeight < arcStart)
            slices.push_back({ maxBarHeight, hw, 1.0f, 0.0f });

        bool insertedClamp = !(hasClamp && maxBarHeight > arcStart);
        for (int i = 0; i <= k_arcSteps; ++i) {
            const float ang = static_cast<float>(M_PI * 0.5) * static_cast<float>(i) / static_cast<float>(k_arcSteps);
            const float c = std::cos(ang);
            const float s = std::sin(ang);
            const float dist = arcStart + r * s;
            if (!insertedClamp && dist >= maxBarHeight) {
                if (dist > maxBarHeight + 1e-4f) {
                    const float cs = std::clamp((maxBarHeight - arcStart) / r, 0.0f, 1.0f);
                    const float cc = std::sqrt(std::max(0.0f, 1.0f - cs * cs));
                    slices.push_back({ maxBarHeight, hw - r + r * cc, cc, cs });
                }
                insertedClamp = true;
            }
            slices.push_back({ dist, hw - r + r * c, c, s });
        }
    } else {
        if (hasClamp)
            slices.push_back({ maxBarHeight, hw, 1.0f, 0.0f });
        slices.push_back({ h, hw, 1.0f, 1.0f });
    }

    auto sliceVerts = [&](const Slice& s, Vertex& oL, Vertex& iL, Vertex& iR, Vertex& oR) {
        const float y = yBase + dir * s.dist;
        const float xL = cx - s.halfW;
        const float xR = cx + s.halfW;
        const float yIn = y - dir * s.ny * inset;
        const float yOut = y + dir * s.ny * outset;
        oL = grad.vertex(xL - s.nx * outset, yOut, true);
        iL = grad.vertex(xL + s.nx * inset, yIn);
        iR = grad.vertex(xR - s.nx * inset, yIn);
        oR = grad.vertex(xR + s.nx * outset, yOut, true);
    };

    Vertex prevOL, prevIL, prevIR, prevOR;
    sliceVerts(slices[0], prevOL, prevIL, prevIR, prevOR);

    if (!skipBaseAA)
        appendQuad(out, prevIL, prevIR, prevOL, prevOR);

    for (size_t i = 1; i < slices.size(); ++i) {
        Vertex curOL, curIL, curIR, curOR;
        sliceVerts(slices[i], curOL, curIL, curIR, curOR);

        appendQuad(out, prevIL, prevIR, curIL, curIR);
        appendQuad(out, prevOL, prevIL, curOL, curIL);
        appendQuad(out, prevIR, prevOR, curIR, curOR);

        prevOL = curOL;
        prevIL = curIL;
        prevIR = curIR;
        prevOR = curOR;
    }

    appendQuad(out, prevOL, prevOR, prevIL, prevIR);
}

void appendGroup(std::vector<Vertex>& out, const QVector<double>& values, const Gradient& grad, float xOffset,
    float groupWidth, float spacing, float rounding, float maxBarHeight, float baseline, bool mirrored, bool reverse,
    float aa) {
    const auto count = values.size();
    if (count == 0)
        return;

    const float slotWidth = groupWidth / static_cast<float>(count);
    const float barWidth = slotWidth - spacing;
    if (barWidth <= 0.0f)
        return;

    const double maxClamp = mirrored ? 1.25 : 1.6;
    for (qsizetype i = 0; i < count; ++i) {
        const qsizetype valueIndex = reverse ? (count - i - 1) : i;
        const float value = static_cast<float>(std::clamp(values[valueIndex], 0.0, maxClamp));
        const float barHeight = value * maxBarHeight;
        if (barHeight <= 0.0f)
            continue;

        const float x0 = static_cast<float>(i) * slotWidth + xOffset;
        const float x1 = x0 + barWidth;
        if (mirrored) {
            appendHalfBar(out, grad, x0, x1, baseline, baseline - barHeight, maxBarHeight, rounding, aa, true);
            appendHalfBar(out, grad, x0, x1, baseline, baseline + barHeight, maxBarHeight, rounding, aa, true);
        } else {
            appendHalfBar(out, grad, x0, x1, baseline, baseline - barHeight, maxBarHeight, rounding, aa, false);
        }
    }
}

} // namespace

VisualiserBars::VisualiserBars(QQuickItem* parent)
    : QQuickItem(parent) {
    setFlag(ItemHasContents, true);
}

void VisualiserBars::geometryChange(const QRectF& newGeometry, const QRectF& oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size())
        update();
}

void VisualiserBars::advance(qreal dt) {
    if (m_displayValues.isEmpty() || m_settled)
        return;

    // Underdamped spring per bar so values overshoot their target and bounce back.
    // dt is in seconds (from FrameAnimation.frameTime).
    const qreal omega = 12000.0 / std::max(m_animationDuration, 1); // rad/s
    const qreal zeta = 0.18;
    const qreal k = omega * omega;
    const qreal c = 2.0 * zeta * omega;

    if (m_velocities.size() != m_displayValues.size())
        m_velocities.resize(m_displayValues.size(), 0.0);

    // Substep so a long frame can't blow up the integration
    const int steps = std::max(1, static_cast<int>(std::ceil(dt / 0.008)));
    const qreal h = dt / steps;

    bool allSettled = true;

    for (qsizetype i = 0; i < m_displayValues.size(); ++i) {
        double x = m_displayValues[i];
        double v = m_velocities[i];

        for (int s = 0; s < steps; ++s) {
            v += (k * (m_targetValues[i] - x) - c * v) * h;
            x += v * h;
        }

        if (std::abs(m_targetValues[i] - x) > 0.001 || std::abs(v) > 0.01) {
            allSettled = false;
        } else {
            x = m_targetValues[i];
            v = 0.0;
        }

        m_displayValues[i] = std::max(x, 0.0);
        m_velocities[i] = m_displayValues[i] <= 0.0 && v < 0.0 ? 0.0 : v;
    }

    update();

    if (allSettled && !m_settled) {
        m_settled = true;
        emit settledChanged();
    }
}

QSGNode* VisualiserBars::updatePaintNode(QSGNode* oldNode, UpdatePaintNodeData* data) {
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
    const float w = static_cast<float>(width());
    const float h = static_cast<float>(height());
    if (!m_displayValues.isEmpty() && w > 0.0f && h > 0.0f) {
        const float maxBarHeight = h * 0.4f;
        const float baseline = m_mirrored ? h * 0.5f : h;
        const float dpr = window() ? static_cast<float>(window()->effectiveDevicePixelRatio()) : 1.0f;
        const float aa = 1.0f / std::max(1.0f, dpr);

        const Gradient grad{
            m_primaryColor.redF(),
            m_primaryColor.greenF(),
            m_primaryColor.blueF(),
            m_primaryColor.alphaF(),
            m_secondaryColor.redF(),
            m_secondaryColor.greenF(),
            m_secondaryColor.blueF(),
            m_secondaryColor.alphaF(),
            baseline,
            maxBarHeight > 0.0f ? 1.0f / maxBarHeight : 0.0f,
            m_mirrored,
        };

        const float spacing = static_cast<float>(m_spacing);
        const float rounding = static_cast<float>(m_rounding);

        if (m_singleRow) {
            appendGroup(verts, m_displayValues, grad, 0.0f, w, spacing, rounding, maxBarHeight, baseline, m_mirrored,
                false, aa);
        } else {
            const float sideWidth = w * (1.0f - static_cast<float>(m_centerGap)) * 0.5f;
            appendGroup(verts, m_displayValues, grad, 0.0f, sideWidth, spacing, rounding, maxBarHeight, baseline,
                m_mirrored, true, aa);
            appendGroup(verts, m_displayValues, grad, w - sideWidth, sideWidth, spacing, rounding, maxBarHeight,
                baseline, m_mirrored, false, aa);
        }
    }

    auto* const geom = node->geometry();
    geom->allocate(static_cast<int>(verts.size()));
    if (!verts.empty())
        std::memcpy(geom->vertexData(), verts.data(), verts.size() * sizeof(Vertex));
    node->markDirty(QSGNode::DirtyGeometry);
    return node;
}

QVector<double> VisualiserBars::values() const {
    return m_targetValues;
}

void VisualiserBars::setValues(const QVector<double>& values) {
    m_targetValues = values;

    if (m_displayValues.size() != values.size())
        m_displayValues.resize(values.size(), 0.0);

    if (m_settled) {
        m_settled = false;
        emit settledChanged();
    }

    emit valuesChanged();
}

bool VisualiserBars::settled() const {
    return m_settled;
}

bool VisualiserBars::mirrored() const {
    return m_mirrored;
}

void VisualiserBars::setMirrored(bool mirrored) {
    if (m_mirrored == mirrored)
        return;
    m_mirrored = mirrored;
    emit mirroredChanged();
    update();
}

bool VisualiserBars::singleRow() const {
    return m_singleRow;
}

void VisualiserBars::setSingleRow(bool singleRow) {
    if (m_singleRow == singleRow)
        return;
    m_singleRow = singleRow;
    emit singleRowChanged();
    update();
}

QColor VisualiserBars::primaryColor() const {
    return m_primaryColor;
}

void VisualiserBars::setPrimaryColor(const QColor& color) {
    if (m_primaryColor == color)
        return;

    m_primaryColor = color;
    emit primaryColorChanged();
    update();
}

QColor VisualiserBars::secondaryColor() const {
    return m_secondaryColor;
}

void VisualiserBars::setSecondaryColor(const QColor& color) {
    if (m_secondaryColor == color)
        return;

    m_secondaryColor = color;
    emit secondaryColorChanged();
    update();
}

qreal VisualiserBars::rounding() const {
    return m_rounding;
}

void VisualiserBars::setRounding(qreal rounding) {
    if (qFuzzyCompare(m_rounding + 1.0, rounding + 1.0))
        return;

    m_rounding = rounding;
    emit roundingChanged();
    update();
}

qreal VisualiserBars::spacing() const {
    return m_spacing;
}

void VisualiserBars::setSpacing(qreal spacing) {
    if (qFuzzyCompare(m_spacing + 1.0, spacing + 1.0))
        return;

    m_spacing = spacing;
    emit spacingChanged();
    update();
}

qreal VisualiserBars::centerGap() const {
    return m_centerGap;
}

void VisualiserBars::setCenterGap(qreal centerGap) {
    if (qFuzzyCompare(m_centerGap + 1.0, centerGap + 1.0))
        return;

    m_centerGap = centerGap;
    emit centerGapChanged();
    update();
}

int VisualiserBars::animationDuration() const {
    return m_animationDuration;
}

void VisualiserBars::setAnimationDuration(int duration) {
    if (m_animationDuration == duration)
        return;

    m_animationDuration = duration;
    emit animationDurationChanged();
}

} // namespace caelestia::shell::components
