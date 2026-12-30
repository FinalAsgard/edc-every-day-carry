local _, addon = ...

-- A character's sources (where it gets an item) and dispositions (what it
-- does with an extra: "actions" in saved data), by item ID. They live on the
-- character's record, not on list rows, so one shared list can be bought by
-- one character and crafted by another:
--
--   record.sources  itemID -> { kind, character, characterName }
--                   kind: "vendor" | "ah" | "gather" | "craft" | "from".
--                   character and characterName go with Craft and From:
--                   the other character's key, and the name to show if EDC
--                   forgets that character later. Craft naming the
--                   record's own key is Craft (self); any other key is
--                   Craft on <name>. From must name another character
--                   (never the record itself).
--   record.actions  itemID -> { kind, character, characterName }
--                   kind: "bank" | "mail" | "vendor" | "ah" | "craft" |
--                   "destroy". character and characterName go with Mail
--                   only; recipe (a recipe ID) goes with Craft only, and
--                   its absence is label-only Craft. No entry means Bank;
--                   Mail to the record's own key acts as Bank.
--
-- FromLists is the pure core of the schema v4 migration, which copies the
-- sources and dispositions that used to live on list rows into every
-- character that uses each list.
local CharacterRoutes = {}
addon.CharacterRoutes = CharacterRoutes

local function isWholeNumber(value)
    return type(value) == "number" and value == math.floor(value) and value == value
end

local function validItemID(itemID)
    return isWholeNumber(itemID) and itemID > 0
end

local function validKey(key)
    return type(key) == "string" and key ~= ""
end

local function validName(name)
    return type(name) == "string" and name ~= "" and name or nil
end

local function tableOf(record, field)
    if type(record) ~= "table" or type(record[field]) ~= "table" then
        return nil
    end
    return record[field]
end

local function ensure(record, field)
    if type(record[field]) ~= "table" then
        record[field] = {}
    end
    return record[field]
end

-- The character's source for itemID: kind, character key and name (Craft
-- and From), or nil.
function CharacterRoutes.Source(record, itemID)
    local sources = tableOf(record, "sources")
    local source = sources ~= nil and sources[itemID] or nil
    if type(source) ~= "table" or not addon.RowRoutes.IsSource(source.kind) then
        return nil
    end
    if source.kind == "craft" or source.kind == "from" then
        return source.kind, source.character, source.characterName
    end
    return source.kind
end

-- The character's disposition for itemID: kind, character key and name
-- (Mail only). No entry reads as Bank.
function CharacterRoutes.Action(record, itemID)
    local actions = tableOf(record, "actions")
    local action = actions ~= nil and actions[itemID] or nil
    if type(action) ~= "table" or not addon.RowRoutes.IsAction(action.kind) then
        return addon.RowRoutes.DEFAULT_ACTION
    end
    if action.kind == "mail" then
        return "mail", action.character, action.characterName
    end
    return action.kind
end

-- The recipe ID saved with itemID's Craft disposition, or nil.
function CharacterRoutes.ActionRecipe(record, itemID)
    local actions = tableOf(record, "actions")
    local action = actions ~= nil and actions[itemID] or nil
    if type(action) == "table" and action.kind == "craft" and validItemID(action.recipe) then
        return action.recipe
    end
    return nil
end

-- Whether the character has chosen a disposition for itemID (even Bank),
-- as opposed to leaving it unset.
function CharacterRoutes.ActionSet(record, itemID)
    local actions = tableOf(record, "actions")
    local action = actions ~= nil and actions[itemID] or nil
    return type(action) == "table" and addon.RowRoutes.IsAction(action.kind)
end

-- Sets the character's source for itemID: kind nil clears it. Craft needs a
-- character key (the record's own key for Craft (self)), and From needs the
-- key of another character; both take the name to show if that character
-- is forgotten later. `ownKey` (optional) is the record's own key, which
-- From refuses. Returns true, or nil and why.
function CharacterRoutes.SetSource(record, itemID, kind, characterKey, characterName, ownKey)
    if type(record) ~= "table" then
        return nil, "no character"
    end
    if not validItemID(itemID) then
        return nil, "invalid item"
    end
    if kind == nil then
        if type(record.sources) == "table" then
            record.sources[itemID] = nil
        end
        return true
    end
    if not addon.RowRoutes.IsSource(kind) then
        return nil, "invalid source"
    end
    local source = { kind = kind }
    if kind == "craft" or kind == "from" then
        if not validKey(characterKey) then
            return nil, "no character"
        end
        if kind == "from" and characterKey == ownKey then
            return nil, "own character"
        end
        source.character, source.characterName = characterKey, validName(characterName)
    end
    ensure(record, "sources")[itemID] = source
    return true
end

-- Sets the character's disposition for itemID: kind nil clears it (back to
-- Bank). Mail needs a character key. Returns true, or nil and why.
-- Craft takes an optional recipe ID (nil: label-only Craft).
function CharacterRoutes.SetAction(record, itemID, kind, characterKey, characterName, recipeID)
    if type(record) ~= "table" then
        return nil, "no character"
    end
    if not validItemID(itemID) then
        return nil, "invalid item"
    end
    if kind == nil then
        if type(record.actions) == "table" then
            record.actions[itemID] = nil
        end
        return true
    end
    if not addon.RowRoutes.IsAction(kind) then
        return nil, "invalid action"
    end
    local action = { kind = kind }
    if kind == "mail" then
        if not validKey(characterKey) then
            return nil, "no character"
        end
        action.character, action.characterName = characterKey, validName(characterName)
    elseif kind == "craft" and validItemID(recipeID) then
        action.recipe = recipeID
    end
    ensure(record, "actions")[itemID] = action
    return true
end

-- How a character is shown: by its current name when EDC knows it, else by
-- the name kept with the choice (or its key), flagged forgotten.
local function characterLabel(key, keptName, names)
    local known = names ~= nil and names[key] or nil
    if known ~= nil then
        return known, false
    end
    return keptName or key, true
end

-- What the character's choices for itemID mean for character `currentKey`
-- (the record's own key), with `names` mapping every character EDC knows
-- (key -> name). Returns:
--   source            "vendor" | "ah" | "gather", "craft" (Craft (self)),
--                     "craftedOn" (another character crafts it), "from"
--                     (another character's bank), or nil (no source, a
--                     forgotten character, or From naming this character)
--   sourceKind        "craft" or "from" when the source names a character
--   sourceCharacter   that character's key (craft, craftedOn and from)
--   sourceName        their name
--   sourceForgotten   true when the source names a forgotten character
--   actionSet         true when the character chose a disposition (even Bank)
--   action            the kind that applies: Mail to this character, or to
--                     a forgotten one, acts as "bank"
--   actionCharacter   the recipient's key (Mail)
--   actionName        their name
--   actionRecipe      the recipe ID chosen with Craft (nil: label-only)
--   actionForgotten   true when the disposition names a forgotten character
function CharacterRoutes.Resolve(record, itemID, currentKey, names)
    local routes = {}
    routes.actionSet = CharacterRoutes.ActionSet(record, itemID)
    local source, sourceKey, sourceKept = CharacterRoutes.Source(record, itemID)
    if source == "craft" or source == "from" then
        local name, forgotten = characterLabel(sourceKey, sourceKept, names)
        routes.sourceKind = source
        routes.sourceCharacter, routes.sourceName = sourceKey, name
        if forgotten then
            routes.sourceForgotten = true
        elseif source == "from" then
            -- From can't name its own character: that reads as no source.
            if sourceKey ~= currentKey then
                routes.source = "from"
            end
        elseif sourceKey == currentKey then
            routes.source = "craft"
        else
            routes.source = "craftedOn"
        end
    else
        routes.source = source
    end
    local action, actionKey, actionKept = CharacterRoutes.Action(record, itemID)
    if action == "mail" then
        local name, forgotten = characterLabel(actionKey, actionKept, names)
        routes.actionCharacter, routes.actionName = actionKey, name
        if forgotten then
            routes.actionForgotten = true
            routes.action = addon.RowRoutes.DEFAULT_ACTION
        elseif actionKey == currentKey then
            routes.action = addon.RowRoutes.DEFAULT_ACTION
        else
            routes.action = "mail"
        end
    else
        routes.action = action
        if action == "craft" then
            routes.actionRecipe = CharacterRoutes.ActionRecipe(record, itemID)
        end
    end
    return routes
end

-- Keeps only well-formed sources (a known kind, a whole positive item ID,
-- Craft and From with a usable key, From not naming `ownKey` when given) and dispositions (a known kind, Mail with a
-- usable key). A name that isn't text goes; the choice stays. Never adds a
-- choice, so missing tables become empty ones.
function CharacterRoutes.Repair(record, ownKey)
    local function repair(field, isKind, keyedKinds)
        local repaired = {}
        if type(record[field]) == "table" then
            local itemID, choice
            for itemID, choice in pairs(record[field]) do
                if validItemID(itemID) and type(choice) == "table" and isKind(choice.kind) then
                    local isKeyed = keyedKinds[choice.kind] == true
                    local usable = not isKeyed or validKey(choice.character)
                    if choice.kind == "from" and ownKey ~= nil and choice.character == ownKey then
                        usable = false
                    end
                    if usable then
                        local kept = { kind = choice.kind }
                        if isKeyed then
                            kept.character, kept.characterName = choice.character, validName(choice.characterName)
                        elseif choice.kind == "craft" and field == "actions" and validItemID(choice.recipe) then
                            kept.recipe = choice.recipe
                        end
                        repaired[itemID] = kept
                    end
                end
            end
        end
        record[field] = repaired
    end
    repair("sources", addon.RowRoutes.IsSource, { craft = true, from = true })
    repair("actions", addon.RowRoutes.IsAction, { mail = true })
    return record
end

-- Points every Craft and Mail choice naming `oldKey` at `newKey` (a Forever
-- character moved from first-name to full-name key).
function CharacterRoutes.Rekey(record, oldKey, newKey)
    local function rekey(field)
        local choices = tableOf(record, field)
        if choices == nil then
            return
        end
        local _, choice
        for _, choice in pairs(choices) do
            if type(choice) == "table" and choice.character == oldKey then
                choice.character = newKey
            end
        end
    end
    rekey("sources")
    rekey("actions")
end

-- The route fields list rows carried before schema v4.
CharacterRoutes.ROW_FIELDS = { "source", "sourceCharacter", "sourceCharacterName", "action",
    "actionCharacter", "actionCharacterName" }

local function rowsOf(items)
    local rows = {}
    if type(items) ~= "table" then
        return rows
    end
    -- pairs, not #: a damaged array may have holes (see Persistence.RepairItems).
    local indexes = {}
    local key
    for key in pairs(items) do
        if type(key) == "number" and key >= 1 and key == math.floor(key) then
            table.insert(indexes, key)
        end
    end
    table.sort(indexes)
    local index
    for index = 1, #indexes do
        if type(items[indexes[index]]) == "table" then
            table.insert(rows, items[indexes[index]])
        end
    end
    return rows
end

-- Every list character `key` uses, in tie order: Universal, the character's
-- own list, then every library list it links (whether or not a profile
-- checks it), by name (ignoring case) and then id. Each is an array of rows.
function CharacterRoutes.ListsFor(database, key)
    local record = database.characters[key]
    local lists = { rowsOf(database.universalList), rowsOf(record.characterList) }
    local linked = {}
    local library = type(database.lists) == "table" and database.lists or {}
    if type(record.linkedLists) == "table" then
        local id, on
        for id, on in pairs(record.linkedLists) do
            local list = library[id]
            if on == true and type(id) == "string" and type(list) == "table" then
                table.insert(linked, { id = id, name = type(list.name) == "string" and list.name or "",
                    items = list.items })
            end
        end
    end
    table.sort(linked, function(a, b)
        local left, right = string.lower(a.name), string.lower(b.name)
        if left ~= right then
            return left < right
        end
        return a.id < b.id
    end)
    local index
    for index = 1, #linked do
        table.insert(lists, rowsOf(linked[index].items))
    end
    return lists
end

local function count(row)
    return type(row.count) == "number" and row.count == row.count and row.count or 0
end

-- The row's old source as a table choice, or nil (Limit rows never had one).
local function rowSource(row)
    if row.mode == "limit" or not addon.RowRoutes.IsSource(row.source) then
        return nil
    end
    if row.source == "craft" then
        if not validKey(row.sourceCharacter) then
            return nil
        end
        return { kind = "craft", character = row.sourceCharacter, characterName = validName(row.sourceCharacterName) }
    end
    return { kind = row.source }
end

local function rowAction(row)
    if not addon.RowRoutes.IsAction(row.action) then
        return nil
    end
    if row.action == "mail" then
        if not validKey(row.actionCharacter) then
            return nil
        end
        return { kind = "mail", character = row.actionCharacter, characterName = validName(row.actionCharacterName) }
    end
    return { kind = row.action }
end

-- Whether row `a` decides an item's maximum over row `b`, which came
-- earlier in tie order (Requirement's rules): a Carry with extras first,
-- then the highest count, and a Carry beating a Limit at the same count.
local function decidesMax(a, b)
    local aExtras = a.mode ~= "limit" and a.allowExtras == true
    local bExtras = b.mode ~= "limit" and b.allowExtras == true
    if aExtras ~= bExtras then
        return aExtras
    end
    if aExtras then
        return false
    end
    if count(a) ~= count(b) then
        return count(a) > count(b)
    end
    return a.mode ~= "limit" and b.mode == "limit"
end

-- The pure core of the schema v4 migration: for every saved character, the
-- sources and dispositions the rows of the lists it uses carry. Only rows
-- that carry a source or a disposition take part, so a row with none never
-- hides another row's. Conflicts on one item:
--   source       the Carry row with the highest count wins, ties going to
--                the earlier list in ListsFor's order (the row that decides
--                the minimum, so the Kit check's source).
--   disposition  the row that decides the maximum wins (decidesMax), ties
--                going to the earlier list.
-- Lists nobody uses give nobody anything. Returns key -> { sources,
-- actions }, in the record tables' shape.
function CharacterRoutes.FromLists(database)
    local result = {}
    if type(database) ~= "table" or type(database.characters) ~= "table" then
        return result
    end
    local key, record
    for key, record in pairs(database.characters) do
        if type(key) == "string" and type(record) == "table" then
            local sourceRows, actionRows = {}, {}
            local lists = CharacterRoutes.ListsFor(database, key)
            local listIndex
            for listIndex = 1, #lists do
                local rows = lists[listIndex]
                local rowIndex
                for rowIndex = 1, #rows do
                    local row = rows[rowIndex]
                    if validItemID(row.itemID) then
                        local itemID = row.itemID
                        if rowSource(row) ~= nil then
                            local best = sourceRows[itemID]
                            if best == nil or count(row) > count(best) then
                                sourceRows[itemID] = row
                            end
                        end
                        if rowAction(row) ~= nil then
                            local best = actionRows[itemID]
                            if best == nil or decidesMax(row, best) then
                                actionRows[itemID] = row
                            end
                        end
                    end
                end
            end
            local tables = { sources = {}, actions = {} }
            local itemID, row
            for itemID, row in pairs(sourceRows) do
                tables.sources[itemID] = rowSource(row)
            end
            for itemID, row in pairs(actionRows) do
                tables.actions[itemID] = rowAction(row)
            end
            result[key] = tables
        end
    end
    return result
end

-- Drops the pre-v4 route fields from one row.
function CharacterRoutes.StripRow(row)
    if type(row) ~= "table" then
        return row
    end
    local index
    for index = 1, #CharacterRoutes.ROW_FIELDS do
        row[CharacterRoutes.ROW_FIELDS[index]] = nil
    end
    return row
end
