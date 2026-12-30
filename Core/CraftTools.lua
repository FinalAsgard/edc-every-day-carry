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
    -- Every planned recipe counts, even two for one output (a Craft source
    -- and a different Craft into): their holds and notes merge, each tool
    -- and place once per output.
    local holds, notes, drafts, seen = {}, {}, {}, {}
    local order = {}
    local index
    for index = 1, #(crafts or {}) do
        local craft = crafts[index]
        local recipe = type(craft) == "table" and craft.recipe or nil
        if type(recipe) == "table" then
            local note = drafts[craft.itemID]
            if note == nil then
                note = { missing = {}, places = {} }
                drafts[craft.itemID] = note
                seen[craft.itemID] = {}
                table.insert(order, craft.itemID)
            end
            local once = seen[craft.itemID]
            -- A Craft into's other reagents: held at the amount its crafts
            -- take, the bank topping up what the bags lack.
            local held
            for _, held in ipairs(craft.reagents or {}) do
                if (have(held.itemID) or 0) > 0 and not once["reagent:" .. held.itemID] then
                    once["reagent:" .. held.itemID] = true
                    local hold = holds[held.itemID] or { from = {} }
                    holds[held.itemID] = hold
                    table.insert(hold.from, { craftedItemID = craft.itemID, crafts = craft.crafts or 1,
                        perCraft = held.count / (craft.crafts or 1), need = held.count, reagent = true })
                end
            end
            local tools, places = addon.RecipeBook.Requirements(recipe)
            local toolIndex
            for toolIndex = 1, #tools do
                local tool = tools[toolIndex]
                local toolID = tool.itemID
                if toolID == nil and findByName ~= nil then
                    toolID = findByName(tool.name)
                end
                if toolID ~= nil and (have(toolID) or 0) > 0 then
                    if not once["hold:" .. toolID] then
                        once["hold:" .. toolID] = true
                        local hold = holds[toolID] or { from = {} }
                        holds[toolID] = hold
                        table.insert(hold.from, { craftedItemID = craft.itemID, crafts = 1, perCraft = 1, tool = true })
                    end
                elseif not once["missing:" .. tool.name] then
                    once["missing:" .. tool.name] = true
                    table.insert(note.missing, tool.name)
                end
            end
            for toolIndex = 1, #places do
                if not once["place:" .. places[toolIndex]] then
                    once["place:" .. places[toolIndex]] = true
                    table.insert(note.places, places[toolIndex])
                end
            end
        end
    end
    for index = 1, #order do
        local note = drafts[order[index]]
        if #note.missing > 0 or #note.places > 0 then
            notes[order[index]] = note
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
        -- A tool is held at 1. A craft's reagent is held at what the crafts
        -- take ON TOP of what the Kit already needs (bags and bank first:
        -- the craft uses only what is left over), with no top, so what the
        -- bags hold beyond it is not flagged as extra.
        local reagentNeed, reagent = 0, false
        local part
        for _, part in ipairs(hold.from) do
            if part.reagent == true then
                reagent = true
                reagentNeed = reagentNeed + (part.need or 0)
            end
        end
        local target = reagent and math.max(1, reagentNeed) or 1
        if reagent and base ~= nil then
            target = math.max(1, (base.min or 0) + reagentNeed)
        end
        local result
        if base == nil then
            result = { itemID = itemID, min = target, max = reagent and addon.Requirement.UNBOUNDED or target,
                extrasAllowed = reagent, maxMode = "carry",
                minSource = label, maxSource = label, minSourceDerived = true }
        else
            local unbounded = base.max == addon.Requirement.UNBOUNDED
            if base.min >= target and (unbounded or base.max >= target) then
                result = nil
            else
                result = {}
                local field, value
                for field, value in pairs(base) do
                    result[field] = value
                end
                if base.min < target then
                    result.min = target
                    result.minSource = label
                    result.minSourceId = nil
                    result.minEntry = nil
                    result.minSourceDerived = true
                end
                if not unbounded and base.max < target then
                    result.max = target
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
