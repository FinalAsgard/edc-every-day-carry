local _, addon = ...

-- A character's storage list: the items to keep in that character's own
-- bank, each with a "keep N" amount. Saved as characters[key].storage =
-- { [itemID] = keep }. Pure: no game API.
local StorageList = {
    DEFAULT_KEEP = 1,
    MAX_KEEP = 9999,
}
addon.StorageList = StorageList

local function isWhole(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
        and math.floor(value) == value
end

-- The saved table repaired: only positive whole item IDs, each with a
-- whole keep amount of at least 1. Anything else goes.
function StorageList.Repair(storage)
    local repaired = {}
    if type(storage) ~= "table" then
        return repaired
    end
    local itemID, keep
    for itemID, keep in pairs(storage) do
        if isWhole(itemID) and itemID > 0 and type(keep) == "number" and keep == keep
            and keep ~= math.huge and keep ~= -math.huge then
            repaired[itemID] = math.max(1, math.min(StorageList.MAX_KEEP, math.floor(keep)))
        end
    end
    return repaired
end

-- Adds itemID with the default keep amount. Returns true, or nil and
-- "duplicate" or "unknown id".
function StorageList.Add(storage, itemID)
    if not isWhole(itemID) or itemID <= 0 then
        return nil, "unknown id"
    end
    if storage[itemID] ~= nil then
        return nil, "duplicate"
    end
    storage[itemID] = StorageList.DEFAULT_KEEP
    return true
end

-- Sets itemID's keep amount from a number or typed text (clamped to 1 and
-- up). Returns the amount saved, or nil and "not stored" / "not a number".
function StorageList.SetKeep(storage, itemID, value)
    if storage[itemID] == nil then
        return nil, "not stored"
    end
    local number = tonumber(value)
    if number == nil or number ~= number or number == math.huge or number == -math.huge then
        return nil, "not a number"
    end
    storage[itemID] = math.max(1, math.min(StorageList.MAX_KEEP, math.floor(number)))
    return storage[itemID]
end

function StorageList.Remove(storage, itemID)
    if storage[itemID] == nil then
        return nil, "not stored"
    end
    storage[itemID] = nil
    return true
end

-- The list as { itemID, keep }, by item name (nameOf(itemID) -> name or
-- nil), then item ID.
function StorageList.Entries(storage, nameOf)
    local entries = {}
    local itemID, keep
    for itemID, keep in pairs(storage) do
        table.insert(entries, { itemID = itemID, keep = keep,
            name = string.lower((nameOf ~= nil and nameOf(itemID)) or "") })
    end
    table.sort(entries, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.itemID < b.itemID
    end)
    local index
    for index = 1, #entries do
        entries[index].name = nil
    end
    return entries
end
