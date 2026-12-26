local _, addon = ...

-- Supply by requests: each character saves what it needs from the other
-- characters, and a supplier reads only what it was asked for. Pure.
--
-- characters[key].requests = { [supplierKey] = { [itemID] = { count, kind
-- ("craft" or "from"), storage (the part of count for this character's
-- bank, 0 when none), at (when the requester last wrote it) } } }. Only the
-- requester writes its own requests.
local SupplyRequests = {}
addon.SupplyRequests = SupplyRequests

local function isWhole(value)
    return type(value) == "number" and value == math.floor(value)
end

local function validKey(key)
    return type(key) == "string" and key ~= ""
end

-- Builds the requests a character makes of the others.
-- options:
--   requirements  itemID -> requirement (the Kit check's applied ones, with
--                 the character's own derived reagents; crafts for others
--                 are not in them)
--   stock         function(itemID) -> bags plus own bank
--   routes        function(itemID) -> CharacterRoutes.Resolve for the item
--   storageNeeds  { { itemID, need } } (CarryState:StorageNeeds)
--   previous      the saved requests: an ask that is unchanged keeps its `at`
--   otherMail     function(itemID, supplier) -> how many are in the mail to
--                 this character from anyone but `supplier` (optional): a
--                 changed source does not ask again for what is on its way
--   now           the time stamped as `at` on a new or changed ask
-- An item is asked of its source character when the source is Craft on
-- another character ("craft") or From another character ("from"), and that
-- character is not forgotten (Resolve leaves such a source out). Kit part =
-- max(0, min - stock); the storage part is the storage need. Mail from other
-- suppliers comes off the Kit part first, then the storage part. Items with
-- nothing to ask are left out. Returns { [supplierKey] = { [itemID] = {
-- count, kind, storage, at } } }.
function SupplyRequests.Build(options)
    local requests = {}
    local function add(itemID, kit, storage)
        if kit + storage <= 0 then
            return
        end
        local routes = options.routes(itemID)
        local kind
        if routes.source == "craftedOn" then
            kind = "craft"
        elseif routes.source == "from" then
            kind = "from"
        end
        local supplier = routes.sourceCharacter
        if kind == nil or not validKey(supplier) then
            return
        end
        local mailed = options.otherMail ~= nil and options.otherMail(itemID, supplier) or 0
        local fromKit = math.min(kit, mailed)
        kit = kit - fromKit
        storage = math.max(0, storage - (mailed - fromKit))
        if kit + storage <= 0 then
            return
        end
        requests[supplier] = requests[supplier] or {}
        local at = options.now
        local before = type(options.previous) == "table" and options.previous[supplier] ~= nil
            and options.previous[supplier][itemID] or nil
        if before ~= nil and before.count == kit + storage and before.kind == kind
            and (before.storage or 0) == storage and type(before.at) == "number"
        then
            at = before.at
        end
        requests[supplier][itemID] = { count = kit + storage, kind = kind, storage = storage, at = at }
    end
    local storage = {}
    local index
    for index = 1, #(options.storageNeeds or {}) do
        local need = options.storageNeeds[index]
        storage[need.itemID] = (storage[need.itemID] or 0) + (need.need or 0)
    end
    local itemID, requirement
    for itemID, requirement in pairs(options.requirements or {}) do
        local kit = math.max(0, (requirement.min or 0) - (options.stock(itemID) or 0))
        add(itemID, kit, storage[itemID] or 0)
        storage[itemID] = nil
    end
    -- A storage need on an item no list carries.
    for itemID in pairs(storage) do
        add(itemID, 0, storage[itemID])
    end
    return requests
end

-- Whether two request tables ask for the same things, ignoring `at`.
function SupplyRequests.Same(a, b)
    a, b = a or {}, b or {}
    local function covered(x, y)
        local supplier, items
        for supplier, items in pairs(x) do
            local itemID, entry
            for itemID, entry in pairs(items) do
                local other = y[supplier] ~= nil and y[supplier][itemID] or nil
                if other == nil or other.count ~= entry.count or other.kind ~= entry.kind
                    or (other.storage or 0) ~= (entry.storage or 0)
                then
                    return false
                end
            end
        end
        return true
    end
    return covered(a, b) and covered(b, a)
end

-- Keeps only well-formed requests: a text supplier key, a whole positive
-- item ID, a whole positive count, a known kind, a whole storage part
-- (missing reads 0) and a numeric time. Missing or damaged tables become empty.
function SupplyRequests.Repair(requests)
    local repaired = {}
    if type(requests) ~= "table" then
        return repaired
    end
    local supplier, items
    for supplier, items in pairs(requests) do
        if validKey(supplier) and type(items) == "table" then
            local kept = {}
            local itemID, entry
            for itemID, entry in pairs(items) do
                if isWhole(itemID) and itemID > 0 and type(entry) == "table" and isWhole(entry.count)
                    and entry.count > 0 and (entry.kind == "craft" or entry.kind == "from")
                    and type(entry.at) == "number"
                    and (entry.storage == nil or (isWhole(entry.storage) and entry.storage >= 0))
                then
                    kept[itemID] = { count = entry.count, kind = entry.kind, storage = entry.storage or 0,
                        at = entry.at }
                end
            end
            if next(kept) ~= nil then
                repaired[supplier] = kept
            end
        end
    end
    return repaired
end

-- Points the supplier keys of a record's requests, and the `from` of what
-- is in the mail to it, at `newKey`. Requests already under newKey are
-- merged with the old key's, newKey winning per item.
function SupplyRequests.Rekey(record, oldKey, newKey)
    local requests = type(record.requests) == "table" and record.requests or nil
    if requests ~= nil and oldKey ~= newKey and type(requests[oldKey]) == "table" then
        if type(requests[newKey]) ~= "table" then
            requests[newKey] = requests[oldKey]
        else
            local itemID, entry
            for itemID, entry in pairs(requests[oldKey]) do
                if requests[newKey][itemID] == nil then
                    requests[newKey][itemID] = entry
                end
            end
        end
        requests[oldKey] = nil
    end
    local index
    for index = 1, #(type(record.incoming) == "table" and record.incoming or {}) do
        if record.incoming[index].from == oldKey then
            record.incoming[index].from = newKey
        end
    end
end

-- Drops a record's requests addressed to `key`, and what is in the mail from it.
function SupplyRequests.Forget(record, key)
    if type(record.requests) == "table" then
        record.requests[key] = nil
    end
    local index
    for index = #(type(record.incoming) == "table" and record.incoming or {}), 1, -1 do
        if record.incoming[index].from == key then
            table.remove(record.incoming, index)
        end
    end
end

-- What every other record asks of `currentKey`, from `characters` ({ { key,
-- name, record } }): { { key, name, items = { [itemID] = { count, kind,
-- storage, at } } } }, only the requesters that ask for anything.
function SupplyRequests.AddressedTo(characters, currentKey)
    local result = {}
    local index
    for index = 1, #(characters or {}) do
        local character = characters[index]
        local record = character.record
        if character.key ~= currentKey and type(record) == "table" and type(record.requests) == "table"
            and type(record.requests[currentKey]) == "table" and next(record.requests[currentKey]) ~= nil
        then
            table.insert(result, { key = character.key, name = character.name or character.key,
                items = record.requests[currentKey] })
        end
    end
    return result
end

-- Items in the mail to a character: characters[key].incoming = { { itemID,
-- count, from = supplierKey, sentAt }, ... }. The supplier adds to it when a
-- letter carrying requested items is sent; the requester clears it.
--
-- How long WoW keeps a letter: anything still in transit after this is
-- dropped, a safety net for bounced or deleted mail.
SupplyRequests.EXPIRY_SECONDS = 30 * 86400

local function live(entry, now)
    return now == nil or now - entry.sentAt <= SupplyRequests.EXPIRY_SECONDS
end

-- How many of itemID are in the mail from `from` (nil: from anyone). With
-- `now`, letters past their lifetime no longer count.
function SupplyRequests.InTransit(incoming, itemID, from, now)
    local total = 0
    local index
    for index = 1, #(incoming or {}) do
        local entry = incoming[index]
        if entry.itemID == itemID and (from == nil or entry.from == from) and live(entry, now) then
            total = total + entry.count
        end
    end
    return total
end

-- Records a sent letter: for each attached item (sends: itemID -> count),
-- the count up to the requester's open request to `from` (requests: itemID
-- -> { count, ... }, the requester's saved asks of this supplier) less what
-- is already in transit. Items beyond the request (Mail extras) or nobody
-- asked for are not recorded. Returns itemID -> count recorded.
function SupplyRequests.Record(incoming, requests, sends, from, now)
    local recorded = {}
    local itemID, count
    for itemID, count in pairs(sends or {}) do
        local request = type(requests) == "table" and requests[itemID] or nil
        if request ~= nil and isWhole(count) and count > 0 then
            local open = request.count - SupplyRequests.InTransit(incoming, itemID, from, now)
            local take = math.min(count, open)
            if take > 0 then
                table.insert(incoming, { itemID = itemID, count = take, from = from, sentAt = now })
                recorded[itemID] = take
            end
        end
    end
    return recorded
end

-- Drops what has been in transit past EXPIRY_SECONDS. Returns how many
-- entries went.
function SupplyRequests.Expire(incoming, now)
    local dropped = 0
    local index
    for index = #incoming, 1, -1 do
        if not live(incoming[index], now) then
            table.remove(incoming, index)
            dropped = dropped + 1
        end
    end
    return dropped
end

-- Keeps only well-formed entries: a whole positive item ID and count, a text
-- supplier key and a numeric time. Oldest first.
function SupplyRequests.RepairIncoming(incoming)
    local repaired = {}
    if type(incoming) ~= "table" then
        return repaired
    end
    local key, entry
    for key, entry in pairs(incoming) do
        if type(key) == "number" and type(entry) == "table" and isWhole(entry.itemID) and entry.itemID > 0
            and isWhole(entry.count) and entry.count > 0 and validKey(entry.from)
            and type(entry.sentAt) == "number"
        then
            table.insert(repaired, { itemID = entry.itemID, count = entry.count, from = entry.from,
                sentAt = entry.sentAt })
        end
    end
    table.sort(repaired, function(a, b)
        return a.sentAt < b.sentAt
    end)
    return repaired
end

-- Takes `count` of itemID off what is in the mail, oldest first (the player
-- picked items up at the mailbox). Returns how many came off.
function SupplyRequests.Take(incoming, itemID, count)
    local left = count
    local index = 1
    while index <= #incoming and left > 0 do
        local entry = incoming[index]
        if entry.itemID == itemID then
            local taken = math.min(entry.count, left)
            entry.count = entry.count - taken
            left = left - taken
            if entry.count <= 0 then
                table.remove(incoming, index)
                index = index - 1
            end
        end
        index = index + 1
    end
    return count - left
end

-- Trims each item's total in the mail down to its live need (the player
-- has some or all of it, whether or not the pickup was seen), taking the
-- excess off the oldest letters first. needOf: function(itemID) -> how many
-- the character still lacks. Returns how many items came off.
function SupplyRequests.Trim(incoming, needOf)
    local totals = {}
    local index
    for index = 1, #incoming do
        local entry = incoming[index]
        totals[entry.itemID] = (totals[entry.itemID] or 0) + entry.count
    end
    local taken = 0
    local itemID, total
    for itemID, total in pairs(totals) do
        local excess = total - math.max(0, needOf(itemID))
        if excess > 0 then
            taken = taken + SupplyRequests.Take(incoming, itemID, excess)
        end
    end
    return taken
end

-- What is in the mail to a character for itemID, with who sent it:
-- { count, from = { supplierKey, ... } } (oldest first, each once), or nil
-- when nothing is.
function SupplyRequests.Mail(incoming, itemID, now)
    local count, from, seen = 0, {}, {}
    local index
    for index = 1, #(incoming or {}) do
        local entry = incoming[index]
        if entry.itemID == itemID and live(entry, now) then
            count = count + entry.count
            if not seen[entry.from] then
                seen[entry.from] = true
                table.insert(from, entry.from)
            end
        end
    end
    if count == 0 then
        return nil
    end
    return { count = count, from = from }
end

-- How long a letter may take to arrive: what is in the mail is only judged
-- missing from the mailbox once it is older than this.
SupplyRequests.MAIL_DELAY_SECONDS = 3600

-- Matches what is in the mail to what the open mailbox actually holds (the
-- player may have taken a letter faster than the pickup was seen).
-- inboxCounts: { [supplierKey] = { [itemID] = count } }, one table for each
-- known sender with a letter in the inbox (empty when its letters carry
-- none of these items). An entry is judged when it is older than `delay` or
-- a visible letter from its sender carries its item; for each sender and
-- item, the judged entries come down, oldest first, until the total from
-- that sender is no more than its letters hold. Younger entries with no
-- visible letter carrying the item are still on their way and stay: a
-- sender's older letter alone does not show a newer one has arrived.
-- Returns how many items came off.
function SupplyRequests.Reconcile(incoming, inboxCounts, now, delay)
    inboxCounts = inboxCounts or {}
    delay = delay or SupplyRequests.MAIL_DELAY_SECONDS
    local function judged(entry)
        local held = inboxCounts[entry.from] ~= nil and inboxCounts[entry.from][entry.itemID] or 0
        return held > 0 or now - entry.sentAt >= delay
    end
    -- Per sender and item: the total in the mail and what may come off.
    local groups = {}
    local index
    for index = 1, #incoming do
        local entry = incoming[index]
        groups[entry.from] = groups[entry.from] or {}
        local group = groups[entry.from][entry.itemID] or { total = 0, judged = 0 }
        groups[entry.from][entry.itemID] = group
        group.total = group.total + entry.count
        if judged(entry) then
            group.judged = group.judged + entry.count
        end
    end
    local excess = {}
    local from, items
    for from, items in pairs(groups) do
        local itemID, group
        for itemID, group in pairs(items) do
            local held = inboxCounts[from] ~= nil and inboxCounts[from][itemID] or 0
            local cut = math.min(group.judged, group.total - held)
            if cut > 0 then
                excess[from] = excess[from] or {}
                excess[from][itemID] = cut
            end
        end
    end
    local taken = 0
    index = 1
    while index <= #incoming do
        local entry = incoming[index]
        local cut = excess[entry.from] ~= nil and excess[entry.from][entry.itemID] or 0
        if cut > 0 and judged(entry) then
            local off = math.min(cut, entry.count)
            entry.count = entry.count - off
            excess[entry.from][entry.itemID] = cut - off
            taken = taken + off
        end
        if entry.count <= 0 then
            table.remove(incoming, index)
        else
            index = index + 1
        end
    end
    return taken
end
