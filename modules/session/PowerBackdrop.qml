pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes

// The session menu's panel: the whole screen but for the bar, with a bite out of the corner the dial
// is in. From caelestia-powermenu by DevMagician543.
// NOTE(fork): drawn for a dial at the bottom left, and mirrored to its own corner by whoever uses it.
// The bar is on the left of it, or along the bottom with horizontalBar
Item {
    id: root

    required property color panelColour
    required property color panelEdgeColour
    // Around the panel: the bar, the screen's edges and the dial's corner. Only drawn if it is set
    property color frameColour: "transparent"
    required property color outlineColour
    required property color glowColour
    required property real unit
    required property real centerX
    required property real centerY
    required property real railWidth
    property bool horizontalBar: false
    property real cornerReveal: 1
    readonly property real cornerRadius: 263 * cornerReveal

    // Keep the original silhouette, but update a small vector path rather than
    // rasterizing and uploading a full-screen gradient texture on every frame.
    // Worked out as distances from the bar's edge (across) and from the dial's end of it (along), so the
    // one outline does for a bar on either axis
    readonly property string outline: {
        const across = (horizontalBar ? height : width) / unit;
        const along = (horizontalBar ? width : height) / unit;
        const cu = horizontalBar ? height / unit - centerY / unit : centerX / unit;
        const cv = horizontalBar ? centerX / unit : height / unit - centerY / unit;
        const at = (u, v) => horizontalBar ? `${v} ${across - u}` : `${u} ${along - v}`;

        const rail = railWidth / unit, r = cornerRadius;
        const path = ["M", at(rail + 25, along - 8), "L", at(across - 36, along - 8), "Q", at(across - 10, along - 8), at(across - 10, along - 34), "L", at(across - 10, 34), "Q", at(across - 10, 10), at(across - 34, 10)];
        if (r > rail - cu) {
            const rounding = Math.min(24, (r - (rail - cu)) / 4);
            const u = rail + rounding * 2 / 3;
            const v = cv + Math.sqrt(r * r - (u - cu) * (u - cu));
            path.push("L", at(cu + r + 20, 10), "Q", at(cu + r, 10), at(cu + r, cv), "A", r, r, 0, 0, horizontalBar ? 1 : 0, at(u, v), "Q", at(rail, v), at(rail, v + rounding));
        } else {
            path.push("L", at(rail + 24, 10), "Q", at(rail, 10), at(rail, 34));
        }
        path.push("L", at(rail, along - 34), "Q", at(rail, along - 8), at(rail + 25, along - 8), "Z");
        return path.join(" ");
    }

    Shape {
        width: root.width / root.unit
        height: root.height / root.unit
        scale: root.unit
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer

        // Everything but the panel, which is a hole in it
        ShapePath {
            strokeWidth: -1
            fillColor: root.frameColour
            fillRule: ShapePath.OddEvenFill

            PathSvg {
                path: `M 0 0 H ${root.width / root.unit} V ${root.height / root.unit} H 0 Z ${root.outline}`
            }
        }

        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: root.width / root.unit * 0.46
                centerY: root.height / root.unit * 0.58
                centerRadius: root.width / root.unit * 0.72
                focalX: centerX
                focalY: centerY
                focalRadius: 100

                GradientStop {
                    position: 0
                    color: root.panelColour
                }

                GradientStop {
                    position: 1
                    color: root.panelEdgeColour
                }
            }

            PathSvg {
                path: root.outline
            }
        }

        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: root.centerX / root.unit
                centerY: root.centerY / root.unit
                centerRadius: 700
                focalX: centerX
                focalY: centerY
                focalRadius: Math.max(0, root.cornerRadius - 33)

                GradientStop {
                    position: 0
                    color: Qt.alpha(root.glowColour, 0.45)
                }

                GradientStop {
                    position: 0.15
                    color: Qt.alpha(root.glowColour, 0.27)
                }

                GradientStop {
                    position: 0.55
                    color: Qt.alpha(root.glowColour, 0.12)
                }

                GradientStop {
                    position: 1
                    color: "transparent"
                }
            }

            PathSvg {
                path: root.outline
            }
        }

        ShapePath {
            fillColor: "transparent"
            strokeWidth: 2
            strokeColor: Qt.alpha(root.outlineColour, 0.3)

            PathSvg {
                path: root.outline
            }
        }
    }
}
