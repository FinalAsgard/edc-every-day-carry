local _, addon = ...

-- Each character's bags as last seen: { seenAt = seconds, counts = {
-- [itemID] = n } }, saved in characters[key].bags beside the bank snapshot.
-- Recorded on bag changes, so other characters can see what
-- this one has ("Thrall · 2 in bank, 10 on hand"). For display only: no
-- need or Supply math reads another character's copy (requests do that, see
-- SupplyRequests). A character with no snapshot shows zero. Pure.
local BankSnapshot = addon.BankSnapshot

local CharacterSnapshot = {}
addon.CharacterSnapshot = CharacterSnapshot

-- Replaces the snapshot with `counts`, seen at `now`.
function CharacterSnapshot.Record(bags, counts, now)
    bags.counts = {}
    local itemID, count
    for itemID, count in pairs(counts or {}) do
        if type(itemID) == "number" and type(count) == "number" and count > 0 then
            bags.counts[itemID] = count
        end
    end
    bags.seenAt = now
end

function CharacterSnapshot.Seen(bags)
    return type(bags) == "table" and type(bags.seenAt) == "number"
end

-- How many the snapshot holds: 0 when there's none.
function CharacterSnapshot.Count(bags, itemID)
    if not CharacterSnapshot.Seen(bags) or type(bags.counts) ~= "table" then
        return 0
    end
    local count = bags.counts[itemID]
    return type(count) == "number" and count or 0
end

-- "Seen 3 h ago", in BankSnapshot's format; nil when never seen.
function CharacterSnapshot.AgeText(bags, now)
    if not CharacterSnapshot.Seen(bags) then
        return nil
    end
    return "Seen " .. BankSnapshot.Ago(bags.seenAt, now)
end

-- What another character has of an item, from their saved record (bank and
-- bags), to show beside it: bank count and bag count, each 0 when never seen.
function CharacterSnapshot.Stock(record, itemID)
    if type(record) ~= "table" then
        return 0, 0
    end
    return BankSnapshot.Count(record.bank, itemID) or 0, CharacterSnapshot.Count(record.bags, itemID)
end

-- "Thrall · 2 in bank, 10 on hand": a Crafted on row's source.
function CharacterSnapshot.SourceText(name, inBank, onHand)
    return tostring(name) .. " · " .. tostring(inBank or 0) .. " in bank, " .. tostring(onHand or 0) .. " on hand"
end
