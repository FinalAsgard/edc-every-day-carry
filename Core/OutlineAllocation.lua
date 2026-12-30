local _, addon = ...

-- Which bag stacks get which outline. Pure.
--
-- Colors: blue is ready, gold is not enough, red is over.
-- For each tracked item:
--   short (fewer than the Carry count)  every stack is gold
--   otherwise, with no maximum (extras allowed)  every stack is blue
--   otherwise stacks are kept largest-first while they still fit under the
--   maximum: kept stacks are blue, the rest red (the excess to leave).
-- Untracked items get nothing. Examples: 4 × 20 against Carry 20 gives one
-- blue and three red; 20 and 5 against 20 marks the 5; 15 against 20 is
-- gold; Limit 5 with 15 and 5 keeps the 5 and marks the 15; Limit 0 is all
-- red.
local OutlineAllocation = {
    GOLD = "gold",
    BLUE = "blue",
    RED = "red",
    -- A bank stack you need more of: drawn blue, marked ">".
    BANK = "bank",
}
addon.OutlineAllocation = OutlineAllocation

function OutlineAllocation.Key(bag, slot)
    return bag .. ":" .. slot
end

-- requirements: from Requirement.Build (itemID -> { min, max }).
-- slots: { { bag, slot, itemID, count }, ... }.
-- Returns key ("bag:slot") -> "gold" | "blue" | "red".
function OutlineAllocation.Allocate(requirements, slots)
    local byItem = {}
    local index
    for index = 1, #(slots or {}) do
        local slot = slots[index]
        if requirements[slot.itemID] ~= nil then
            byItem[slot.itemID] = byItem[slot.itemID] or {}
            table.insert(byItem[slot.itemID], slot)
        end
    end
    local outlines = {}
    local itemID, stacks
    for itemID, stacks in pairs(byItem) do
        local requirement = requirements[itemID]
        local total = 0
        for index = 1, #stacks do
            total = total + stacks[index].count
        end
        if total < requirement.min then
            for index = 1, #stacks do
                outlines[OutlineAllocation.Key(stacks[index].bag, stacks[index].slot)] = OutlineAllocation.GOLD
            end
        else
            -- Fullest first; ties by bag and slot so the choice is stable.
            table.sort(stacks, function(a, b)
                if a.count ~= b.count then
                    return a.count > b.count
                end
                if a.bag ~= b.bag then
                    return a.bag < b.bag
                end
                return a.slot < b.slot
            end)
            local kept = 0
            for index = 1, #stacks do
                local stack = stacks[index]
                local color
                if kept + stack.count <= requirement.max then
                    kept = kept + stack.count
                    color = OutlineAllocation.BLUE
                else
                    color = OutlineAllocation.RED
                end
                outlines[OutlineAllocation.Key(stack.bag, stack.slot)] = color
            end
        end
    end
    return outlines
end

-- The bank's stacks of stored items. storage: itemID -> keep amount;
-- draws (optional): itemID -> what this character's own Kit draws from the
-- bank (kept on top of the keep amount); slots: the bank's stacks as
-- { bag, slot, itemID, count }. An item the bank holds fewer of than its keep
-- amount has every stack gold; otherwise stacks are kept largest-first
-- while they fit within keep + draws and the rest are red (the overage).
-- Returns key ("bag:slot") -> "gold" | "red"; stacks that are just right
-- get nothing. minimum (optional): itemID -> true when the keep amount is
-- only a floor (explicit Bank): such an item is never red.
function OutlineAllocation.AllocateBank(storage, draws, slots, minimum)
    local byItem = {}
    local index
    for index = 1, #(slots or {}) do
        local slot = slots[index]
        if storage[slot.itemID] ~= nil and (slot.count or 0) > 0 then
            byItem[slot.itemID] = byItem[slot.itemID] or {}
            table.insert(byItem[slot.itemID], slot)
        end
    end
    local outlines = {}
    local itemID, stacks
    for itemID, stacks in pairs(byItem) do
        local keep = storage[itemID]
        local total = 0
        for index = 1, #stacks do
            total = total + stacks[index].count
        end
        if total < keep then
            for index = 1, #stacks do
                outlines[OutlineAllocation.Key(stacks[index].bag, stacks[index].slot)] = OutlineAllocation.GOLD
            end
        elseif not (minimum ~= nil and minimum[itemID]) then
            local allowed = keep + ((draws or {})[itemID] or 0)
            table.sort(stacks, function(a, b)
                if a.count ~= b.count then
                    return a.count > b.count
                end
                if a.bag ~= b.bag then
                    return a.bag < b.bag
                end
                return a.slot < b.slot
            end)
            local kept = 0
            for index = 1, #stacks do
                local stack = stacks[index]
                if kept + stack.count <= allowed then
                    kept = kept + stack.count
                else
                    outlines[OutlineAllocation.Key(stack.bag, stack.slot)] = OutlineAllocation.RED
                end
            end
        end
    end
    return outlines
end

-- The corner marker for an outline: "+" need more (short), "−" carry fewer
-- (excess), ">" move it over (a bank stack you need), nil otherwise.
function OutlineAllocation.Marker(color)
    if color == OutlineAllocation.GOLD then
        return "+"
    elseif color == OutlineAllocation.RED then
        return "−"
    elseif color == OutlineAllocation.BANK then
        return ">"
    end
    return nil
end
