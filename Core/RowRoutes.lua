local _, addon = ...

-- A list row's source (where the item comes from) and leave-behind action
-- (what to do with any extra: shown to the player as its "Disposition"). Both live on the row, so a shared list shares
-- them and Make a copy copies them (the fields are flat, so a shallow copy
-- is a full one):
--
--   source                 "vendor" | "ah" | "gather" | "craft", or nil
--   sourceCharacter        the crafting character's key (Craft only)
--   sourceCharacterName    their name when it was picked, kept for a
--                          character EDC has since forgotten
--   action                 "bank" | "mail" | "vendor" | "ah" | "craft" |
--                          "destroy", or nil (= Bank)
--   actionCharacter        the recipient's key (Mail only)
--   actionCharacterName    their name when it was picked
--
-- Only Carry rows have a source. Rows from older saves have neither field
-- and behave as no source and Bank.
local RowRoutes = {
    SOURCES = { "vendor", "ah", "gather", "craft" },
    ACTIONS = { "bank", "mail", "vendor", "ah", "craft", "destroy" },
    SOURCE_NAMES = { vendor = "Vendor", ah = "AH", gather = "Gather", craft = "Craft" },
    ACTION_NAMES = { bank = "Bank", mail = "Mail", vendor = "Vendor", ah = "AH", craft = "Craft",
        destroy = "Destroy" },
    -- The dim editor tag for an action ("Sell" reads better than "Vendor"
    -- for what happens to an extra).
    ACTION_TAGS = { vendor = "Sell", ah = "AH", craft = "Craft", destroy = "Destroy" },
    FORGOTTEN = "(forgotten)",
    -- What the editor tags and row menus call the two: where an item comes
    -- from, and how its extras are disposed of (the "action" in saved data).
    SOURCE_TAG = "Source: ",
    DISPOSITION_TAG = "Disposition: ",
    SOURCE_MENU = "Set Source Location",
    DISPOSITION_MENU = "Set Disposition",
    DEFAULT_ACTION = "bank",
}
addon.RowRoutes = RowRoutes

local function isOneOf(value, choices)
    local index
    for index = 1, #choices do
        if choices[index] == value then
            return true
        end
    end
    return false
end

local function validKey(key)
    return type(key) == "string" and key ~= ""
end

local function validName(name)
    return type(name) == "string" and name ~= "" and name or nil
end

function RowRoutes.IsSource(kind)
    return isOneOf(kind, RowRoutes.SOURCES)
end

function RowRoutes.IsAction(kind)
    return isOneOf(kind, RowRoutes.ACTIONS)
end

-- The row's stored source: kind, character key and name (Craft only), or
-- nil. Limit rows never have one.
function RowRoutes.Source(entry)
    if type(entry) ~= "table" or entry.mode == "limit" or not RowRoutes.IsSource(entry.source) then
        return nil
    end
    if entry.source == "craft" then
        return "craft", entry.sourceCharacter, entry.sourceCharacterName
    end
    return entry.source
end

-- The row's stored action: kind, character key and name (Mail only). No
-- action reads as Bank.
function RowRoutes.Action(entry)
    if type(entry) ~= "table" or not RowRoutes.IsAction(entry.action) then
        return RowRoutes.DEFAULT_ACTION
    end
    if entry.action == "mail" then
        return "mail", entry.actionCharacter, entry.actionCharacterName
    end
    return entry.action
end

-- Sets the row's source: kind nil clears it. Craft needs a character key
-- (and takes the name to show if that character is forgotten later).
-- Returns true, or nil and why.
function RowRoutes.SetSource(entry, kind, characterKey, characterName)
    if entry.mode == "limit" then
        return nil, "limit rows have no source"
    end
    if kind == nil then
        entry.source, entry.sourceCharacter, entry.sourceCharacterName = nil, nil, nil
        return true
    end
    if not RowRoutes.IsSource(kind) then
        return nil, "invalid source"
    end
    if kind == "craft" then
        if not validKey(characterKey) then
            return nil, "no character"
        end
        entry.source, entry.sourceCharacter, entry.sourceCharacterName = kind, characterKey, validName(characterName)
    else
        entry.source, entry.sourceCharacter, entry.sourceCharacterName = kind, nil, nil
    end
    return true
end

-- Sets the row's action: kind nil clears it (back to Bank). Mail needs a
-- character key. Returns true, or nil and why.
function RowRoutes.SetAction(entry, kind, characterKey, characterName)
    if kind == nil then
        entry.action, entry.actionCharacter, entry.actionCharacterName = nil, nil, nil
        return true
    end
    if not RowRoutes.IsAction(kind) then
        return nil, "invalid action"
    end
    if kind == "mail" then
        if not validKey(characterKey) then
            return nil, "no character"
        end
        entry.action, entry.actionCharacter, entry.actionCharacterName = kind, characterKey, validName(characterName)
    else
        entry.action, entry.actionCharacter, entry.actionCharacterName = kind, nil, nil
    end
    return true
end

-- Drops source and action fields that make no sense (Persistence's repair):
-- an unknown kind, or Craft and Mail without a character key. Never adds
-- anything, so older rows stay on the defaults.
function RowRoutes.Repair(entry)
    if entry.source ~= nil then
        if not RowRoutes.IsSource(entry.source) or (entry.source == "craft" and not validKey(entry.sourceCharacter)) then
            entry.source = nil
        end
    end
    if entry.source ~= "craft" then
        entry.sourceCharacter, entry.sourceCharacterName = nil, nil
    elseif validName(entry.sourceCharacterName) == nil then
        entry.sourceCharacterName = nil
    end
    if entry.action ~= nil then
        if not RowRoutes.IsAction(entry.action) or (entry.action == "mail" and not validKey(entry.actionCharacter)) then
            entry.action = nil
        end
    end
    if entry.action ~= "mail" then
        entry.actionCharacter, entry.actionCharacterName = nil, nil
    elseif validName(entry.actionCharacterName) == nil then
        entry.actionCharacterName = nil
    end
    return entry
end

-- How a character is shown: by its current name when EDC knows it, else
-- by the name kept on the row (or its key), flagged forgotten.
local function characterLabel(key, keptName, names)
    local known = names ~= nil and names[key] or nil
    if known ~= nil then
        return known, false
    end
    return keptName or key, true
end

-- What a row means for character `currentKey`, with `names` mapping every
-- character EDC knows (key -> name). Returns:
--   source            the kind that applies: "craft" only when this
--                     character crafts it, "craftedOn" when another does,
--                     or nil (no source, or a forgotten character)
--   sourceCharacter   the crafting character's key (craft and craftedOn)
--   sourceName        their name
--   sourceForgotten   true when the row names a forgotten character
--   action            the kind that applies: Mail to this character, or to
--                     a forgotten one, acts as "bank"
--   actionCharacter   the recipient's key (mail)
--   actionName        their name
--   actionForgotten   true when the row names a forgotten character
function RowRoutes.Resolve(entry, currentKey, names)
    local routes = {}
    local source, sourceKey, sourceKept = RowRoutes.Source(entry)
    if source == "craft" then
        local name, forgotten = characterLabel(sourceKey, sourceKept, names)
        routes.sourceCharacter, routes.sourceName = sourceKey, name
        if forgotten then
            routes.sourceForgotten = true
        elseif sourceKey == currentKey then
            routes.source = "craft"
        else
            routes.source = "craftedOn"
        end
    else
        routes.source = source
    end
    local action, actionKey, actionKept = RowRoutes.Action(entry)
    if action == "mail" then
        local name, forgotten = characterLabel(actionKey, actionKept, names)
        routes.actionCharacter, routes.actionName = actionKey, name
        if forgotten then
            routes.actionForgotten = true
            routes.action = RowRoutes.DEFAULT_ACTION
        elseif actionKey == currentKey then
            routes.action = RowRoutes.DEFAULT_ACTION
        else
            routes.action = "mail"
        end
    else
        routes.action = action
    end
    return routes
end

-- The dim tag shown after a row's name in the editor and the Library view,
-- or nil when the row is on the defaults (no source, Bank): "Source: Craft
-- on Thrall · Disposition: Mail to Brin". Craft on this character reads
-- "Source: Craft"; a forgotten character adds "(forgotten)". Returns the
-- text, and true when it names a forgotten character.
function RowRoutes.Tag(entry, currentKey, names)
    local parts = {}
    local forgotten = false
    local source, sourceKey, sourceKept = RowRoutes.Source(entry)
    if source == "craft" then
        local name, gone = characterLabel(sourceKey, sourceKept, names)
        if gone then
            forgotten = true
            table.insert(parts, RowRoutes.SOURCE_TAG .. "Craft on " .. name .. " " .. RowRoutes.FORGOTTEN)
        elseif sourceKey == currentKey then
            table.insert(parts, RowRoutes.SOURCE_TAG .. RowRoutes.SOURCE_NAMES.craft)
        else
            table.insert(parts, RowRoutes.SOURCE_TAG .. "Craft on " .. name)
        end
    elseif source ~= nil then
        table.insert(parts, RowRoutes.SOURCE_TAG .. RowRoutes.SOURCE_NAMES[source])
    end
    local action, actionKey, actionKept = RowRoutes.Action(entry)
    if action == "mail" then
        local name, gone = characterLabel(actionKey, actionKept, names)
        if gone then
            forgotten = true
            table.insert(parts, RowRoutes.DISPOSITION_TAG .. "Mail to " .. name .. " " .. RowRoutes.FORGOTTEN)
        else
            table.insert(parts, RowRoutes.DISPOSITION_TAG .. "Mail to " .. name)
        end
    elseif RowRoutes.ACTION_TAGS[action] ~= nil then
        table.insert(parts, RowRoutes.DISPOSITION_TAG .. RowRoutes.ACTION_TAGS[action])
    end
    if #parts == 0 then
        return nil
    end
    return table.concat(parts, " · "), forgotten
end

-- The characters a picker lists ("Craft on ›", "Mail to ›"): this one
-- first, then every other one alphabetically by name. `characters` is
-- { { key, name }, ... }. Returns { { key, name, current }, ... }.
function RowRoutes.PickerCharacters(characters, currentKey)
    local current
    local others = {}
    local index
    for index = 1, #(characters or {}) do
        local character = characters[index]
        if character.key == currentKey then
            current = { key = character.key, name = character.name, current = true }
        elseif validKey(character.key) then
            table.insert(others, { key = character.key, name = character.name or character.key })
        end
    end
    table.sort(others, function(a, b)
        local left, right = string.lower(a.name), string.lower(b.name)
        if left ~= right then
            return left < right
        end
        return a.key < b.key
    end)
    if current ~= nil then
        table.insert(others, 1, current)
    end
    return others
end

-- The place group a Kit check row sits under, from Resolve's result:
-- key, label and rank (groups go by rank, then label). Still need groups by
-- where to get it: "Bank" when this character's own bank covers it
-- (`covered`), then Vendor, AH, Craft, "Crafted on <name>", Gather and
-- "No source". Leave behind groups by disposition: Bank, "Mail to <name>",
-- Sell, AH, Craft, Destroy.
function RowRoutes.NeedGroup(routes, covered)
    if covered then
        return "bank", "Bank", 1
    end
    if routes.source == "craftedOn" then
        return "craftedOn:" .. tostring(routes.sourceCharacter), "Crafted on " .. tostring(routes.sourceName), 5
    end
    local ranks = { vendor = 2, ah = 3, craft = 4, gather = 6 }
    if routes.source ~= nil and ranks[routes.source] ~= nil then
        return routes.source, RowRoutes.SOURCE_NAMES[routes.source], ranks[routes.source]
    end
    return "none", "No source", 9
end

function RowRoutes.LeaveGroup(routes)
    if routes.action == "mail" then
        return "mail:" .. tostring(routes.actionCharacter), "Mail to " .. tostring(routes.actionName), 2
    end
    local ranks = { vendor = 3, ah = 4, craft = 5, destroy = 6 }
    if ranks[routes.action] ~= nil then
        return routes.action, RowRoutes.ACTION_TAGS[routes.action], ranks[routes.action]
    end
    return "bank", RowRoutes.ACTION_NAMES.bank, 1
end

-- `items` split into place groups: { { key, label, items }, ... } by rank,
-- then label; items keep their order. groupOf(item) -> key, label, rank.
function RowRoutes.Groups(items, groupOf)
    local byKey, groups = {}, {}
    local index
    for index = 1, #(items or {}) do
        local key, label, rank = groupOf(items[index])
        local group = byKey[key]
        if group == nil then
            group = { key = key, label = label, rank = rank or 9, items = {} }
            byKey[key] = group
            table.insert(groups, group)
        end
        table.insert(group.items, items[index])
    end
    table.sort(groups, function(a, b)
        if a.rank ~= b.rank then
            return a.rank < b.rank
        end
        if a.label ~= b.label then
            return a.label < b.label
        end
        return a.key < b.key
    end)
    return groups
end

-- What a Still need row says about where to get the item, from Resolve's
-- result: "Vendor", "AH", "Gather", "Craft", "Crafted on Thrall", or nil.
function RowRoutes.SourceLabel(routes)
    if routes.source == "craftedOn" then
        return "Crafted on " .. tostring(routes.sourceName)
    end
    if routes.source ~= nil then
        return RowRoutes.SOURCE_NAMES[routes.source]
    end
    return nil
end

-- What a Leave behind row says to do with the extra, from Resolve's
-- result: "Bank", "Mail to Thrall", "Sell", "AH", "Craft" or "Destroy".
function RowRoutes.ActionLabel(routes)
    if routes.action == "mail" then
        return "Mail to " .. tostring(routes.actionName)
    end
    return RowRoutes.ACTION_TAGS[routes.action] or RowRoutes.ACTION_NAMES[routes.action]
        or RowRoutes.ACTION_NAMES.bank
end
