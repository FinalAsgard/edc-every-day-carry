local _, addon = ...

-- What each place in town handles, for the glow and for opening the Kit
-- check by itself (PRD #85). Pure: routes, bank counts and what a merchant
-- sells come in as data or functions.
--
--   bank      extras whose action is Bank; shortfalls this character's bank
--             holds (to take)
--   merchant  extras whose action is Vendor; Vendor-sourced shortfalls this
--             merchant sells, beyond what the bank holds (to buy)
--   mailbox   extras whose action is Mail to another character
--   auction   extras whose action is AH: glow only, never a job that opens
--             the Kit check
--
-- Craft and Destroy extras never pulse anywhere.
local PlaceJobs = {
    PLACES = { "bank", "merchant", "mailbox", "auction" },
    -- The action whose extras pulse at each place.
    ACTIONS = { bank = "bank", merchant = "vendor", mailbox = "mail", auction = "ah" },
    -- Places with errands, where a job opens the Kit check by itself.
    ERRANDS = { bank = true, merchant = true, mailbox = true },
}
addon.PlaceJobs = PlaceJobs

-- Whether an extra with (resolved) action `action` pulses at `place`.
function PlaceJobs.Pulses(place, action)
    return place ~= nil and action ~= nil and PlaceJobs.ACTIONS[place] == action
end

-- The items whose extra stacks pulse at `place`: itemID -> true.
-- requirements: Requirement.Build's table; actionOf(entry) -> the resolved
-- action of a requirement's deciding row (maxEntry).
function PlaceJobs.PulseItems(place, requirements, actionOf)
    local items = {}
    if PlaceJobs.ACTIONS[place] == nil then
        return items
    end
    local itemID, requirement
    for itemID, requirement in pairs(requirements or {}) do
        if PlaceJobs.Pulses(place, actionOf(requirement.maxEntry)) then
            items[itemID] = true
        end
    end
    return items
end

-- Whether there's an errand at `place` now. jobs:
--   leaveBehind  { { itemID, action }, ... } (resolved actions)
--   stillNeed    { { itemID, shortfall, source, inBank }, ... } (resolved
--                sources; inBank from this character's last bank snapshot)
--   sells        function(itemID) -> whether this merchant sells it
--                (merchant only; unknown means no)
function PlaceJobs.HasJob(place, jobs)
    if not PlaceJobs.ERRANDS[place] then
        return false
    end
    local index
    local extras = jobs.leaveBehind or {}
    for index = 1, #extras do
        if PlaceJobs.Pulses(place, extras[index].action) then
            return true
        end
    end
    if place == "mailbox" and #(jobs.supplySends or {}) > 0 then
        return true
    end
    local short = jobs.stillNeed or {}
    for index = 1, #short do
        local item = short[index]
        local inBank = item.inBank or 0
        if place == "bank" and inBank > 0 then
            return true
        end
        if place == "merchant" and item.source == "vendor" and (item.shortfall or 0) > inBank
            and jobs.sells ~= nil and jobs.sells(item.itemID)
        then
            return true
        end
    end
    return false
end

-- The Kit check tab an auto-open at `place` shows: "supply" at the
-- mailbox with something to send an alt, else "kit".
function PlaceJobs.OpenTab(place, jobs)
    if place == "mailbox" and #((jobs or {}).supplySends or {}) > 0 then
        return "supply"
    end
    return "kit"
end

-- Whether opening a place's window opens the Kit check by itself. facts:
--   enabled   the launcher button setting and "Open when something's short"
--   folded    the window is folded into the launcher button
--   job       PlaceJobs.HasJob for that place
--   inCombat
-- The 10-minute quiet period doesn't apply here.
function PlaceJobs.ShouldOpen(facts)
    return facts.enabled == true and facts.folded == true and facts.job == true and not facts.inCombat
end
