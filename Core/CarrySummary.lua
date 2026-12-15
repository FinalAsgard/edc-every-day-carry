local _, addon = ...

-- The Kit check's view model: from the requirements and the carried counts,
-- what's still needed and whether everything is squared away.
local Requirement = addon.Requirement

local CarrySummary = {}
addon.CarrySummary = CarrySummary

local STATUS_ORDER = { missing = 1, short = 2 }

-- options:
--   requirements  from Requirement.Build
--   carried       itemID -> count in the bags
--   nameOf        function(itemID) -> the item's name (for sorting)
--   activeLists   the names of the active lists, Base first
-- Returns { stillNeed = { { itemID, have, need, status, source } },
--           allSet, activeLists }.
function CarrySummary.Build(options)
    local carried = options.carried or {}
    local nameOf = options.nameOf or function(itemID)
        return tostring(itemID)
    end
    local stillNeed = {}
    for itemID, requirement in pairs(options.requirements or {}) do
        local have = carried[itemID] or 0
        local status = Requirement.Status(requirement, have)
        if status == "missing" or status == "short" then
            table.insert(stillNeed, {
                itemID = itemID,
                have = have,
                need = requirement.min,
                status = status,
                source = requirement.minSource,
                name = nameOf(itemID) or "",
            })
        end
    end
    -- Missing first, then by name, then by item ID so the order is stable.
    table.sort(stillNeed, function(a, b)
        if a.status ~= b.status then
            return STATUS_ORDER[a.status] < STATUS_ORDER[b.status]
        end
        local nameA, nameB = string.lower(a.name), string.lower(b.name)
        if nameA ~= nameB then
            return nameA < nameB
        end
        return a.itemID < b.itemID
    end)
    return {
        stillNeed = stillNeed,
        allSet = #stillNeed == 0,
        activeLists = options.activeLists or {},
    }
end
