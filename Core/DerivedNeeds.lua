local _, addon = ...

-- Turns Craft (self) shortfalls into reagent requirements. Pure: every
-- lookup comes in as a function.
--
-- For each item on the character's combined requirements (after Ignores)
-- whose source is Craft (self):
--   shortfall = max(0, min - (bags + bank))
--   crafts    = ceil(shortfall / the recipe's minimum yield)
-- and each of the recipe's reagents needs crafts x the amount per craft.
-- A reagent used by several recipes adds them up. Only recipes with status
-- "known" derive anything, and only one level: derived reagents never derive
-- more (they aren't on the requirements this reads). Optional and finishing
-- reagents never reach the recipe cache, so they never appear.
--
-- Retail quality ranks: a reagent slot lists every rank's item ID. The need
-- sits on the slot's first ID, and every other rank carried in the bags
-- counts toward it.
local DerivedNeeds = {
    CRAFT_PREFIX = "Craft: ",
}
addon.DerivedNeeds = DerivedNeeds

local function sortedKeys(map)
    local keys = {}
    local key
    for key in pairs(map) do
        table.insert(keys, key)
    end
    table.sort(keys)
    return keys
end

-- options:
--   requirements  itemID -> requirement (Requirement.Build, after Ignores)
--   isCraftSelf   function(itemID) -> whether this character crafts it itself
--   stock         function(itemID) -> bags + bank
--   carried       function(itemID) -> bags only (other ranks; optional)
--   recipe        function(itemID) -> status, recipe, extra (RecipeBook.Lookup)
--   ignored       function(reagentItemID) -> ignored on `recipes` (optional)
--   supply        itemID -> how many of it the alts need crafted (SupplyPlan
--                 rows' `craft`; optional). Adds to the crafter's crafts.
--   supplyEligible function(itemID) -> whether this character crafts it for
--                 the alts: Craft (self), or no source at all (assumed
--                 Craft (self), never written). Required with `supply`.
-- Returns {
--   crafts  = { [craftedItemID] = { shortfall, crafts, status, professionName,
--               professionNames, ownCrafts, supplyCrafts } },
--   derived = { [reagentItemID] = { count, own, supply, from = { {
--               craftedItemID, crafts, perCraft } } } },
-- `own` is the part this character's own kit needs and `supply` the part
-- only the alts' crafts need: the glow counts `own` alone.
-- }
function DerivedNeeds.Build(options)
    local requirements = options.requirements or {}
    local carried = options.carried or function()
        return 0
    end
    local ignored = options.ignored or function()
        return false
    end
    local supply = options.supply or {}
    local crafts, gross, grossSupply, ranks = {}, {}, {}, {}
    local derived = {}
    local keys = sortedKeys(requirements)
    local seen = {}
    local index
    for index = 1, #keys do
        seen[keys[index]] = true
    end
    local itemID
    for itemID in pairs(supply) do
        if not seen[itemID] then
            table.insert(keys, itemID)
        end
    end
    table.sort(keys)
    for index = 1, #keys do
        itemID = keys[index]
        local requirement = requirements[itemID]
        local own = requirement ~= nil and requirement.min > 0 and options.isCraftSelf(itemID)
        local forAlts = (supply[itemID] or 0) > 0 and options.supplyEligible ~= nil
            and options.supplyEligible(itemID) == true
        if own or forAlts then
            local shortfall = own and math.max(0, requirement.min - (options.stock(itemID) or 0)) or 0
            local altCount = forAlts and supply[itemID] or 0
            local status, recipe, extra = options.recipe(itemID)
            local entry = { shortfall = shortfall, crafts = 0, ownCrafts = 0, supplyCrafts = 0, status = status }
            if status == "known" then
                entry.professionName = extra
                entry.ownCrafts = math.ceil(shortfall / recipe.minYield)
                entry.crafts = math.ceil((shortfall + altCount) / recipe.minYield)
                entry.supplyCrafts = entry.crafts - entry.ownCrafts
            elseif status == "unscanned" then
                entry.professionNames = extra or {}
            end
            if own or entry.crafts > 0 then
                crafts[itemID] = entry
            end
            if status == "known" and entry.crafts > 0 then
                local slot
                for slot = 1, #recipe.reagents do
                    local reagent = recipe.reagents[slot]
                    local key = reagent.itemIDs[1]
                    if not ignored(key) then
                        local perCraft = reagent.count
                        gross[key] = (gross[key] or 0) + entry.ownCrafts * perCraft
                        grossSupply[key] = (grossSupply[key] or 0) + entry.supplyCrafts * perCraft
                        derived[key] = derived[key] or { from = {} }
                        table.insert(derived[key].from, { craftedItemID = itemID, crafts = entry.crafts,
                            perCraft = perCraft })
                        ranks[key] = ranks[key] or {}
                        local rank
                        for rank = 2, #reagent.itemIDs do
                            ranks[key][reagent.itemIDs[rank]] = true
                        end
                    end
                end
            end
        end
    end
    local key
    local allocations = {}
    for key in pairs(derived) do
        local credit = 0
        local rankIDs = {}
        local rankID
        for rankID in pairs(ranks[key]) do
            if rankID ~= key then
                table.insert(rankIDs, rankID)
            end
        end
        table.sort(rankIDs)
        -- What each other rank can give: what's carried, less what a list
        -- already reserves it for (an additive derivation never eats a Carry).
        local available = {}
        local slot
        for slot = 1, #rankIDs do
            local reserved = requirements[rankIDs[slot]] ~= nil and requirements[rankIDs[slot]].min or 0
            available[rankIDs[slot]] = math.max(0, (carried(rankIDs[slot]) or 0) - reserved)
            credit = credit + available[rankIDs[slot]]
        end
        -- Carried ranks cover this character's own kit first.
        local ownNeed = math.max(0, (gross[key] or 0) - credit)
        local ownCovered = (gross[key] or 0) - ownNeed
        credit = credit - ownCovered
        local supplyNeed = math.max(0, (grossSupply[key] or 0) - credit)
        local supplyCovered = (grossSupply[key] or 0) - supplyNeed
        -- The stock that covers the need stays protected: it is merged into
        -- that rank's own requirement, so it is neither a Leave behind extra
        -- nor a Stash extra.
        local ownLeft, supplyLeft = ownCovered, supplyCovered
        for slot = 1, #rankIDs do
            local give = available[rankIDs[slot]]
            local ownUse = math.min(give, ownLeft)
            ownLeft = ownLeft - ownUse
            local supplyUse = math.min(give - ownUse, supplyLeft)
            supplyLeft = supplyLeft - supplyUse
            if ownUse + supplyUse > 0 then
                table.insert(allocations, { itemID = rankIDs[slot], own = ownUse, supply = supplyUse,
                    from = derived[key].from })
            end
        end
        if ownNeed + supplyNeed > 0 then
            derived[key].count = ownNeed + supplyNeed
            derived[key].own = ownNeed
            derived[key].supply = supplyNeed
        else
            derived[key] = nil
        end
    end
    local entry
    for _, entry in ipairs(allocations) do
        local target = derived[entry.itemID]
        if target == nil then
            target = { count = 0, own = 0, supply = 0, from = {} }
            derived[entry.itemID] = target
        end
        target.count = target.count + entry.own + entry.supply
        target.own = target.own + entry.own
        target.supply = target.supply + entry.supply
        local from
        for _, from in ipairs(entry.from) do
            table.insert(target.from, from)
        end
    end
    return { crafts = crafts, derived = derived }
end

-- "Craft: Cooked Fish" (or several names, by name): what a reagent that only
-- a derivation needs is "from" in tooltips.
function DerivedNeeds.Label(from, nameOf)
    local names = {}
    local index
    for index = 1, #from do
        table.insert(names, tostring(nameOf ~= nil and nameOf(from[index].craftedItemID) or from[index].craftedItemID))
    end
    table.sort(names)
    return DerivedNeeds.CRAFT_PREFIX .. table.concat(names, ", ")
end

local function copy(requirement)
    local result = {}
    local field, value
    for field, value in pairs(requirement) do
        result[field] = value
    end
    return result
end

-- Merges derived needs into the requirements, adding rather than taking the
-- higher: min += d, and max += d unless it's unbounded. An item on no list
-- gets min = max = d, so a "Never" (limit 0) becomes "carry exactly d" and a
-- Carry 10 becomes Carry 10 + d. A merged requirement keeps its list's
-- minSource / maxSource (when a list asked for some), and gains `derived`
-- (the from list), `derivedCount` and `derivedOwn`. When no list asked for
-- any, minSource names the craft ("Craft: Cooked Fish") and
-- `minSourceDerived` is set. Returns a new table; `requirements` is untouched.
function DerivedNeeds.Apply(requirements, derived, nameOf)
    local merged = {}
    local itemID, requirement
    for itemID, requirement in pairs(requirements or {}) do
        merged[itemID] = requirement
    end
    local need
    for itemID, need in pairs(derived or {}) do
        local d = need.count or 0
        if d > 0 then
            local label = DerivedNeeds.Label(need.from, nameOf)
            local base = merged[itemID]
            local result
            if base == nil then
                result = { itemID = itemID, min = d, max = d, extrasAllowed = false, maxMode = "carry",
                    minSource = label, maxSource = label, minSourceDerived = true }
            else
                result = copy(base)
                if base.min <= 0 then
                    result.minSource = label
                    result.minSourceId = nil
                    result.minEntry = nil
                    result.minSourceDerived = true
                end
                result.min = base.min + d
                if base.max ~= addon.Requirement.UNBOUNDED then
                    result.max = math.max(base.max, 0) + d
                end
            end
            result.derived = need.from
            result.derivedCount = d
            result.derivedOwn = need.own or d
            result.derivedSupply = need.supply or 0
            merged[itemID] = result
        end
    end
    return merged
end

DerivedNeeds.STATUS_TEXT = {
    unscanned = "Open the profession window that crafts this item",
    unknown = "You don't know this recipe",
    unavailable = "This client can't read recipes yet",
}

-- What a Craft (self) Still need row says: "Craft 5" with a known recipe,
-- else the recipe status line. Nil when there's nothing to craft.
function DerivedNeeds.CraftText(craft)
    if type(craft) ~= "table" then
        return nil
    end
    if craft.status == "known" then
        return craft.crafts > 0 and ("Craft " .. craft.crafts) or nil
    end
    return DerivedNeeds.STATUS_TEXT[craft.status]
end

-- What a derived reagent row is for, quietly: "for Cooked Fish", or "for 2
-- recipes" (the details go in the row's tooltip: DetailLines).
function DerivedNeeds.ForText(from, nameOf)
    if type(from) ~= "table" or #from == 0 then
        return nil
    end
    if #from == 1 then
        return "for " .. tostring(nameOf ~= nil and nameOf(from[1].craftedItemID) or from[1].craftedItemID)
    end
    return "for " .. #from .. " recipes"
end

-- One line per recipe that wants a reagent: "Cooked Fish: 5 crafts x 1".
function DerivedNeeds.DetailLines(from, nameOf)
    local lines = {}
    local index
    for index = 1, #(from or {}) do
        local part = from[index]
        table.insert(lines, tostring(nameOf ~= nil and nameOf(part.craftedItemID) or part.craftedItemID) .. ": "
            .. part.crafts .. (part.crafts == 1 and " craft" or " crafts") .. " × " .. part.perCraft)
    end
    return lines
end

-- The reagents a Supply row's Craft count takes: { { itemID, count } } in the
-- recipe's order, crafts rounded up by the minimum yield. Reagents ignored
-- on `recipes` are left out. Nil unless the recipe is known and something is
-- crafted.
function DerivedNeeds.Reagents(recipe, itemCount, ignored)
    if type(recipe) ~= "table" or (itemCount or 0) <= 0 then
        return nil
    end
    local crafts = math.ceil(itemCount / recipe.minYield)
    local reagents = {}
    local slot
    for slot = 1, #recipe.reagents do
        local reagent = recipe.reagents[slot]
        local itemID = reagent.itemIDs[1]
        if ignored == nil or not ignored(itemID) then
            table.insert(reagents, { itemID = itemID, count = crafts * reagent.count })
        end
    end
    return reagents
end
