local _, addon = ...

-- The recipe cache: what this character's professions can craft, as read
-- from the profession window by the adapters. Saved in characters[key].recipes:
--   profession key -> { name, scannedAt, stale, recipes = {
--       [craftedItemID] = { recipeID, minYield, reagents = { { itemIDs = { ... }, count } } } } }
-- `itemIDs` holds more than one ID only where a reagent slot accepts several
-- quality ranks. A recipe may also carry its requirements: `tools` ({ { name,
-- itemID or nil } ... }, items carried) and `places` ({ name ... }, a spell
-- focus or area, never carried). Recipes saved before requirements existed
-- have neither and read as none until the next scan. Pure: no game calls.
--
-- A scan, in the one normalized form every reader produces:
--   { key = "165", name = "Leatherworking", recipes = { { itemID, recipeID, minYield, reagents } } }
local RecipeBook = {}
addon.RecipeBook = RecipeBook

local function isWhole(value)
    return type(value) == "number" and value >= 1 and value == math.floor(value)
end

-- The well-formed tools and places of a recipe entry (each a list, or nil
-- when empty): tools need a name; itemID is kept only when it is whole.
function RecipeBook.CleanRequirements(tools, places)
    local keptTools, keptPlaces = {}, {}
    local index
    for index = 1, #(type(tools) == "table" and tools or {}) do
        local tool = tools[index]
        if type(tool) == "table" and type(tool.name) == "string" and tool.name ~= "" then
            table.insert(keptTools, { name = tool.name, itemID = isWhole(tool.itemID) and tool.itemID or nil })
        end
    end
    for index = 1, #(type(places) == "table" and places or {}) do
        if type(places[index]) == "string" and places[index] ~= "" then
            table.insert(keptPlaces, places[index])
        end
    end
    return #keptTools > 0 and keptTools or nil, #keptPlaces > 0 and keptPlaces or nil
end

-- The tools and places of a recipe from Lookup, each an empty list when none.
function RecipeBook.Requirements(recipe)
    recipe = type(recipe) == "table" and recipe or {}
    return recipe.tools or {}, recipe.places or {}
end

local function wellFormedReagents(reagents)
    if type(reagents) ~= "table" or #reagents == 0 then
        return nil
    end
    local kept = {}
    local index
    for index = 1, #reagents do
        local reagent = reagents[index]
        if type(reagent) ~= "table" or type(reagent.count) ~= "number" or reagent.count <= 0
            or type(reagent.itemIDs) ~= "table"
        then
            return nil
        end
        local itemIDs = {}
        local slot
        for slot = 1, #reagent.itemIDs do
            if not isWhole(reagent.itemIDs[slot]) then
                return nil
            end
            table.insert(itemIDs, reagent.itemIDs[slot])
        end
        if #itemIDs == 0 then
            return nil
        end
        table.insert(kept, { itemIDs = itemIDs, count = reagent.count })
    end
    return kept
end

-- A recipe entry (without its crafted item), or nil when it can't be trusted:
-- a whole recipe ID, a positive yield and well-formed reagents.
local function wellFormedRecipe(recipe)
    if type(recipe) ~= "table" or not isWhole(recipe.recipeID) or type(recipe.minYield) ~= "number"
        or recipe.minYield <= 0
    then
        return nil
    end
    local reagents = wellFormedReagents(recipe.reagents)
    if reagents == nil then
        return nil
    end
    local kept = { recipeID = recipe.recipeID, minYield = recipe.minYield, reagents = reagents }
    local tools, places = RecipeBook.CleanRequirements(recipe.tools, recipe.places)
    kept.tools, kept.places = tools, places
    return kept
end

-- Whether `candidate` beats `current` when two recipes make one item: the
-- highest minimum yield, then the lowest recipe ID.
local function better(candidate, current)
    if current == nil then
        return true
    end
    if candidate.minYield ~= current.minYield then
        return candidate.minYield > current.minYield
    end
    return candidate.recipeID < current.recipeID
end

-- Replaces the scanned profession's entries as a whole (so recipes that are
-- gone drop out), seen at `now`. Returns false for a scan with no usable key.
function RecipeBook.Record(cache, scan, now)
    if type(cache) ~= "table" or type(scan) ~= "table" or type(scan.key) ~= "string" or scan.key == "" then
        return false
    end
    local recipes = {}
    local index
    for index = 1, #(type(scan.recipes) == "table" and scan.recipes or {}) do
        local entry = scan.recipes[index]
        local recipe = type(entry) == "table" and isWhole(entry.itemID) and wellFormedRecipe(entry) or nil
        if recipe ~= nil and better(recipe, recipes[entry.itemID]) then
            recipes[entry.itemID] = recipe
        end
    end
    cache[scan.key] = {
        name = type(scan.name) == "string" and scan.name or scan.key,
        scannedAt = now,
        recipes = recipes,
    }
    return true
end

function RecipeBook.Forget(cache, professionKey)
    if type(cache) == "table" and cache[professionKey] ~= nil then
        cache[professionKey] = nil
        return true
    end
    return false
end

-- Dev testing: empties the cache in place (the scanner holds the same table),
-- so every profession reads as unscanned. Returns how many it dropped.
function RecipeBook.Clear(cache)
    local keys = {}
    local key
    for key in pairs(type(cache) == "table" and cache or {}) do
        table.insert(keys, key)
    end
    for _, key in ipairs(keys) do
        cache[key] = nil
    end
    return #keys
end

-- Clears the recipe cache of every character in `characters` (and nothing
-- else about them). Returns the professions dropped and the characters seen.
function RecipeBook.ClearAll(characters)
    local dropped, seen = 0, 0
    local _, character
    for _, character in pairs(type(characters) == "table" and characters or {}) do
        if type(character) == "table" and type(character.recipes) == "table" then
            dropped = dropped + RecipeBook.Clear(character.recipes)
            seen = seen + 1
        end
    end
    return dropped, seen
end

-- Keeps the cache but rescans that profession the next time it's opened.
function RecipeBook.MarkStale(cache, professionKey)
    if type(cache) == "table" and type(cache[professionKey]) == "table" then
        cache[professionKey].stale = true
    end
end

function RecipeBook.IsStale(cache, professionKey)
    return type(cache) == "table" and type(cache[professionKey]) == "table" and cache[professionKey].stale == true
end

function RecipeBook.Scanned(cache, professionKey)
    return type(cache) == "table" and type(cache[professionKey]) == "table"
end

-- Looks up how this character makes `itemID`.
--   cache        the character's recipes
--   professions  the character's professions, { { key, name } ... }, or nil
--                when they can't be read
--   available    false when this client can't read recipes at all
-- Returns status, recipe, extra:
--   "known"       recipe, and the profession's name
--   "unscanned"   nil, and the names of the professions not read yet
--   "unknown"     every profession read and none makes this item
--   "unavailable" this client can't read recipes
-- When more than one recipe makes an item, the highest minimum yield wins,
-- then the lowest recipe ID.
function RecipeBook.Lookup(cache, itemID, professions, available)
    if available == false then
        return "unavailable"
    end
    cache = type(cache) == "table" and cache or {}
    local best, bestProfession
    local keys = {}
    local key
    for key in pairs(cache) do
        table.insert(keys, key)
    end
    table.sort(keys)
    local index
    for index = 1, #keys do
        local profession = cache[keys[index]]
        local recipe = type(profession) == "table" and type(profession.recipes) == "table"
            and profession.recipes[itemID] or nil
        if recipe ~= nil and better(recipe, best) then
            best, bestProfession = recipe, profession.name
        end
    end
    if best ~= nil then
        return "known", best, bestProfession
    end
    if type(professions) ~= "table" then
        return "unscanned", nil, {}
    end
    local unscanned = {}
    for index = 1, #professions do
        local profession = professions[index]
        if type(profession) == "table" and cache[profession.key] == nil then
            table.insert(unscanned, profession.name or profession.key)
        end
    end
    if #unscanned > 0 then
        return "unscanned", nil, unscanned
    end
    return "unknown"
end

-- The recipes in `cache` that use `itemID` as a reagent: { { itemID (what
-- it makes), recipeID, perCraft (how many of itemID one craft takes),
-- minYield, profession (name), tools, places } ... }, by crafted item ID. When a recipe
-- lists the item in more than one slot, the counts add up.
function RecipeBook.ByReagent(cache, itemID)
    local found = {}
    local keys = {}
    local key
    for key in pairs(type(cache) == "table" and cache or {}) do
        table.insert(keys, key)
    end
    table.sort(keys)
    local index
    for index = 1, #keys do
        local profession = cache[keys[index]]
        local recipes = type(profession) == "table" and type(profession.recipes) == "table"
            and profession.recipes or {}
        local crafted, recipe
        for crafted, recipe in pairs(recipes) do
            local perCraft = 0
            local slot
            for slot = 1, #(recipe.reagents or {}) do
                local reagent = recipe.reagents[slot]
                local choice
                for choice = 1, #reagent.itemIDs do
                    if reagent.itemIDs[choice] == itemID then
                        perCraft = perCraft + reagent.count
                        break
                    end
                end
            end
            local current = found[crafted]
            if perCraft > 0 and (current == nil or better(recipe, current)) then
                found[crafted] = { itemID = crafted, recipeID = recipe.recipeID, perCraft = perCraft,
                    minYield = recipe.minYield, profession = profession.name, tools = recipe.tools,
                    places = recipe.places, reagents = recipe.reagents }
            end
        end
    end
    local list = {}
    for _, key in pairs(found) do
        table.insert(list, key)
    end
    table.sort(list, function(a, b)
        return a.itemID < b.itemID
    end)
    return list
end

-- How many crafts it takes to use `surplus` reagents at `perCraft` each,
-- rounding up (the shortfall is borrowed from the bank). 0 for no surplus.
function RecipeBook.CraftCount(surplus, perCraft)
    if type(surplus) ~= "number" or type(perCraft) ~= "number" or surplus <= 0 or perCraft <= 0 then
        return 0
    end
    return math.ceil(surplus / perCraft)
end

-- The craft for `surplus` bag reagents at `perCraft` each, planned on the
-- pool (the bank as last seen + the bag surplus) against the item's storage
-- amount `keep`. over = pool - keep; with over <= 0 nothing is crafted and
-- the surplus tops up the bank (stash). Otherwise N = ceil(over / perCraft)
-- and the bank ends at pool - N x perCraft: the bags' surplus beyond
-- N x perCraft is stashed, a shortfall is taken (borrow), never both.
-- Without a storage amount or a seen bank: N = ceil(surplus / perCraft),
-- covered only when that needs no borrow.
-- Returns { count (N), borrow (the Take), stash, covered }; covered is
-- false when the Take is more than the bank holds of its storage amount,
-- and then nothing is crafted.
function RecipeBook.Borrow(surplus, perCraft, keep, bank)
    if type(surplus) ~= "number" or type(perCraft) ~= "number" or surplus <= 0 or perCraft <= 0 then
        return { count = 0, borrow = 0, stash = 0, covered = false }
    end
    if type(keep) ~= "number" or type(bank) ~= "number" then
        local count = RecipeBook.CraftCount(surplus, perCraft)
        local borrow = count * perCraft - surplus
        return { count = count, borrow = borrow, stash = 0, covered = borrow == 0 }
    end
    local over = bank + surplus - keep
    if over <= 0 then
        return { count = 0, borrow = 0, stash = surplus, covered = true }
    end
    local count = math.ceil(over / perCraft)
    local diff = surplus - count * perCraft
    local take = math.max(0, -diff)
    local lendable = math.max(0, math.min(keep, bank))
    return { count = count, borrow = take, stash = math.max(0, diff), covered = take <= lendable }
end

-- What `crafts` crafts of a recipe take besides `itemID` (the reagent being
-- crafted from, which Borrow accounts for): one { itemIDs, count (crafts x
-- per craft) } per other reagent slot, in the recipe's order. A slot whose
-- first item `ignored(itemID)` says is ignored on the recipes list is left
-- out.
function RecipeBook.OtherReagents(reagents, itemID, crafts, ignored)
    local others = {}
    if type(reagents) ~= "table" or type(crafts) ~= "number" or crafts <= 0 then
        return others
    end
    local slot
    for slot = 1, #reagents do
        local reagent = reagents[slot]
        local own = false
        local choice
        for choice = 1, #reagent.itemIDs do
            if reagent.itemIDs[choice] == itemID then
                own = true
            end
        end
        if not own and not (ignored ~= nil and ignored(reagent.itemIDs[1])) then
            table.insert(others, { itemIDs = reagent.itemIDs, count = crafts * reagent.count })
        end
    end
    return others
end

-- Whether the bags and bank hold `others` (OtherReagents) beyond what is
-- spoken for. bags(itemID), bank(itemID) -> counts; spoken(itemID)
-- (optional) -> bag + bank items other plans need (the Kit, storage, the
-- alts' Supply), never the craft's to use. Returns
--   holds   { { itemID, count } ... } what each slot's free stock covers,
--           bag stock first across the slot's items (the bank tops up the
--           rest)
--   missing { { itemID (the slot's first), short } ... } slots the free
--           stock can't cover
-- A slot taking several item IDs (quality ranks) counts them all.
function RecipeBook.CoverOthers(others, bags, bank, spoken)
    local holds, missing = {}, {}
    local slot
    for slot = 1, #(others or {}) do
        local other = others[slot]
        local free, inBags = {}, {}
        local total = 0
        local choice
        for choice = 1, #other.itemIDs do
            local itemID = other.itemIDs[choice]
            local held = bags(itemID) or 0
            free[choice] = math.max(0, held + (bank(itemID) or 0) - (spoken ~= nil and spoken(itemID) or 0))
            inBags[choice] = math.min(free[choice], held)
            total = total + free[choice]
        end
        if total < other.count then
            table.insert(missing, { itemID = other.itemIDs[1], short = other.count - total })
        else
            local remaining = other.count
            local taken = {}
            local pass
            for pass = 1, 2 do
                for choice = 1, #other.itemIDs do
                    local room = (pass == 1 and inBags[choice] or free[choice]) - (taken[choice] or 0)
                    local take = math.min(remaining, math.max(0, room))
                    if take > 0 then
                        taken[choice] = (taken[choice] or 0) + take
                        remaining = remaining - take
                    end
                end
            end
            for choice = 1, #other.itemIDs do
                if (taken[choice] or 0) > 0 then
                    table.insert(holds, { itemID = other.itemIDs[choice], count = taken[choice] })
                end
            end
        end
    end
    return holds, missing
end

-- "Need 2 more Heavy Silk Thread to craft" (several: "Need 2 more A, 1 more
-- B to craft"), or nil when nothing is missing. nameOf(itemID) names them.
function RecipeBook.MissingText(missing, nameOf)
    if type(missing) ~= "table" or #missing == 0 then
        return nil
    end
    local parts = {}
    local index
    for index = 1, #missing do
        local name = nameOf ~= nil and nameOf(missing[index].itemID) or nil
        parts[index] = missing[index].short .. " more " .. tostring(name or ("item " .. tostring(missing[index].itemID)))
    end
    return "Need " .. table.concat(parts, ", ") .. " to craft"
end

-- A repaired copy of a saved cache: only well-formed professions and recipe
-- entries (positive yields, positive reagent counts, at least one item ID).
function RecipeBook.Repair(cache)
    local repaired = {}
    if type(cache) ~= "table" then
        return repaired
    end
    local key, profession
    for key, profession in pairs(cache) do
        if type(key) == "string" and key ~= "" and type(profession) == "table" then
            local recipes = {}
            local itemID, recipe
            for itemID, recipe in pairs(type(profession.recipes) == "table" and profession.recipes or {}) do
                local kept = isWhole(itemID) and wellFormedRecipe(recipe) or nil
                if kept ~= nil then
                    recipes[itemID] = kept
                end
            end
            repaired[key] = {
                name = type(profession.name) == "string" and profession.name or key,
                scannedAt = type(profession.scannedAt) == "number" and profession.scannedAt or nil,
                stale = profession.stale == true or nil,
                recipes = recipes,
            }
        end
    end
    return repaired
end
