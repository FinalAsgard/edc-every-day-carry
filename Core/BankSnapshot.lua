local _, addon = ...

-- This character's bank as last seen: { seenAt = seconds, counts = { [itemID]
-- = n } }, saved in characters[key].bank. Pure. The bank never counts as
-- carried; it only adds a hint to Still need rows and the tooltip line.
local BankSnapshot = {}
addon.BankSnapshot = BankSnapshot

-- Replaces the snapshot with `counts`, seen at `now`.
function BankSnapshot.Record(bank, counts, now)
    bank.counts = {}
    local itemID, count
    for itemID, count in pairs(counts or {}) do
        if type(itemID) == "number" and type(count) == "number" and count > 0 then
            bank.counts[itemID] = count
        end
    end
    bank.seenAt = now
end

function BankSnapshot.Seen(bank)
    return type(bank) == "table" and type(bank.seenAt) == "number"
end

-- The banked count, or nil when the bank has never been seen.
function BankSnapshot.Count(bank, itemID)
    if not BankSnapshot.Seen(bank) then
        return nil
    end
    return (type(bank.counts) == "table" and bank.counts[itemID]) or 0
end

-- "(8 in bank)", or "(30 in bank ✓)" when it covers the shortfall; nil
-- before the first visit or when there are none.
function BankSnapshot.Hint(bank, itemID, shortfall)
    local count = BankSnapshot.Count(bank, itemID)
    if count == nil or count <= 0 then
        return nil
    end
    if count >= (shortfall or 0) then
        return "(" .. count .. " in bank ✓)"
    end
    return "(" .. count .. " in bank)"
end

-- "Bank seen just now", "Bank seen 5 min ago", "… 3 h ago", "… 2 days ago".
function BankSnapshot.AgeText(bank, now)
    if not BankSnapshot.Seen(bank) then
        return nil
    end
    return "Bank seen " .. BankSnapshot.Ago(bank.seenAt, now)
end

-- "just now", "5 min ago", "3 h ago", "2 days ago": how long since
-- `seenAt`. Shared with CharacterSnapshot.
function BankSnapshot.Ago(seenAt, now)
    local seconds = math.max(0, (now or seenAt) - seenAt)
    local age
    if seconds < 60 then
        age = "just now"
    elseif seconds < 3600 then
        age = math.floor(seconds / 60) .. " min ago"
    elseif seconds < 86400 then
        age = math.floor(seconds / 3600) .. " h ago"
    else
        local days = math.floor(seconds / 86400)
        age = days .. (days == 1 and " day ago" or " days ago")
    end
    return age
end

-- Whether the last-seen bank holds at least `shortfall` of the item (own
-- bank first: the Kit check then shows the bank, not the source).
function BankSnapshot.Covers(bank, itemID, shortfall)
    local count = BankSnapshot.Count(bank, itemID)
    return count ~= nil and count > 0 and count >= (shortfall or 0)
end
