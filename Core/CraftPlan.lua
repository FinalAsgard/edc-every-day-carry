local _, addon = ...

-- The Craft N button's decisions, pure: how many crafts the reagents in the
-- bags allow, whether the button may show at all (the capability gate) and
-- when a click must stop. The adapter (CraftButton) reads the game and calls
-- the craft; nothing here touches it.
--
-- Capability gate: the button shows only when this client exposes the craft
-- call AND the client is one where crafting is enabled (Retail and Forever; the
-- Forever probe showed C_TradeSkillUI.CraftRecipe there), the
-- profession window is open, and the recipe belongs to the open profession.
local CraftPlan = {
    -- Clients where the craft call is trusted (Forever's probe confirmed
    -- C_TradeSkillUI.CraftRecipe; its numAvailable is nil, so MaxCrafts counts
    -- the bags).
    ENABLED_CLIENTS = { retail = true, forever = true },
    STOP_COMBAT = "in combat",
    STOP_CLOSED = "the profession window is closed",
    STOP_PROFESSION = "the recipe is not in the open profession",
}
addon.CraftPlan = CraftPlan

-- Whether the client's trade-skill API has the craft call
-- (C_TradeSkillUI.CraftRecipe(recipeID, count)).
function CraftPlan.CallAvailable(api)
    return type(api) == "table" and type(api.CraftRecipe) == "function"
end

-- Whether crafting is on for this client: the call exists and the client is
-- enabled.
function CraftPlan.Enabled(callAvailable, clientId)
    return callAvailable == true and CraftPlan.ENABLED_CLIENTS[clientId] == true
end

-- The profession key whose cache holds `recipeID` as the recipe for
-- `itemID`, or nil.
function CraftPlan.ProfessionOf(cache, itemID, recipeID)
    if type(cache) ~= "table" then
        return nil
    end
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
        if type(recipe) == "table" and recipe.recipeID == recipeID then
            return keys[index]
        end
    end
    return nil
end

-- How many crafts the bags' reagents allow. numAvailable (the client's own
-- count, when it is a number) wins; otherwise it is computed from the recipe:
-- for each reagent slot the sum of its item IDs in the bags divided by the
-- amount per craft, the smallest across slots. have(itemID) -> bag count.
-- A recipe with no reagents can't be capped, so it allows none.
function CraftPlan.MaxCrafts(recipe, have, numAvailable)
    if type(numAvailable) == "number" then
        return math.max(0, math.floor(numAvailable))
    end
    if type(recipe) ~= "table" or type(recipe.reagents) ~= "table" or #recipe.reagents == 0 then
        return 0
    end
    local most
    local slot
    for slot = 1, #recipe.reagents do
        local reagent = recipe.reagents[slot]
        -- A slot with no usable count or items can't be capped: none craftable.
        if type(reagent) ~= "table" or type(reagent.count) ~= "number" or reagent.count <= 0
            or type(reagent.itemIDs) ~= "table"
        then
            return 0
        end
        local held = 0
        local index
        for index = 1, #reagent.itemIDs do
            held = held + (have(reagent.itemIDs[index]) or 0)
        end
        local crafts = math.floor(held / reagent.count)
        if most == nil or crafts < most then
            most = crafts
        end
    end
    return math.max(0, most or 0)
end

-- The crafts that make `items` of the item: each craft yields at least
-- minYield, so it is the items divided by that, rounded up (the Supply tab
-- counts items; the craft call counts crafts).
function CraftPlan.CraftsFor(items, minYield)
    if type(items) ~= "number" or items <= 0 then
        return 0
    end
    local yield = type(minYield) == "number" and minYield >= 1 and minYield or 1
    return math.ceil(items / yield)
end

-- Whether the button may show: { enabled, windowOpen, openProfession,
-- recipeProfession }. Returns true, or false and why.
function CraftPlan.Gate(options)
    if options.enabled ~= true then
        return false, "unsupported"
    end
    if options.windowOpen ~= true then
        return false, CraftPlan.STOP_CLOSED
    end
    if options.openProfession == nil or options.recipeProfession == nil
        or options.openProfession ~= options.recipeProfession
    then
        return false, CraftPlan.STOP_PROFESSION
    end
    return true
end

-- How many crafts the bags allow once `reserved` (itemID -> bag items
-- spoken for elsewhere) is kept back, or nil when the recipe uses none of
-- it. Always counts the bags: the client's numAvailable can't leave stock out.
function CraftPlan.ReservedCap(recipe, have, reserved)
    if type(reserved) ~= "table" or type(recipe) ~= "table" or type(recipe.reagents) ~= "table" then
        return nil
    end
    local touched = false
    local slot
    for slot = 1, #recipe.reagents do
        local reagent = recipe.reagents[slot]
        local index
        for index = 1, #(type(reagent) == "table" and type(reagent.itemIDs) == "table" and reagent.itemIDs or {}) do
            if (reserved[reagent.itemIDs[index]] or 0) > 0 then
                touched = true
            end
        end
    end
    if not touched then
        return nil
    end
    return CraftPlan.MaxCrafts(recipe, function(itemID)
        return math.max(0, (have(itemID) or 0) - (reserved[itemID] or 0))
    end)
end

-- The button for one row, or nil when it must not show (gate closed, nothing
-- wanted, or the reagents allow none, which is how it vanishes at 0).
-- options: the Gate fields plus wanted (crafts still needed), recipe, have,
-- numAvailable, reserved (optional: itemID -> bag items the craft must leave,
-- ReservedCap).
-- Returns { count (the capped number the click crafts), wanted, capped, text }.
function CraftPlan.Offer(options)
    if not CraftPlan.Gate(options) then
        return nil
    end
    local wanted = options.wanted or 0
    if wanted <= 0 then
        return nil
    end
    local cap = CraftPlan.MaxCrafts(options.recipe, options.have, options.numAvailable)
    local reservedCap = CraftPlan.ReservedCap(options.recipe, options.have, options.reserved)
    if reservedCap ~= nil then
        cap = math.min(cap, reservedCap)
    end
    local count = math.min(wanted, cap)
    if count <= 0 then
        return nil
    end
    local capped = count < wanted
    return { count = count, wanted = wanted, capped = capped,
        text = capped and ("Craft " .. count .. " of " .. wanted) or ("Craft " .. count) }
end

-- Why a click must not craft, or nil: { enabled, inCombat, windowOpen,
-- openProfession, recipeProfession }.
function CraftPlan.Stop(options)
    if options.enabled ~= true then
        return "unsupported"
    end
    if options.inCombat == true then
        return CraftPlan.STOP_COMBAT
    end
    local ok, reason = CraftPlan.Gate(options)
    if not ok then
        return reason
    end
    return nil
end
