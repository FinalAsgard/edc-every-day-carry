local _, addon = ...

-- The kinds, names, labels, groups and tags of an item's source (where it
-- comes from) and leave-behind action (what to do with any extra: shown to
-- the player as its "Disposition"). The choices themselves belong to each
-- character (CharacterRoutes); everything here works on a
-- CharacterRoutes.Resolve result:
--
--   source   "vendor" | "ah" | "gather" | "craft" (Craft (self)) |
--            "craftedOn" (Craft on another character), "from" (From
--            another character's bank), or nil
--   action   "bank" | "mail" | "vendor" | "ah" | "craft" | "destroy"
local RowRoutes = {
    SOURCES = { "vendor", "ah", "gather", "craft", "from" },
    ACTIONS = { "bank", "mail", "vendor", "ah", "craft", "destroy" },
    SOURCE_NAMES = { vendor = "Vendor", ah = "AH", gather = "Gather", craft = "Craft", from = "From" },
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
    -- A stored item's surplus the bank can't take, with no disposition set.
    -- A Craft the bank can't round up for: nothing is crafted.
    CRAFT_UNCOVERED = "Storage is covered, not enough to craft",
    UNDECIDED_LABEL = "No disposition",
    UNDECIDED_TIP = "The bank already has its storage amount. Choose what happens to the rest.",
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

function RowRoutes.IsSource(kind)
    return isOneOf(kind, RowRoutes.SOURCES)
end

function RowRoutes.IsAction(kind)
    return isOneOf(kind, RowRoutes.ACTIONS)
end

-- The dim tag shown after an item's name in the editor, from
-- CharacterRoutes.Resolve's result, or nil on the defaults (no source,
-- Bank): "Source: Craft on Thrall · Disposition: Mail to Brin". Craft
-- (self) reads "Source: Craft"; a forgotten character adds "(forgotten)".
-- Returns the text, and true when it names a forgotten character.
function RowRoutes.Tag(routes)
    local parts, forgotten = RowRoutes.TagParts(routes)
    if #parts == 0 then
        return nil
    end
    return table.concat(parts, " · "), forgotten
end

-- The same tag for a card: Source on one line, Disposition on the next
-- ("Source: Vendor\nDisposition: Mail to Brin"), or nil on the defaults.
function RowRoutes.TagBlock(routes)
    local parts, forgotten = RowRoutes.TagParts(routes)
    if #parts == 0 then
        return nil
    end
    return table.concat(parts, "\n"), forgotten
end

-- The tag's parts: { "Source: ...", "Disposition: ..." } (either may be
-- missing), and true when one names a forgotten character.
function RowRoutes.TagParts(routes)
    local parts = {}
    local forgotten = false
    routes = routes or {}
    if routes.sourceForgotten then
        forgotten = true
        table.insert(parts, RowRoutes.SOURCE_TAG .. (routes.sourceKind == "from" and "From " or "Craft on ")
            .. tostring(routes.sourceName) .. " " .. RowRoutes.FORGOTTEN)
    elseif routes.source == "from" then
        table.insert(parts, RowRoutes.SOURCE_TAG .. "From " .. tostring(routes.sourceName))
    elseif routes.source == "craftedOn" then
        table.insert(parts, RowRoutes.SOURCE_TAG .. "Craft on " .. tostring(routes.sourceName))
    elseif routes.source ~= nil and RowRoutes.SOURCE_NAMES[routes.source] ~= nil then
        table.insert(parts, RowRoutes.SOURCE_TAG .. RowRoutes.SOURCE_NAMES[routes.source])
    end
    if routes.actionCharacter ~= nil then
        -- Mail, including Mail to this character (which acts as Bank).
        local text = RowRoutes.DISPOSITION_TAG .. "Mail to " .. tostring(routes.actionName)
        if routes.actionForgotten then
            forgotten = true
            text = text .. " " .. RowRoutes.FORGOTTEN
        end
        table.insert(parts, text)
    elseif RowRoutes.ACTION_TAGS[routes.action] ~= nil then
        table.insert(parts, RowRoutes.DISPOSITION_TAG .. RowRoutes.ACTION_TAGS[routes.action])
    end
    return parts, forgotten
end

-- The characters a picker lists ("Craft on ›", "Mail to ›"): this one
-- first, then every other one alphabetically by name ("From ›" leaves this
-- one out). `characters` is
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

-- The group a Still need row sits under when letters on their way cover all
-- of it: before Bank, since there is nothing to fetch or buy.
RowRoutes.MAIL_GROUP, RowRoutes.MAIL_LABEL, RowRoutes.MAIL_RANK = "mail", "In the mail", 0.5

-- The place group a Kit check row sits under, from Resolve's result:
-- key, label and rank (groups go by rank, then label). Still need groups by
-- where to get it: "Bank" when this character's own bank covers it
-- (`covered`), then Vendor, AH, Craft, "Crafted on <name>", "From <name>", Gather and
-- "No source". Leave behind groups by disposition: Bank, "Mail to <name>",
-- Sell, AH, Craft, Destroy.
function RowRoutes.NeedGroup(routes, covered)
    if covered then
        return "bank", "Bank", 1
    end
    if routes.source == "craftedOn" then
        return "craftedOn:" .. tostring(routes.sourceCharacter), "Crafted on " .. tostring(routes.sourceName), 5
    end
    if routes.source == "from" then
        return "from:" .. tostring(routes.sourceCharacter), "From " .. tostring(routes.sourceName), 5.5
    end
    local ranks = { vendor = 2, ah = 3, craft = 4, gather = 6 }
    if routes.source ~= nil and ranks[routes.source] ~= nil then
        return routes.source, RowRoutes.SOURCE_NAMES[routes.source], ranks[routes.source]
    end
    return "none", "No source", 9
end

function RowRoutes.LeaveGroup(routes)
    if routes.undecided then
        return "undecided", RowRoutes.UNDECIDED_LABEL, 0.5
    end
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
-- result: "Vendor", "AH", "Gather", "Craft", "Crafted on Thrall", "From
-- Banker", or nil.
function RowRoutes.SourceLabel(routes)
    if routes.source == "from" then
        return "From " .. tostring(routes.sourceName)
    end
    if routes.source == "craftedOn" then
        return "Crafted on " .. tostring(routes.sourceName)
    end
    if routes.source ~= nil then
        return RowRoutes.SOURCE_NAMES[routes.source]
    end
    return nil
end

-- "Craft 3 x Heavy Armor Kit": what a Leave behind row with a Craft recipe
-- says to do.
function RowRoutes.CraftLabel(count, outputName)
    return "Craft " .. tostring(count) .. " x " .. tostring(outputName)
end

-- What a Leave behind row says to do with the extra, from Resolve's
-- result: "Bank", "Mail to Thrall", "Sell", "AH", "Craft" or "Destroy".
function RowRoutes.ActionLabel(routes)
    if routes.undecided then
        return RowRoutes.UNDECIDED_LABEL
    end
    if routes.action == "mail" then
        return "Mail to " .. tostring(routes.actionName)
    end
    return RowRoutes.ACTION_TAGS[routes.action] or RowRoutes.ACTION_NAMES[routes.action]
        or RowRoutes.ACTION_NAMES.bank
end
