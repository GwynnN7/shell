-- Reports the window rules in the Hyprland config's rules.lua, for services/WindowRules.qml, which
-- has Hyprland run this through `hyprctl eval`. Hyprland has no request that lists them, and reading
-- the file as text would miss anything it works out (tags in loops, values out of variables.lua). So
-- it is run again here with a stand-in for `hl` that notes each rule down and applies nothing.
--
-- An eval only answers with "ok" or with the error it ended in, so the rules are sent as an error

local rules = {}

local function encode(value)
    if type(value) == "table" then
        local parts = {}
        if #value > 0 then
            for _, v in ipairs(value) do
                parts[#parts + 1] = encode(v)
            end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        for k, v in pairs(value) do
            parts[#parts + 1] = encode(tostring(k)) .. ":" .. encode(v)
        end
        return "{" .. table.concat(parts, ",") .. "}"
    elseif type(value) == "boolean" or math.type(value) == "integer" then
        return tostring(value)
    elseif type(value) == "number" then
        return string.format("%.14g", value)
    end
    return '"' .. tostring(value):gsub('[%c\\"]', function(c)
        return string.format("\\u%04x", c:byte())
    end) .. '"'
end

-- Stands in for anything else the file asks of hl, and for the handles it hands back
local nothing = setmetatable({}, {
    __index = function(self) return self end,
    __call = function(self) return self end,
})

local hl = setmetatable({
    window_rule = function(rule)
        rules[#rules + 1] = encode(rule)
        return nothing
    end,
}, { __index = nothing })

local path = package.searchpath("hyprland.rules", package.path)
if path then
    local chunk, err = loadfile(path, "t", setmetatable({ hl = hl }, { __index = _G }))
    if not chunk then error(err, 0) end
    chunk()
end

error("caelestia-rules:[" .. table.concat(rules, ",") .. "]", 0)
