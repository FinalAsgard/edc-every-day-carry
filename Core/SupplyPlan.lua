local _, addon = ...

-- Supply: what this character crafts that other characters need, from
-- everyone's last saved lists, profiles, ignores, bags and banks.
--
-- An alt needs an item from this character when the alt's own source for
-- it (CharacterRoutes, on the alt's record) is Craft on this character or
-- From this character. Their need = their shortfall (minimum less their
-- bags) less their own bank, at least 0. An alt not seen since bag snapshots began counts zero.
--
-- Spare = this character's bank over its keep amount + bags − their own
-- kit's need for the item (at least 0). Craft = the alts' total need − spare, at least 0,
-- and never more than the Craft alts' own part: From alts take from what is
-- there and add no Craft count.
local SupplyPlan = {
    -- An alt's age is dimmed past a day.
    STALE_SECONDS = 86400,
}
addon.SupplyPlan = SupplyPlan

-- options:
--   currentKey      this character's key
--   characters      { { key, name, record }, ... } every saved character
--   requirementsFor function(key, record) -> that character's requirements
--                   by itemID (Requirement.Build)
--   ownNeed         function(itemID) -> this character's own minimum
--   ownStorage      function(itemID) -> this character's keep amount for its
--                   bank (0 when none), held back even before the bank is seen
--   ownStock        function(itemID) -> this character's bank, bags (not
--                   worn) and worn count
--   nameOf          function(itemID) -> item name (for sorting and text)
--   now             the time, for ages
-- Returns rows by item name: { itemID, name, need, bank, bags, have,
-- ownNeed, reserve (own need less what's worn: the bags hold it back), keep
-- (the bank holds it back), spare, craft, kind ("craft",
-- "from" or "mixed": which kinds of alt need it), alts = { { key, name, need,
-- kind, seenAt, stale }, ... } }.
function SupplyPlan.Build(options)
    local byItem, rows = {}, {}
    local characters = options.characters or {}
    local index
    for index = 1, #characters do
        local character = characters[index]
        local record = character.record
        if character.key ~= options.currentKey and type(record) == "table"
            and addon.CharacterSnapshot.Seen(record.bags)
        then
            local requirements = options.requirementsFor(character.key, record) or {}
            local itemID, requirement
            for itemID, requirement in pairs(requirements) do
                local source, sourceKey = addon.CharacterRoutes.Source(record, itemID)
                if (source == "craft" or source == "from") and sourceKey == options.currentKey
                    and (requirement.min or 0) > 0
                then
                    local bank, bags = addon.CharacterSnapshot.Stock(record, itemID)
                    local need = math.max(0, requirement.min - bags - bank)
                    if need > 0 then
                        local row = byItem[itemID]
                        if row == nil then
                            row = { itemID = itemID, need = 0, alts = {} }
                            byItem[itemID] = row
                            table.insert(rows, row)
                        end
                        row.need = row.need + need
                        local seenAt = record.bags.seenAt
                        table.insert(row.alts, {
                            key = character.key,
                            name = character.name or character.key,
                            need = need,
                            kind = source,
                            seenAt = seenAt,
                            stale = options.now ~= nil and options.now - seenAt > SupplyPlan.STALE_SECONDS,
                        })
                    end
                end
            end
        end
    end
    local nameOf = options.nameOf or function(itemID)
        return "Item " .. itemID
    end
    for index = 1, #rows do
        local row = rows[index]
        row.name = nameOf(row.itemID) or ("Item " .. row.itemID)
        local worn
        row.bank, row.bags, worn = options.ownStock(row.itemID)
        row.bank, row.bags, worn = row.bank or 0, row.bags or 0, worn or 0
        row.have = row.bank + row.bags
        row.ownNeed = options.ownNeed(row.itemID) or 0
        -- What worn gear already covers of your own need stays on; the bags
        -- keep the rest of it.
        -- The keep amount is held back in the bank: it never comes out of
        -- the bank for the alts, and the bags never cover it.
        row.keep = options.ownStorage ~= nil and options.ownStorage(row.itemID) or 0
        row.reserve = math.max(0, row.ownNeed - worn)
        row.spare = math.max(0, row.bags + SupplyPlan.BankUsable(row) - row.reserve)
        local fromPart, craftPart
        row.craft, craftPart, fromPart = SupplyPlan.CraftCount(row)
        row.kind = fromPart == 0 and "craft" or craftPart == 0 and "from" or "mixed"
        table.sort(row.alts, function(a, b)
            return a.name < b.name
        end)
    end
    table.sort(rows, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.itemID < b.itemID
    end)
    return rows
end

-- What of a row's bank stock Supply may use: the bank over the keep amount.
function SupplyPlan.BankUsable(row)
    return math.max(0, (row.bank or 0) - (row.keep or 0))
end

-- How many of a row's item to craft for the alts: their need less the
-- spare stock, at most what the Craft alts need (stock covers the From part
-- first). From the alts' needs, so a row with the open letter credited
-- (Errands:CreditLetter) gives what is still to craft. Returns craft,
-- craftPart, fromPart.
function SupplyPlan.CraftCount(row)
    local craftPart, fromPart = 0, 0
    local index
    for index = 1, #(row.alts or {}) do
        local alt = row.alts[index]
        if alt.kind == "from" then
            fromPart = fromPart + (alt.need or 0)
        else
            craftPart = craftPart + (alt.need or 0)
        end
    end
    return math.min(craftPart, math.max(0, craftPart + fromPart - (row.spare or 0))), craftPart, fromPart
end

-- What of this character's stock each row already hands to the alts: its
-- spare up to their need (Derive's supplySent), by itemID. From credited
-- rows, what the open letter holds is not handed over again.
function SupplyPlan.Sent(rows)
    local sent = {}
    local index
    for index = 1, #(rows or {}) do
        local row = rows[index]
        local need = 0
        local altIndex
        for altIndex = 1, #(row.alts or {}) do
            need = need + (row.alts[altIndex].need or 0)
        end
        sent[row.itemID] = math.min(row.spare or 0, need)
    end
    return sent
end

-- The bag items the alts' Supply sends hold, by itemID: Sent less what the
-- bank can still give them. A craft for the alts must not use these up.
function SupplyPlan.BagsHeld(rows)
    local held = {}
    local sent = SupplyPlan.Sent(rows)
    local index
    for index = 1, #(rows or {}) do
        local row = rows[index]
        local count = math.max(0, (sent[row.itemID] or 0) - SupplyPlan.BankUsable(row))
        if count > 0 then
            held[row.itemID] = count
        end
    end
    return held
end

-- What to mail each alt now, from the bags only (the mailbox can't reach
-- the bank) and never what this character's own kit needs: per item, the
-- bags less the own need, shared out to the alts by name up to each one's
-- need. Returns { { recipient, name, items = { { itemID, count } } } } by
-- name, alts with nothing to send left out.
-- reserved (optional): itemID -> bag items already promised elsewhere
-- (Mail extras), kept out of the sends.
function SupplyPlan.Sends(rows, reserved)
    local byAlt, order = {}, {}
    local index
    for index = 1, #(rows or {}) do
        local row = rows[index]
        local held = (row.reserve or row.ownNeed or 0) + ((reserved or {})[row.itemID] or 0)
        local left = math.max(0, (row.bags or 0) - held)
        local altIndex
        for altIndex = 1, #(row.alts or {}) do
            if left <= 0 then
                break
            end
            local alt = row.alts[altIndex]
            local count = math.min(left, alt.need)
            if count > 0 then
                local send = byAlt[alt.key]
                if send == nil then
                    send = { recipient = alt.key, name = alt.name, items = {} }
                    byAlt[alt.key] = send
                    table.insert(order, send)
                end
                table.insert(send.items, { itemID = row.itemID, count = count })
                left = left - count
            end
        end
    end
    table.sort(order, function(a, b)
        return a.name < b.name
    end)
    return order
end

-- What the bank's Take adds so the sends have their items in the bags: per
-- item, what the sends can use (the alts' need, up to this character's
-- spare) less what the bags already free up for them, capped by the bank
-- over its keep amount.
-- Returns { { itemID, count } } for the items that need any.
function SupplyPlan.Withdrawals(rows)
    local result = {}
    local index
    for index = 1, #(rows or {}) do
        local row = rows[index]
        local reserve = row.reserve or row.ownNeed or 0
        local usable = math.min(row.need or 0, row.spare or 0)
        local inBags = math.max(0, (row.bags or 0) - reserve)
        local count = math.min(math.max(0, usable - inBags), SupplyPlan.BankUsable(row))
        if count > 0 then
            table.insert(result, { itemID = row.itemID, count = count })
        end
    end
    return result
end

-- "Root Tea: alts need 15 · you have 12 (8 bank, 4 bags) · Craft 8", and with
-- the recipe's reagents (row.reagents, named by nameOf): "... · Craft 8 · 8
-- Raw Fish, 8 Mild Spices". A recipe EDC can't use says why instead (row.statusText).
function SupplyPlan.Line(row, nameOf)
    local line = row.name .. ": alts need " .. row.need .. " · you have " .. row.have .. " (" .. row.bank
        .. " bank, " .. row.bags .. " bags)"
    if row.craft > 0 then
        line = line .. " · Craft " .. row.craft
        if row.reagents ~= nil and #row.reagents > 0 then
            local parts = {}
            local index
            for index = 1, #row.reagents do
                local reagent = row.reagents[index]
                table.insert(parts, reagent.count .. " "
                    .. tostring(nameOf ~= nil and nameOf(reagent.itemID) or reagent.itemID))
            end
            line = line .. " · " .. table.concat(parts, ", ")
        elseif row.statusText ~= nil then
            line = line .. " · " .. row.statusText
        end
    end
    return line
end

-- "Druid 4": one alt's part, with its age when stale ("Druid 4 (Seen 2
-- days ago)").
function SupplyPlan.AltText(alt, now)
    local text = alt.name .. " " .. alt.need
    if alt.stale then
        text = text .. " (" .. addon.CharacterSnapshot.AgeText({ seenAt = alt.seenAt }, now) .. ")"
    end
    return text
end
