local _, addon = ...

-- "Ignore on this character": one character hides one item of a list (the
-- Universal list, its own list or a linked list) so it stops counting
-- there. An ignore set while the item isn't carried ends by itself once
-- the item is picked up; one set while it's carried is locked and stays
-- until it's removed. Pure Lua, working on one character's saved record:
--   character.ignores  list id -> { [itemID] = { locked = true | false } }
-- The Universal list's id here is UNIVERSAL, the character's own CHARACTER.
-- RECIPES is the reagents Craft (self) items derive (DerivedNeeds): ignoring
-- one there removes it from every derived need on this character.
local Ignores = {
    UNIVERSAL = "universal",
    CHARACTER = "character",
    RECIPES = "recipes",
    RECIPES_NAME = "Recipes",
}
addon.Ignores = Ignores

local function ignores(character)
    if type(character.ignores) ~= "table" then
        character.ignores = {}
    end
    return character.ignores
end

-- Ignores item `itemID` on list `listId`, locked when `carriedNow` > 0.
-- Returns true, or nil and "no list".
function Ignores.Ignore(character, listId, itemID, carriedNow)
    if type(listId) ~= "string" or listId == "" then
        return nil, "no list"
    end
    local all = ignores(character)
    all[listId] = all[listId] or {}
    all[listId][itemID] = { locked = (carriedNow or 0) > 0 }
    return true
end

function Ignores.Unignore(character, listId, itemID)
    local all = ignores(character)
    if all[listId] ~= nil then
        all[listId][itemID] = nil
        if next(all[listId]) == nil then
            all[listId] = nil
        end
    end
    return true
end

function Ignores.IsIgnored(character, listId, itemID)
    local all = ignores(character)
    return all[listId] ~= nil and all[listId][itemID] ~= nil
end

-- Every ignore as { listId, itemID, locked }, by list id then item ID.
function Ignores.Ignored(character)
    local found = {}
    local listId, items
    for listId, items in pairs(ignores(character)) do
        local itemID, ignore
        for itemID, ignore in pairs(items) do
            table.insert(found, { listId = listId, itemID = itemID, locked = ignore.locked == true })
        end
    end
    table.sort(found, function(a, b)
        if a.listId ~= b.listId then
            return a.listId < b.listId
        end
        return a.itemID < b.itemID
    end)
    return found
end

-- `entries` without the items this character ignores on list `listId`.
-- The same table when nothing is ignored there.
function Ignores.Filter(entries, character, listId)
    local ignored = character ~= nil and listId ~= nil and ignores(character)[listId] or nil
    if ignored == nil then
        return entries
    end
    local kept = {}
    local index
    for index = 1, #entries do
        if ignored[entries[index].itemID] == nil then
            table.insert(kept, entries[index])
        end
    end
    return kept
end

-- After a bag scan: clears every unlocked ignore whose item is now carried.
-- Returns what was cleared, as { listId, itemID }.
function Ignores.OnCarriedCounts(character, counts)
    local cleared = {}
    local all = ignores(character)
    local listId, items
    for listId, items in pairs(all) do
        local itemID, ignore
        for itemID, ignore in pairs(items) do
            if not ignore.locked and (counts[itemID] or 0) > 0 then
                table.insert(cleared, { listId = listId, itemID = itemID })
            end
        end
    end
    local index
    for index = 1, #cleared do
        Ignores.Unignore(character, cleared[index].listId, cleared[index].itemID)
    end
    return cleared
end
