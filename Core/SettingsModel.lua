local _, addon = ...

-- The account-wide settings: their defaults, how each is validated, and the
-- one place they're read and changed. Values live in the saved data's
-- `settings` table. The Settings page draws its rows from DEFINITIONS, so a
-- later feature adds a setting by adding one entry here.
--
-- Kinds:
--   boolean   true or false
--   number    clamped to min..max and rounded to `step`
--   position  the window's saved spot ({ x, y } numbers) or nil for unset
--   table     a table some library keeps its own state in
-- Entries with a `section` and `label` are drawn on the Settings page.
-- Entries with `perCharacter` live in this character's settings instead
-- (characters[key].settings); every other setting is account-wide.
local SettingsModel = {
    SECTIONS = {
        { id = "kitCheck", label = "Kit check" },
        { id = "bags", label = "Bags" },
        { id = "window", label = "Window" },
    },
    DEFINITIONS = {
        {
            key = "buttonInRestedAreas", kind = "boolean", default = true, section = "kitCheck",
            label = "Button in rested areas", hint = "Cities and inns. It leaves when you do.",
        },
        {
            key = "openWhenShort", kind = "boolean", default = true, section = "kitCheck",
            label = "Open when something's short", hint = "Off: the button pulses red instead.",
        },
        {
            key = "soundOnAutoOpen", kind = "boolean", default = false, section = "kitCheck",
            label = "Sound when it opens by itself",
        },
        {
            key = "quotes", kind = "boolean", default = true, section = "kitCheck", perCharacter = true,
            label = "Quote when moving out", hint = "This character only.",
        },
        {
            key = "errands", kind = "boolean", default = true, section = "kitCheck",
            label = "Errands at the bank, merchant and mailbox", hint = "One-click buttons. The glow stays.",
        },
        {
            key = "bagOutlines", kind = "boolean", default = true, section = "bags",
            label = "Bag outlines", hint = "Blue ready, gold not enough, red for extra stacks.",
        },
        {
            key = "cornerMarkers", kind = "boolean", default = true, section = "bags",
            label = "Corner markers", hint = "+ need more, − too many, > move from the bank.",
        },
        {
            key = "minimapShown", kind = "boolean", default = true, section = "window",
            label = "Minimap button",
        },
        {
            key = "locked", kind = "boolean", default = false, section = "window",
            label = "Lock button and window",
        },
        -- Set by dragging the window's bottom-right corner, not on the page.
        { key = "windowScale", kind = "number", default = 1, min = 0.7, max = 1.5, step = 0.01 },
        -- Shared with the launcher button (#32): both sit on this spot.
        { key = "windowPosition", kind = "position" },
        -- LibDBIcon's own record of the minimap button's angle.
        { key = "minimapIcon", kind = "table" },
    },
}
addon.SettingsModel = SettingsModel

local byKey = {}
local index
for index = 1, #SettingsModel.DEFINITIONS do
    byKey[SettingsModel.DEFINITIONS[index].key] = SettingsModel.DEFINITIONS[index]
end

function SettingsModel.Definition(key)
    return byKey[key]
end

local function isFiniteNumber(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Rounded to the nearest `step`, then to six places so steps add up
-- exactly (0.7 + 0.1 is 0.8, not 0.7999...).
local function round(value, step)
    local stepped = math.floor(value / step + 0.5) * step
    return math.floor(stepped * 1e6 + 0.5) / 1e6
end

-- The value to store for `value`, or nil and why it can't be used.
local function normalize(definition, value)
    if definition.kind == "boolean" then
        if type(value) ~= "boolean" then
            return nil, definition.key .. " must be true or false"
        end
        return value
    elseif definition.kind == "number" then
        if not isFiniteNumber(value) then
            return nil, definition.key .. " must be a number"
        end
        local clamped = math.max(definition.min, math.min(definition.max, value))
        clamped = round(definition.min + round(clamped - definition.min, definition.step), 1e-6)
        -- Rounding can step past the top by a hair.
        return math.min(definition.max, clamped)
    elseif definition.kind == "position" then
        if value == nil then
            return false
        end
        if type(value) ~= "table" or not isFiniteNumber(value.x) or not isFiniteNumber(value.y) then
            return nil, definition.key .. " must have numeric x and y"
        end
        return { x = value.x, y = value.y }
    elseif definition.kind == "table" then
        if type(value) ~= "table" then
            return nil, definition.key .. " must be a table"
        end
        return value
    end
    return nil, "unknown kind"
end

local Model = {}
Model.__index = Model

-- `settings` is the saved data's settings table; `characterSettings` this
-- character's (optional). Missing or invalid values are reset to their
-- defaults straight away.
function SettingsModel.Create(settings, characterSettings)
    local model = setmetatable({ settings = settings, characterSettings = characterSettings or {}, listeners = {} },
        Model)
    model:Repair()
    return model
end

function Model:Store(definition)
    if definition ~= nil and definition.perCharacter then
        return self.characterSettings
    end
    return self.settings
end

function Model:Repair()
    local definitionIndex
    for definitionIndex = 1, #SettingsModel.DEFINITIONS do
        local definition = SettingsModel.DEFINITIONS[definitionIndex]
        local store = self:Store(definition)
        local stored = store[definition.key]
        local value = normalize(definition, stored)
        if definition.kind == "position" then
            store[definition.key] = value or nil
        elseif value == nil then
            if definition.kind == "table" then
                store[definition.key] = {}
            else
                store[definition.key] = definition.default
            end
        else
            store[definition.key] = value
        end
    end
end

function Model:Get(key)
    return self:Store(byKey[key])[key]
end

-- Stores a valid value (clamped where the kind allows) and tells listeners.
-- Returns true, or nil and a reason.
function Model:Set(key, value)
    local definition = byKey[key]
    if definition == nil then
        return nil, "unknown setting " .. tostring(key)
    end
    local normalized, problem = normalize(definition, value)
    if normalized == nil then
        return nil, problem
    end
    if definition.kind == "position" then
        normalized = normalized or nil
    end
    self:Store(definition)[key] = normalized
    local listenerIndex
    for listenerIndex = 1, #self.listeners do
        pcall(self.listeners[listenerIndex], key, normalized)
    end
    return true
end

-- listener(key, value) runs after every successful Set.
function Model:OnChange(listener)
    table.insert(self.listeners, listener)
end

-- The settings drawn on the Settings page, grouped by section in order:
-- { { id, label, entries = { definition, ... } }, ... }.
function SettingsModel.Sections()
    local sections = {}
    local sectionIndex, definitionIndex
    for sectionIndex = 1, #SettingsModel.SECTIONS do
        local section = SettingsModel.SECTIONS[sectionIndex]
        local entries = {}
        for definitionIndex = 1, #SettingsModel.DEFINITIONS do
            local definition = SettingsModel.DEFINITIONS[definitionIndex]
            if definition.section == section.id then
                table.insert(entries, definition)
            end
        end
        table.insert(sections, { id = section.id, label = section.label, entries = entries })
    end
    return sections
end
