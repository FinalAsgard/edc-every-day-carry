local _, addon = ...

-- Turns the active lists' item entries into one requirement per item, and
-- works out an item's status for a carried amount. Built for any number of
-- lists, so modifier lists (PRD #3) only add sources.
--
-- For each item, across every source:
--   min  the highest Carry count; Limit entries never add a need.
--   max  the highest count of all entries; unbounded (math.huge) when any
--        Carry entry allows extras.
-- minSource and maxSource name the list that decided each bound, and
-- maxMode says whether that deciding entry was a Carry or a Limit row (a tie
-- goes to Carry), so Leave behind can say "(carry 20)" or "(limit 0)".
-- minSourceId and maxSourceId are the deciding sources' ids, when they
-- have one (the Universal list and library lists do). minEntry and maxEntry
-- are the deciding rows themselves: the source shown for a shortfall comes
-- from minEntry, the action for an extra from maxEntry (RowRoutes).
local Requirement = {
    UNBOUNDED = math.huge,
}
addon.Requirement = Requirement

local function validEntry(entry)
    return type(entry) == "table" and type(entry.itemID) == "number" and type(entry.count) == "number"
end

-- sources: a list of { name = "Base", entries = { entry, ... }, id }.
-- Returns a table keyed by itemID.
function Requirement.Build(sources)
    local requirements = {}
    local sourceIndex
    for sourceIndex = 1, #(sources or {}) do
        local source = sources[sourceIndex]
        local entries = source.entries or {}
        local entryIndex
        for entryIndex = 1, #entries do
            local entry = entries[entryIndex]
            if validEntry(entry) then
                local requirement = requirements[entry.itemID]
                if requirement == nil then
                    requirement = { itemID = entry.itemID, min = 0, max = -1, extrasAllowed = false }
                    requirements[entry.itemID] = requirement
                end
                local isCarry = entry.mode ~= "limit"
                if isCarry and entry.count > requirement.min then
                    requirement.min = entry.count
                    requirement.minSource = source.name
                    requirement.minSourceId = source.id
                    requirement.minEntry = entry
                end
                if isCarry and entry.allowExtras then
                    if not requirement.extrasAllowed then
                        requirement.extrasAllowed = true
                        requirement.maxSource = source.name
                        requirement.maxSourceId = source.id
                        requirement.maxEntry = entry
                        requirement.maxMode = "carry"
                    end
                elseif not requirement.extrasAllowed then
                    if entry.count > requirement.max
                        or (entry.count == requirement.max and isCarry and requirement.maxMode == "limit")
                    then
                        requirement.max = entry.count
                        requirement.maxSource = source.name
                        requirement.maxSourceId = source.id
                        requirement.maxEntry = entry
                        requirement.maxMode = isCarry and "carry" or "limit"
                    end
                end
            end
        end
    end
    for _, requirement in pairs(requirements) do
        if requirement.extrasAllowed then
            requirement.max = Requirement.UNBOUNDED
        end
    end
    return requirements
end

-- "missing", "short", "over" or "ok" for `carried` of an item.
function Requirement.Status(requirement, carried)
    carried = carried or 0
    if carried == 0 and requirement.min > 0 then
        return "missing"
    end
    if carried > 0 and carried < requirement.min then
        return "short"
    end
    if carried > requirement.max then
        return "over"
    end
    return "ok"
end
