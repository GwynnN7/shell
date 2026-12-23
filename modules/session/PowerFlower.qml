import QtQuick
import QtQuick.Shapes

// The badge the power button turns into. From caelestia-powermenu by DevMagician543.
Shape {
    id: root

    required property color colour

    // Preserve the original eight-lobed silhouette with smooth cubic curves.
    // Its outline is built once; scale and colour changes stay on the GPU.
    readonly property string outline: {
        const step = Math.PI / 16;
        function point(t) {
            const r = 24 + 3 * Math.cos(8 * t);
            const dr = -24 * Math.sin(8 * t);
            return {
                x: 27 + r * Math.cos(t),
                y: 27 + r * Math.sin(t),
                dx: dr * Math.cos(t) - r * Math.sin(t),
                dy: dr * Math.sin(t) + r * Math.cos(t)
            };
        }
        const path = ["M 54 27"];
        for (let i = 0; i < 32; ++i) {
            const a = point(i * step), b = point((i + 1) * step);
            path.push("C", a.x + a.dx * step / 3, a.y + a.dy * step / 3, b.x - b.dx * step / 3, b.y - b.dy * step / 3, b.x, b.y);
        }
        path.push("Z");
        return path.join(" ");
    }

    implicitWidth: 54
    implicitHeight: 54
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        fillColor: root.colour
        strokeWidth: 0
        strokeColor: "transparent"

        PathSvg {
            path: root.outline
        }
    }
}
