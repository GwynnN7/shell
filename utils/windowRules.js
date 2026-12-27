.pragma library

// Window rules picked per app on the Window rules page, kept as one managed block in the user's
// hypr-user.lua. Each rule is its choices as JSON in a comment, which is what is read back, and
// the hl.window_rule calls made from them, which are what Hyprland runs. Pure functions on text,
// so they can be checked without a running shell.

const blockStart = "-- >>> caelestia window rules";
const blockEnd = "-- <<< caelestia window rules";
const rulePrefix = "-- rule: ";

// How far a window put against an edge stays from it, clear of the bar, as a part of the screen
const margin = 0.04;

// Every choice a rule can make, at the value that leaves it to the Hyprland config
function defaults() {
    return {
        id: "",
        name: "",
        class: "",
        title: "",
        enabled: true,
        // "", "float", "tile", "maximize" or "fullscreen"
        layout: "",
        // Percentages of the screen, only for a floating window
        sized: false,
        width: 50,
        height: 60,
        // "", "center", "custom", or an edge or corner from `places`
        position: "",
        x: 10,
        y: 10,
        // "", a workspace number, or "special:<name>"
        workspace: "",
        silent: false,
        monitor: "",
        pin: false,
        noFocus: false,
        // "", "focus", "fullscreen" or "always"
        awake: "",
        noShare: false,
        // Percent, with -1 for the usual opacity
        opacity: -1,
        noBlur: false,
        noShadow: false,
        noAnim: false,
        square: false
    };
}

// The parts of the free space to the left of and above a window at each place
const places = {
    "top-left": [0, 0],
    "top": [0.5, 0],
    "top-right": [1, 0],
    "left": [0, 0.5],
    "right": [1, 0.5],
    "bottom-left": [0, 1],
    "bottom": [0.5, 1],
    "bottom-right": [1, 1]
};

function luaString(value) {
    return '"' + String(value).replace(/[\x00-\x1f\\"\x7f]/g, c => "\\" + c.charCodeAt(0).toString().padStart(3, "0")) + '"';
}

// Literal text as a pattern, * standing for anything. Hyprland matches the whole of a class or
// title, and apps are not consistent about capitals, so neither is this
function pattern(text, anywhere) {
    const body = text.trim().split("*").map(part => part.replace(/[\\^$.|?+()[\]{}]/g, "\\$&")).join(".*");
    return anywhere ? `(?i).*(${body}).*` : `(?i)(${body})`;
}

// A percentage as a factor, without the tail floating point leaves on it
function factor(percent) {
    return String(Math.round(Number(percent) * 10) / 1000);
}

function axis(part, screen, window) {
    if (part === 0)
        return `(${screen}*${margin})`;
    if (part === 1)
        return `(${screen}*${1 - margin}-${window})`;
    return `((${screen}-${window})/2)`;
}

// Whether a rule names any window at all. One that doesn't would match every window there is
function matches(rule) {
    return /[^*\s]/.test(rule.class) || /[^*\s]/.test(rule.title);
}

// What a rule does, as [field, Lua value] pairs
function effects(rule) {
    const out = [];
    const floating = rule.layout === "float";

    if (rule.layout)
        out.push([rule.layout, "true"]);
    if (floating && rule.sized)
        out.push(["size", luaString(`(monitor_w*${factor(rule.width)}) (monitor_h*${factor(rule.height)})`)]);
    if (floating && rule.position === "center")
        out.push(["center", "true"]);
    else if (floating && rule.position === "custom")
        out.push(["move", luaString(`(monitor_w*${factor(rule.x)}) (monitor_h*${factor(rule.y)})`)]);
    else if (floating && places[rule.position])
        out.push(["move", luaString(`${axis(places[rule.position][0], "monitor_w", "window_w")} ${axis(places[rule.position][1], "monitor_h", "window_h")}`)]);
    if (floating && rule.pin)
        out.push(["pin", "true"]);

    if (rule.monitor)
        out.push(["monitor", luaString(rule.monitor)]);
    if (rule.workspace)
        out.push(["workspace", luaString(rule.workspace + (rule.silent ? " silent" : ""))]);
    if (rule.noFocus)
        out.push(["no_initial_focus", "true"]);

    if (rule.awake)
        out.push(["idle_inhibit", luaString(rule.awake)]);
    if (rule.noShare)
        out.push(["no_screen_share", "true"]);

    if (rule.opacity >= 0)
        out.push(["opacity", luaString(`${factor(rule.opacity)} override`)]);
    if (rule.noBlur)
        out.push(["no_blur", "true"]);
    if (rule.noShadow)
        out.push(["no_shadow", "true"]);
    if (rule.noAnim)
        out.push(["no_anim", "true"]);
    if (rule.square)
        out.push(["rounding", "0"]);
    return out;
}

// The Lua for one rule, or "" when there is nothing for Hyprland to do. The windows are given a tag
// and the tag is given the effects, rather than both in one rule: Hyprland goes over the rules that
// match a tag again once the window has it, so the dots' own (rules.lua does it all with tags) would
// otherwise win over one that names the app, however late it comes
function toLua(rule) {
    const does = effects(rule);
    if (!rule.enabled || !matches(rule) || does.length === 0)
        return "";

    const match = [];
    if (/[^*\s]/.test(rule.class))
        match.push(`class = ${luaString(pattern(rule.class, false))}`);
    if (/[^*\s]/.test(rule.title))
        match.push(`title = ${luaString(pattern(rule.title, true))}`);
    const tag = `caelestia-app-${rule.id}`;
    return [
        `hl.window_rule({ match = { ${match.join(", ")} }, tag = ${luaString(`+${tag}`)} })`,
        `hl.window_rule({ match = { tag = ${luaString(tag)} }, ${does.map(([k, v]) => `${k} = ${v}`).join(", ")} })`
    ].join("\n");
}

// The rules in a config file, each filled out with the defaults for what it doesn't say
function parse(text) {
    const start = text.indexOf(blockStart);
    const end = text.indexOf(blockEnd, start);
    if (start < 0 || end < 0)
        return [];

    const rules = [];
    for (const line of text.slice(start, end).split("\n")) {
        if (!line.startsWith(rulePrefix))
            continue;
        try {
            const rule = Object.assign(defaults(), JSON.parse(line.slice(rulePrefix.length)));
            if (rule.id)
                rules.push(rule);
        } catch (e) {
            // Edited by hand into something unreadable: the other rules are still good
        }
    }
    return rules;
}

// Only what differs from the defaults, so a rule reads as what was chosen
function trimmed(rule) {
    const base = defaults();
    const out = {};
    for (const key in base)
        if (rule[key] !== base[key])
            out[key] = rule[key];
    return out;
}

function block(rules) {
    // Hyprland lets the later rule win. One for a particular window of an app goes after the ones
    // for the whole app, whichever was made first
    const ordered = [...rules.filter(r => !r.title), ...rules.filter(r => r.title)];
    const lines = [blockStart];
    for (const rule of ordered) {
        lines.push(rulePrefix + JSON.stringify(trimmed(rule)));
        const lua = toLua(rule);
        if (lua)
            lines.push(lua);
    }
    lines.push(blockEnd);
    return lines.join("\n") + "\n";
}

// The config file with these rules in it, everything outside the block left as it was
function withRules(text, rules) {
    const start = text.indexOf(blockStart);
    const end = text.indexOf(blockEnd, start);
    let body = text;
    if (start >= 0 && end >= 0)
        body = text.slice(0, start).replace(/\n+$/, "\n") + text.slice(end + blockEnd.length).replace(/^\n/, "");
    if (rules.length === 0)
        return body;
    body = body.replace(/\s+$/, "");
    return `${body}${body ? "\n\n" : ""}${block(rules)}`;
}

function nextId(rules) {
    return String(rules.reduce((max, r) => Math.max(max, Number(r.id) || 0), 0) + 1);
}

// Where a window is, as percentages of the screen it is on
function placement(at, size, screen) {
    const percent = (value, of) => Math.max(0, Math.min(100, Math.round(value / of * 1000) / 10));
    return {
        width: percent(size[0], screen.width),
        height: percent(size[1], screen.height),
        x: percent(at[0] - screen.x, screen.width),
        y: percent(at[1] - screen.y, screen.height)
    };
}
