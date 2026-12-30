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
-- Supply adds work at two places: withdrawals for the alts at the bank,
-- letters to send at the mailbox. Kit work wins the tab when both have
-- some (OpenTab). Craft and Destroy extras never pulse anywhere.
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
-- requirements: Requirement.Build's table; actionOf(itemID) -> this
-- character's resolved disposition for the item.
function PlaceJobs.PulseItems(place, requirements, actionOf)
    local items = {}
    if PlaceJobs.ACTIONS[place] == nil then
        return items
    end
    local itemID, requirement
    for itemID, requirement in pairs(requirements or {}) do
        if PlaceJobs.Pulses(place, actionOf(itemID)) then
            items[itemID] = true
        end
    end
    return items
end

-- Whether there's Supply work at `place` now: withdrawals for the alts at
-- the bank, letters to send at the mailbox. jobs.supplyWithdrawals and
-- jobs.supplySends are SupplyPlan.Withdrawals and SupplyPlan.Sends.
function PlaceJobs.HasSupplyJob(place, jobs)
    jobs = jobs or {}
    if place == "bank" then
        return #(jobs.supplyWithdrawals or {}) > 0
    end
    if place == "mailbox" then
        return #(jobs.supplySends or {}) > 0
    end
    return false
end

-- The items Supply handles at `place`: itemID -> true. rows: SupplyPlan's
-- rows; reserved: itemID -> bag items already promised elsewhere (Mail
-- extras), kept out of the sends. Only the bank and the mailbox have any.
function PlaceJobs.SupplyItems(place, rows, reserved)
    local items = {}
    local list, index
    if place == "bank" then
        list = addon.SupplyPlan.Withdrawals(rows)
        for index = 1, #list do
            items[list[index].itemID] = true
        end
    elseif place == "mailbox" then
        local sends = addon.SupplyPlan.Sends(rows, reserved)
        for index = 1, #sends do
            local item
            for item = 1, #sends[index].items do
                items[sends[index].items[item].itemID] = true
            end
        end
    end
    return items
end

-- Whether there's a Kit errand at `place` now. jobs:
--   leaveBehind  { { itemID, action }, ... } (resolved actions)
--   stillNeed    { { itemID, shortfall, source, inBank }, ... } (resolved
--                sources; inBank from this character's last bank snapshot)
--   sells        function(itemID) -> whether this merchant sells it
--                (merchant only; unknown means no)
function PlaceJobs.HasKitJob(place, jobs)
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

-- Whether there's Storage work at `place` now: bank overage to take out at
-- the bank, Vendor-sourced storage shortfalls this merchant sells.
-- jobs.overage and jobs.storage are CarryState:Jobs' lists; jobs.sells as
-- for HasKitJob. Storage work never glows or pulses the button (it follows
-- the Kit and Supply only), but it opens the Storage tab at its place when the
-- Kit and Supply have nothing to do.
function PlaceJobs.HasStorageJob(place, jobs)
    jobs = jobs or {}
    if not PlaceJobs.ERRANDS[place] then
        return false
    end
    if place == "bank" then
        return #(jobs.overage or {}) > 0
    end
    if place == "merchant" then
        local index
        for index = 1, #(jobs.storage or {}) do
            local item = jobs.storage[index]
            if item.source == "vendor" and (item.shortfall or 0) > 0 and jobs.sells ~= nil
                and jobs.sells(item.itemID)
            then
                return true
            end
        end
    end
    return false
end

-- Whether there's an errand at `place` now: Kit, Supply or Storage work.
function PlaceJobs.HasJob(place, jobs)
    return PlaceJobs.HasKitJob(place, jobs or {}) or PlaceJobs.HasSupplyJob(place, jobs)
        or PlaceJobs.HasStorageJob(place, jobs)
end

-- The Kit check tab an auto-open at `place` shows: Kit when it has work
-- there (the other tabs' badges show the rest), then Supply, then Storage
-- when that is all there is, else "kit".
function PlaceJobs.OpenTab(place, jobs)
    if PlaceJobs.HasKitJob(place, jobs or {}) then
        return "kit"
    end
    if PlaceJobs.HasSupplyJob(place, jobs) then
        return "supply"
    end
    if PlaceJobs.HasStorageJob(place, jobs) then
        return "storage"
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
