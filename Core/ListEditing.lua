local _, addon = ...

-- Pure edits on an item-entry array (a base list or, later, a modifier
-- list). Each returns true, or nil and a reason, and changes the array in
-- place only on success. Entries are { itemID, mode, count, allowExtras,
-- anyRank }, the shape Persistence repairs.
local ListEditing = {
    MAX_COUNT = 9999,
    NEW_COUNT = 1,
}
addon.ListEditing = ListEditing

-- The index of itemID's row, or nil.
function ListEditing.Find(entries, itemID)
    local index
    for index = 1, #entries do
        if entries[index].itemID == itemID then
            return index
        end
    end
    return nil
end

local function validItemID(itemID)
    return type(itemID) == "number" and itemID > 0 and itemID == math.floor(itemID)
end

-- Adds a Carry row for itemID with a count of 1, at the end. A duplicate is
-- refused with "duplicate" and the existing row's index.
function ListEditing.Add(entries, itemID)
    if not validItemID(itemID) then
        return nil, "invalid item"
    end
    local existing = ListEditing.Find(entries, itemID)
    if existing ~= nil then
        return nil, "duplicate", existing
    end
    table.insert(entries, {
        itemID = itemID,
        mode = "carry",
        count = ListEditing.NEW_COUNT,
        allowExtras = false,
        anyRank = false,
    })
    return true, #entries
end

-- Removes itemID's row. Returns true, the removed entry and its index (what
-- an undo needs).
function ListEditing.Remove(entries, itemID)
    local index = ListEditing.Find(entries, itemID)
    if index == nil then
        return nil, "not on the list"
    end
    local entry = table.remove(entries, index)
    return true, entry, index
end

-- A whole number from 0 to 9999, from a number or the text in a count box;
-- nil when it isn't one.
function ListEditing.ParseCount(value)
    if type(value) == "string" then
        if not string.match(value, "^%s*%d+%s*$") then
            return nil
        end
        value = tonumber(value)
    end
    if type(value) ~= "number" or value ~= math.floor(value) or value < 0 or value > ListEditing.MAX_COUNT then
        return nil
    end
    return value
end

function ListEditing.SetCount(entries, itemID, count)
    local index = ListEditing.Find(entries, itemID)
    if index == nil then
        return nil, "not on the list"
    end
    local parsed = ListEditing.ParseCount(count)
    if parsed == nil then
        return nil, "invalid count"
    end
    entries[index].count = parsed
    return true
end

-- Moves itemID's row to "carry" or "limit", keeping its count. Extras only
-- mean something on a Carry row, so moving to Limit turns them off.
function ListEditing.SetMode(entries, itemID, mode)
    local index = ListEditing.Find(entries, itemID)
    if index == nil then
        return nil, "not on the list"
    end
    if mode ~= "carry" and mode ~= "limit" then
        return nil, "invalid mode"
    end
    if entries[index].mode == mode then
        return true
    end
    entries[index].mode = mode
    if mode == "limit" then
        -- A row moved to Limit starts at Never; raise it from there.
        entries[index].allowExtras = false
        entries[index].count = 0
    elseif (entries[index].count or 0) < 1 then
        entries[index].count = 1
    end
    return true
end

-- Turns Allow extras on or off for a Carry row (no maximum while on).
-- Limit rows refuse it.
function ListEditing.SetAllowExtras(entries, itemID, allow)
    local index = ListEditing.Find(entries, itemID)
    if index == nil then
        return nil, "not on the list"
    end
    if entries[index].mode == "limit" then
        return nil, "limit rows have no extras"
    end
    entries[index].allowExtras = allow == true
    return true
end

-- Puts newItemID in itemID's row, keeping its mode, count, flags and place.
-- Refused when newItemID already has a row of its own.
function ListEditing.Replace(entries, itemID, newItemID)
    local index = ListEditing.Find(entries, itemID)
    if index == nil then
        return nil, "not on the list"
    end
    if not validItemID(newItemID) then
        return nil, "invalid item"
    end
    if newItemID == itemID then
        return nil, "same item"
    end
    local existing = ListEditing.Find(entries, newItemID)
    if existing ~= nil then
        return nil, "duplicate", existing
    end
    entries[index].itemID = newItemID
    return true, index
end

-- Empties the list.
function ListEditing.Clear(entries)
    local index
    for index = #entries, 1, -1 do
        entries[index] = nil
    end
    return true
end

-- A copy of every row, for Undo.
function ListEditing.Snapshot(entries)
    local copy = {}
    local index
    for index = 1, #entries do
        local row = {}
        local key, value
        for key, value in pairs(entries[index]) do
            row[key] = value
        end
        copy[index] = row
    end
    return copy
end

-- Puts the list back as a snapshot had it, in place (the saved table stays
-- the same table).
function ListEditing.Restore(entries, snapshot)
    ListEditing.Clear(entries)
    local copy = ListEditing.Snapshot(snapshot)
    local index
    for index = 1, #copy do
        entries[index] = copy[index]
    end
    return true
end

-- The count after one mouse-wheel notch on a `mode` row: up adds 1 (to
-- 9999), down takes 1. A Carry row stops at 1 going down; a Limit row goes
-- on to 0 (Never). Typing still takes any count.
function ListEditing.StepCount(count, delta, mode)
    count = ListEditing.ParseCount(count) or ListEditing.NEW_COUNT
    local floor = mode == "limit" and 0 or 1
    if delta > 0 then
        return math.min(ListEditing.MAX_COUNT, count + 1)
    elseif delta < 0 and count > floor then
        return count - 1
    end
    return count
end

-- Sets itemID's source (RowRoutes): kind nil clears it. Craft takes the
-- crafting character's key and name. Limit rows refuse it.
function ListEditing.SetSource(entries, itemID, kind, characterKey, characterName)
    local index = ListEditing.Find(entries, itemID)
    if index == nil then
        return nil, "not on the list"
    end
    return addon.RowRoutes.SetSource(entries[index], kind, characterKey, characterName)
end

-- Sets itemID's leave-behind action (RowRoutes): kind nil clears it (Bank).
-- Mail takes the recipient's key and name.
function ListEditing.SetAction(entries, itemID, kind, characterKey, characterName)
    local index = ListEditing.Find(entries, itemID)
    if index == nil then
        return nil, "not on the list"
    end
    return addon.RowRoutes.SetAction(entries[index], kind, characterKey, characterName)
end
