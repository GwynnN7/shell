.pragma library

// The session menu's dial, as angles. They are measured counterclockwise from the right-hand side of
// the dial, for a dial in the bottom left corner; the others are mirrored to it before they get here.
// From caelestia-powermenu by DevMagician543.

// NOTE(fork): where each of count actions goes, evenly spaced over the quarter circle. The first is
// the top one, whichever way up the dial is
function anglesFor(count, upsideDown) {
    if (count <= 0)
        return [];
    if (count === 1)
        return [42];
    var from = count > 4 ? 82 : 75;
    var to = count > 4 ? 8 : 9;
    var angles = [];
    for (var i = 0; i < count; ++i)
        angles.push(from + (to - from) * i / (count - 1));
    return upsideDown ? angles.reverse() : angles;
}

function angleAt(x, y) {
    return Math.atan2(-y, x) * 180 / Math.PI;
}

// The action nearest to a point, relative to the dial's centre, or -1 in the middle or off the dial
function selectionAt(actions, x, y, scale) {
    if (Math.sqrt(x * x + y * y) / scale < 64)
        return -1;
    var angle = angleAt(x, y);
    if (angle < 0 || angle > 90)
        return -1;
    var nearest = -1;
    var distance = Infinity;
    for (var i = 0; i < actions.length; ++i) {
        if (Math.abs(angle - actions[i].angle) < distance) {
            nearest = i;
            distance = Math.abs(angle - actions[i].angle);
        }
    }
    return nearest;
}
