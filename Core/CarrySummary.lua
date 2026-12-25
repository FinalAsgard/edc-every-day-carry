local _, addon = ...

-- The Kit check's view model: from the requirements and the carried counts,
-- what's still needed and whether everything is squared away.
local Requirement = addon.Requirement

local CarrySummary = {}
addon.CarrySummary = CarrySummary

local STATUS_ORDER = { missing = 1, short = 2 }

-- By name, then by item ID so the order is stable.
local function byName(a, b)
    local nameA, nameB = string.lower(a.name), string.lower(b.name)
    if nameA ~= nameB then
        return nameA < nameB
    end
    return a.itemID < b.itemID
end

-- options:
--   requirements  from Requirement.Build
--   carried       itemID -> count in the bags
--   nameOf        function(itemID) -> the item's name (for sorting)
--   activeLists   the names of the active modifier lists
--   crafts        craftedItemID -> { shortfall, crafts, status, ... } for the
--                 Craft (self) items (DerivedNeeds; optional)
-- Returns { stillNeed = { { itemID, have, need, status, source, sourceId,
--           entry } },
--           leaveBehind = { { itemID, have, max, extra, mode, source,
--           sourceId, entry } },
-- `entry` is the deciding list's row (sources and dispositions come from
-- the character, by item ID: CarryState:Routes).
-- A Still need item also carries `derived` (the Craft (self) items it's a
-- reagent for: { { craftedItemID, crafts, perCraft } }), `derivedCount`, and
-- `sourceDerived` when no list asked for it; a Craft (self) item carries
-- `craft` ({ shortfall, crafts, status, ... }).
--           allSet, activeLists }.
-- Leave behind holds every item over its maximum: `extra` is how many to
-- leave, and `mode` says whether a Carry count or a Limit set the maximum.
-- Allow extras means no maximum, so those items never land here.
function CarrySummary.Build(options)
    local carried = options.carried or {}
    local nameOf = options.nameOf or function(itemID)
        return tostring(itemID)
    end
    local stillNeed, leaveBehind = {}, {}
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
                sourceId = requirement.minSourceId,
                entry = requirement.minEntry,
                name = nameOf(itemID) or "",
                derived = requirement.derived,
                derivedCount = requirement.derivedCount,
                sourceDerived = requirement.minSourceDerived,
                craft = (options.crafts or {})[itemID],
            })
        elseif status == "over" then
            table.insert(leaveBehind, {
                itemID = itemID,
                have = have,
                max = requirement.max,
                extra = have - requirement.max,
                mode = requirement.maxMode,
                source = requirement.maxSource,
                sourceId = requirement.maxSourceId,
                entry = requirement.maxEntry,
                name = nameOf(itemID) or "",
            })
        end
    end
    -- Missing first, then by name, then by item ID so the order is stable.
    table.sort(stillNeed, function(a, b)
        if a.status ~= b.status then
            return STATUS_ORDER[a.status] < STATUS_ORDER[b.status]
        end
        return byName(a, b)
    end)
    table.sort(leaveBehind, byName)
    return {
        stillNeed = stillNeed,
        leaveBehind = leaveBehind,
        allSet = #stillNeed == 0 and #leaveBehind == 0,
        activeLists = options.activeLists or {},
    }
end
