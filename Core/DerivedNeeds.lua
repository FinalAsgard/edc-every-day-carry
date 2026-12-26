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
-- "known" derive anything. A derived reagent whose own source is Craft (self)
-- is crafted like any other Craft (self) item: its shortfall is
--   (its list min, or 0) + its derived need - (bags + bank)
-- and its crafts derive their own reagents, pass after pass until nothing
-- changes (at most MAX_PASSES; a reagent that would feed back into its own
-- crafts still shows its need but never derives again). Each craft carries
-- `depth`: 0 for a list or Supply item, 1 + the deepest item it is a reagent
-- for otherwise. Optional and finishing reagents never reach the recipe
-- cache, so they never appear.
--
-- Retail quality ranks: a reagent slot lists every rank's item ID. The need
-- sits on the slot's first ID, and every other rank carried in the bags
-- counts toward it.
local DerivedNeeds = {
    CRAFT_PREFIX = "Craft: ",
}
addon.DerivedNeeds = DerivedNeeds

-- Passes Build makes at most. Each pass reaches one more level of crafted
-- reagents; real chains stop at 2 or 3, and the cap keeps a strange recipe
-- graph from looping forever.
DerivedNeeds.MAX_PASSES = 5

local function sameCounts(a, b)
    local key, value
    for key, value in pairs(a) do
        if b[key] ~= value then
            return false
        end
    end
    for key, value in pairs(b) do
        if a[key] ~= value then
            return false
        end
    end
    return true
end

-- One derivation pass. extraOwn / extraSupply: itemID -> what the previous
-- pass's crafts need of it (own kit / alts' crafts), added to its list min
-- when it is Craft (self) itself. ancestors: itemID -> set of the crafted
-- items it is (transitively) a reagent for, from the previous pass. Returns
-- crafts, derived, and the next pass's extraOwn, extraSupply, ancestors and
-- depths. A derived need only crafts when the reagent's own source is Craft
-- (self): the "no source means Craft (self)" rule is for Supply rows only.
local function derivePass(options, extraOwn, extraSupply, ancestors, depths)
    local requirements = options.requirements or {}
    local carried = options.carried or function()
        return 0
    end
    local ignored = options.ignored or function()
        return false
    end
    local supply = options.supply or {}
    local crafts, gross, grossSupply, ranks = {}, {}, {}, {}
    local cyclicOwn, cyclicSupply = {}, {}
    -- Ancestors only grow from pass to pass, so a cycle once found stays a
    -- cycle (otherwise two listed items that use each other flip between
    -- two answers until the pass cap).
    local nextAncestors, nextDepths = {}, {}
    local known, set
    for known, set in pairs(ancestors) do
        local copy = {}
        local ancestor
        for ancestor in pairs(set) do
            copy[ancestor] = true
        end
        nextAncestors[known] = copy
    end
    local derived = {}
    local keys, seen = {}, {}
    local itemID
    local function add(id)
        if not seen[id] then
            seen[id] = true
            table.insert(keys, id)
        end
    end
    for itemID in pairs(requirements) do
        add(itemID)
    end
    for itemID in pairs(supply) do
        add(itemID)
    end
    for itemID in pairs(extraOwn) do
        add(itemID)
    end
    for itemID in pairs(extraSupply) do
        add(itemID)
    end
    table.sort(keys)
    local index
    for index = 1, #keys do
        itemID = keys[index]
        local requirement = requirements[itemID]
        local listMin = requirement ~= nil and math.max(0, requirement.min) or 0
        local ownNeed = listMin + (extraOwn[itemID] or 0)
        local derivedSupply = extraSupply[itemID] or 0
        local craftSelf = (ownNeed > 0 or derivedSupply > 0) and options.isCraftSelf(itemID) == true
        local own = ownNeed > 0 and craftSelf
        local forAlts = (supply[itemID] or 0) > 0 and options.supplyEligible ~= nil
            and options.supplyEligible(itemID) == true
        local stock = (own or forAlts or (craftSelf and derivedSupply > 0)) and (options.stock(itemID) or 0) or 0
        local shortfall = own and math.max(0, ownNeed - stock) or 0
        -- What the alts' crafts need of it past this character's own need,
        -- less the stock left over once the own need is covered.
        -- Stock the Supply rows already send to the alts (or count against
        -- their crafts) is spoken for too.
        local sent = craftSelf and derivedSupply > 0 and (options.supplySent or {})[itemID] or 0
        local supplyShortfall = craftSelf and math.max(0, ownNeed + sent + derivedSupply - stock)
            - math.max(0, ownNeed + sent - stock) or 0
        local altCount = (forAlts and supply[itemID] or 0) + supplyShortfall
        if own or altCount > 0 then
            local status, recipe, extra = options.recipe(itemID)
            local entry = { shortfall = shortfall, crafts = 0, ownCrafts = 0, supplyCrafts = 0, status = status,
                depth = depths[itemID] or 0 }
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
                local myAncestors = ancestors[itemID] or {}
                local slot
                for slot = 1, #recipe.reagents do
                    local reagent = recipe.reagents[slot]
                    local key = reagent.itemIDs[1]
                    if not ignored(key) then
                        local perCraft = reagent.count
                        local ownPart, supplyPart = entry.ownCrafts * perCraft, entry.supplyCrafts * perCraft
                        gross[key] = (gross[key] or 0) + ownPart
                        grossSupply[key] = (grossSupply[key] or 0) + supplyPart
                        if key == itemID or myAncestors[key] then
                            -- A cycle: the need still shows, but it never
                            -- feeds back into the reagent's own crafts.
                            cyclicOwn[key] = (cyclicOwn[key] or 0) + ownPart
                            cyclicSupply[key] = (cyclicSupply[key] or 0) + supplyPart
                        else
                            local set = nextAncestors[key] or {}
                            nextAncestors[key] = set
                            set[itemID] = true
                            local ancestor
                            for ancestor in pairs(myAncestors) do
                                set[ancestor] = true
                            end
                            nextDepths[key] = math.max(nextDepths[key] or 0, entry.depth + 1)
                        end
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
    -- What the next pass adds to each reagent's own need: its derived need,
    -- less any part that only a cycle asks for.
    local nextOwn, nextSupply = {}, {}
    local need
    for key, need in pairs(derived) do
        local ownPart = math.max(0, (need.own or 0) - (cyclicOwn[key] or 0))
        local supplyPart = math.max(0, (need.supply or 0) - (cyclicSupply[key] or 0))
        if ownPart > 0 then
            nextOwn[key] = ownPart
        end
        if supplyPart > 0 then
            nextSupply[key] = supplyPart
        end
    end
    return crafts, derived, nextOwn, nextSupply, nextAncestors, nextDepths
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
--   supplySent    itemID -> how much of this character's stock the Supply
--                 rows already hand to the alts (optional): it can't also
--                 cover the reagents of the alts' crafts.
-- Returns {
--   crafts  = { [craftedItemID] = { shortfall, crafts, status, professionName,
--               professionNames, ownCrafts, supplyCrafts, depth } },
--   derived = { [reagentItemID] = { count, own, supply, from = { {
--               craftedItemID, crafts, perCraft } } } },
-- `own` is the part this character's own kit needs and `supply` the part
-- only the alts' crafts need: the glow counts `own` alone.
-- }
function DerivedNeeds.Build(options)
    local extraOwn, extraSupply, ancestors, depths = {}, {}, {}, {}
    local crafts, derived
    local pass
    for pass = 1, DerivedNeeds.MAX_PASSES do
        local nextOwn, nextSupply, nextAncestors, nextDepths
        crafts, derived, nextOwn, nextSupply, nextAncestors, nextDepths =
            derivePass(options, extraOwn, extraSupply, ancestors, depths)
        -- Settled once the needs and the depths stop changing: equal needs
        -- can still leave a deeper intermediate at a stale depth, and the
        -- depths order the Craft button.
        if sameCounts(nextOwn, extraOwn) and sameCounts(nextSupply, extraSupply)
            and sameCounts(nextDepths, depths) then
            break
        end
        -- Every pass starts over from the lists: nothing from a stale pass
        -- is added twice.
        extraOwn, extraSupply, ancestors, depths = nextOwn, nextSupply, nextAncestors, nextDepths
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
