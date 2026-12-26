-- Test support: a character logging in and saving its supply requests, the
-- way the game does (CarryState saves them when its needs recompute).
local Support = {}

-- Makes character `key` in `database` work out and save its requests from
-- its saved lists, routes, bags and bank. `at` stamps them (default: when its
-- bags were last seen, or 100). Returns its CarryState.
function Support.LogIn(addon, database, key, at)
    local record = database.characters[key]
    local bags = type(record.bags) == "table" and record.bags or {}
    local stamp = at or bags.seenAt or 100
    local state = addon.CarryState.Create({
        base = record.characterList,
        universal = database.universalList,
        library = addon.Library.Create(database),
        characterKey = key,
        characterName = record.displayName,
        clock = function()
            return stamp
        end,
    })
    state:SetCounts(bags.counts or {})
    return state
end

return Support
