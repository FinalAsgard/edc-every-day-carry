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

-- How many more of an item the bank should hold to reach its keep amount:
-- max(0, keep - bank), and 0 when there is no keep amount or the bank has
-- never been seen (bank nil: no storage effects).
function StorageList.Wanted(keep, bank)
    if keep == nil or bank == nil then
        return 0
    end
    return math.max(0, keep - bank)
end

-- Splits a summary's Leave behind rows so the bags' stock tops up the bank
-- first. storage: { [itemID] = keep }; bankCount(itemID) -> the bank as last
-- seen, or nil when never seen. What moved is returned as `storing`:
-- { { itemID, extra, name, ... } } (with the Leave behind row's other fields
-- when it has one). Each Leave behind row's extra drops by what was stashed
-- (rows left with none go).
-- options (optional):
--   tracked(itemID)  whether a carry list holds the item
--   have(itemID)     the bag stock (not worn)
--   spare(itemID)    a tracked item's bag stock above its carry minimum:
--                    all of it may top up the bank, so a stored item with
--                    extras allowed, or under its Limit, still reaches it.
--                    Without it, only the Leave behind surplus does.
--   nameOf(itemID)
--   earmarked(itemID) whether the item's surplus is set aside for a craft:
--                    none of it is stashed (a tracked item only when it
--                    has a Leave behind surplus)
-- Stored items on no carry list have no maximum: their bag stock tops up
-- the bank, and anything above that is Leave behind with the item's
-- disposition. Mutates and returns the summary.
function StorageList.Split(summary, storage, bankCount, options)
    local leave, storing = {}, {}
    local rows = {}
    local index
    for index = 1, #summary.leaveBehind do
        rows[summary.leaveBehind[index].itemID] = summary.leaveBehind[index]
    end
    local tracked, untracked = {}, {}
    local itemID
    for itemID in pairs(storage) do
        if options == nil or options.tracked(itemID) then
            table.insert(tracked, itemID)
        else
            table.insert(untracked, itemID)
        end
    end
    table.sort(tracked)
    table.sort(untracked)
    local function nameOf(id)
        return options ~= nil and options.nameOf ~= nil and options.nameOf(id) or ""
    end
    for index = 1, #tracked do
        itemID = tracked[index]
        local row = rows[itemID]
        local spare
        if options ~= nil and options.spare ~= nil then
            spare = options.spare(itemID)
        else
            spare = row ~= nil and row.extra or 0
        end
        local held = math.min(spare, StorageList.Wanted(storage[itemID], bankCount(itemID)))
        -- Only a real Leave behind surplus is set aside for a craft: under
        -- a Limit (or with extras allowed) the stock still tops up the bank.
        if options ~= nil and options.earmarked ~= nil and row ~= nil and row.extra > 0
            and options.earmarked(itemID)
        then
            held = 0
        end
        if held > 0 then
            local stored = {}
            if row ~= nil then
                local key, value
                for key, value in pairs(row) do
                    stored[key] = value
                end
                row.extra = math.max(0, row.extra - held)
            else
                stored.itemID, stored.name = itemID, nameOf(itemID)
            end
            stored.extra = held
            table.insert(storing, stored)
        end
    end
    for index = 1, #summary.leaveBehind do
        if summary.leaveBehind[index].extra > 0 then
            table.insert(leave, summary.leaveBehind[index])
        end
    end
    if options ~= nil then
        for index = 1, #untracked do
            itemID = untracked[index]
            local have = options.have(itemID)
            local held = math.min(have, StorageList.Wanted(storage[itemID], bankCount(itemID)))
            if options.earmarked ~= nil and options.earmarked(itemID) then
                held = 0
            end
            local name = nameOf(itemID)
            if held > 0 then
                table.insert(storing, { itemID = itemID, have = have, max = 0, extra = held, mode = "limit",
                    source = "Storage list", name = name })
            end
            if have - held > 0 and bankCount(itemID) ~= nil then
                -- storageOnly: no list entry decides it; its disposition is
                -- still this character's to set.
                table.insert(leave, { itemID = itemID, have = have, max = 0, extra = have - held, mode = "limit",
                    source = "Storage list", name = name, storageOnly = true })
            end
        end
    end
    local function byName(a, b)
        if a.name ~= b.name then
            return (a.name or "") < (b.name or "")
        end
        return a.itemID < b.itemID
    end
    table.sort(leave, byName)
    table.sort(storing, byName)
    summary.leaveBehind = leave
    summary.storing = storing
    summary.allSet = #summary.stillNeed == 0 and #leave == 0 and #storing == 0
    return summary
end

-- The bank's overage of stored items: bank count over the keep amount after
-- what this character's own Kit draws from it (the shortfalls in
-- summary.stillNeed, as far as the bank holds them). Only for a bank that
-- has been seen. Returns { { itemID, extra, name } } by name, and the draws
-- (itemID -> count the Kit takes).
-- bagLimits (optional): function(itemID) -> the bag count and the carry
-- maximum of a tracked item (nil for an item on no carry list). Only what
-- would be over that maximum once in the bags is taken out, so whatever is
-- taken goes on by its disposition instead of sitting in the bags.
-- What this character's own Kit draws from the bank: the shortfalls in
-- summary.stillNeed, as far as the bank (as last seen) holds them, less what
-- is in the mail for them (item.inMail): the Kit takes its mail first, as
-- its errands do. itemID -> count. gross: leave the mail out (for requests,
-- where the supplier takes off its own letters).
function StorageList.Draws(summary, bankCount, gross)
    local draws = {}
    local index
    for index = 1, #(summary.stillNeed or {}) do
        local item = summary.stillNeed[index]
        local bank = bankCount(item.itemID)
        if bank ~= nil then
            local mailed = not gross and item.inMail ~= nil and item.inMail.count or 0
            draws[item.itemID] = math.min(bank, math.max(0, item.need - (item.have or 0) - mailed))
        end
    end
    return draws
end

-- minimum (optional): function(itemID) -> true when the keep amount is only
-- a floor (an explicit Bank disposition), so the bank has no overage there.
function StorageList.Overage(summary, storage, bankCount, nameOf, bagLimits, minimum)
    local draws = StorageList.Draws(summary, bankCount)
    local overage = {}
    local itemID, keep
    for itemID, keep in pairs(storage) do
        local bank = bankCount(itemID)
        if bank ~= nil and not (minimum ~= nil and minimum(itemID)) then
            local extra = bank - (draws[itemID] or 0) - keep
            local have, max
            if bagLimits ~= nil then
                have, max = bagLimits(itemID)
            end
            if max ~= nil then
                extra = math.min(extra, math.max(0, (have or 0) + extra - max))
            end
            if extra > 0 then
                table.insert(overage, { itemID = itemID, extra = extra,
                    name = nameOf ~= nil and nameOf(itemID) or "" })
            end
        end
    end
    table.sort(overage, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.itemID < b.itemID
    end)
    return overage, draws
end

-- The storage shortfalls: stored items where keep exceeds the bank as last
-- seen, less what this character's own Kit draws from it (Draws), plus the
-- bag stock on its way there (summary.storing, and stash: itemID -> count a
-- Craft row will stash). Only for a bank that has
-- been seen. Returns { { itemID, name, keep, bank (after the Kit's draw),
-- spare, need } } by name. gross: the Kit's draw leaves its mail out
-- (Draws).
function StorageList.Needs(summary, storage, bankCount, nameOf, gross, stash)
    local spare = {}
    local itemID, extra
    for itemID, extra in pairs(stash or {}) do
        spare[itemID] = extra
    end
    local index
    for index = 1, #(summary.storing or {}) do
        spare[summary.storing[index].itemID] = (spare[summary.storing[index].itemID] or 0)
            + summary.storing[index].extra
    end
    local draws = StorageList.Draws(summary, bankCount, gross)
    local needs = {}
    local keep
    for itemID, keep in pairs(storage) do
        local bank = bankCount(itemID)
        if bank ~= nil then
            bank = math.max(0, bank - (draws[itemID] or 0))
            local need = keep - bank - (spare[itemID] or 0)
            if need > 0 then
                table.insert(needs, { itemID = itemID, name = nameOf ~= nil and nameOf(itemID) or "", keep = keep,
                    bank = bank, spare = spare[itemID] or 0, need = need })
            end
        end
    end
    table.sort(needs, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.itemID < b.itemID
    end)
    return needs
end

-- Whether a storage shortfall has something to do in town (the Kit tab's
-- For Storage keeps only these): a Vendor, AH or known-recipe Craft (self)
-- source, or stock already in the mail. Gather, From, Craft on and no
-- source leave the Kit tab. need: { inMail }; source: the item's resolved
-- source kind; recipeKnown: whether this character knows the recipe.
function StorageList.TownAction(need, source, recipeKnown)
    if need.inMail ~= nil then
        return true
    end
    if source == "vendor" or source == "ah" then
        return true
    end
    return source == "craft" and recipeKnown == true
end

-- The state of a stored item against its bank count as last seen: "short"
-- (bank under the keep amount), "full" (exactly it) or "over" (more), or
-- nil when the bank has not been seen.
function StorageList.Status(keep, bank)
    if bank == nil then
        return nil
    end
    if bank < keep then
        return "short"
    elseif bank > keep then
        return "over"
    end
    return "full"
end

-- The Storage tab's rows: one per entry (Entries), in its order, as
-- { itemID, name, keep, bank (nil: unseen), state, source (kind or nil),
-- noSource (short with no source) }.
function StorageList.Rows(entries, bankCount, sourceOf, nameOf)
    local rows = {}
    local index
    for index = 1, #entries do
        local entry = entries[index]
        local bank = bankCount(entry.itemID)
        local state = StorageList.Status(entry.keep, bank)
        local source = sourceOf(entry.itemID)
        table.insert(rows, { itemID = entry.itemID, name = nameOf ~= nil and nameOf(entry.itemID) or "",
            keep = entry.keep, bank = bank, state = state, source = source,
            noSource = state == "short" and source == nil })
    end
    return rows
end
