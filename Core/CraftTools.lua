local _, addon = ...

-- What a planned craft needs besides its reagents, pure: the tools it
-- carries (Flint and Tinder, a Mining Pick) and the places it stands at
-- (Anvil, Forge). A planned craft is a Craft source need, a storage craft
-- or a Craft into.
--
--   * A tool the character has (bags or bank) is held like a need of 1: it is
--     not stashed or sent to its disposition, even when a list limits it (a
--     limit of 0 reads as 1). The hold lives only in the requirements built
--     for the current plan, so once no craft needs the tool its normal rules
--     apply with no other logic. A tool in the bank only is a shortfall of 1,
--     so the bank's Take errand withdraws it.
--   * A tool in neither bags nor bank is never a shortfall to buy: the craft
--     row says "Needs <tool>".
--   * Places are a hint on the craft row ("Needs: Anvil"), never a need, an
--     errand or a shortfall.
local CraftTools = {}
addon.CraftTools = CraftTools

-- crafts: { { itemID (what is crafted), recipe (RecipeBook shape, with
-- tools and places) } ... }. have(itemID) -> bags + bank. Returns
--   holds { [toolItemID] = { from = { { craftedItemID, crafts, perCraft,
--           tool = true } ... } } }
--   notes { [craftedItemID] = { missing = { tool names }, places = { names } } }
-- findByName(name) (optional) -> the item ID of a tool scanned without one,
-- looked up among what the character has. A tool whose ID is still unknown
-- is not in the bags or bank, so it is reported missing.
function CraftTools.Plan(crafts, have, findByName)
    local holds, notes, seen = {}, {}, {}
    local index
    for index = 1, #(crafts or {}) do
        local craft = crafts[index]
        local recipe = type(craft) == "table" and craft.recipe or nil
        if type(recipe) == "table" and not seen[craft.itemID] then
            seen[craft.itemID] = true
            local tools, places = addon.RecipeBook.Requirements(recipe)
            local note = { missing = {}, places = {} }
            local toolIndex
            for toolIndex = 1, #tools do
                local tool = tools[toolIndex]
                local toolID = tool.itemID
                if toolID == nil and findByName ~= nil then
                    toolID = findByName(tool.name)
                end
                if toolID ~= nil and (have(toolID) or 0) > 0 then
                    local hold = holds[toolID] or { from = {} }
                    holds[toolID] = hold
                    table.insert(hold.from, { craftedItemID = craft.itemID, crafts = 1, perCraft = 1, tool = true })
                else
                    table.insert(note.missing, tool.name)
                end
            end
            for toolIndex = 1, #places do
                table.insert(note.places, places[toolIndex])
            end
            if #note.missing > 0 or #note.places > 0 then
                notes[craft.itemID] = note
            end
        end
    end
    return { holds = holds, notes = notes }
end

-- The requirements with each held tool needing at least 1: min and a bounded
-- max rise to 1 (nothing else changes, an existing need of 1 or more stands).
-- A tool on no list becomes "carry 1". Returns a new table.
function CraftTools.Hold(requirements, holds, nameOf)
    local merged = {}
    local itemID, requirement
    for itemID, requirement in pairs(requirements or {}) do
        merged[itemID] = requirement
    end
    local hold
    for itemID, hold in pairs(holds or {}) do
        local base = merged[itemID]
        local label = addon.DerivedNeeds.Label(hold.from, nameOf)
        local result
        if base == nil then
            result = { itemID = itemID, min = 1, max = 1, extrasAllowed = false, maxMode = "carry",
                minSource = label, maxSource = label, minSourceDerived = true }
        else
            local unbounded = base.max == addon.Requirement.UNBOUNDED
            if base.min >= 1 and (unbounded or base.max >= 1) then
                result = nil
            else
                result = {}
                local field, value
                for field, value in pairs(base) do
                    result[field] = value
                end
                if base.min < 1 then
                    result.min = 1
                    result.minSource = label
                    result.minSourceId = nil
                    result.minEntry = nil
                    result.minSourceDerived = true
                end
                if not unbounded and base.max < 1 then
                    result.max = 1
                end
            end
        end
        if result ~= nil then
            result.derived = hold.from
            merged[itemID] = result
        end
    end
    return merged
end

-- "Needs Flint and Tinder, Mining Pick", or nil when no tool is missing.
function CraftTools.MissingText(note)
    if type(note) ~= "table" or #(note.missing or {}) == 0 then
        return nil
    end
    return "Needs " .. table.concat(note.missing, ", ")
end

-- "Needs: Anvil, Forge", or nil when the recipe stands at no place.
function CraftTools.PlaceText(note)
    if type(note) ~= "table" or #(note.places or {}) == 0 then
        return nil
    end
    return "Needs: " .. table.concat(note.places, ", ")
end
