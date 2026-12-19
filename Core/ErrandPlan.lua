local _, addon = ...

-- The moves behind each errand button, and the button's words. Pure, so
-- every count is testable; ErrandRunner carries the moves out.
--
-- A move is { itemID, bag, slot, count, split }: take `count` from the
-- stack in bag/slot, the whole stack when `split` is false, or split
-- `count` off it when true (exact counts).
--
-- Bank (this issue):
--   stash  every extra whose action is Bank, from the bags. Small stacks go
--          first and whole while they fit, so the big stacks stay; the rest
--          is split off.
--   take   each shortfall, as far as this character's bank holds it. Big
--          stacks go first, whole while they don't cover what's left; the
--          rest is split off the next one (12 from 20 and 5: 12 off the 20).
local ErrandPlan = {
    LABELS = { stash = "Stash", take = "Take" },
    BUSY = { stash = "Stashing…", take = "Taking…" },
    FULL = { stash = "Bank full", take = "Bags full" },
}
addon.ErrandPlan = ErrandPlan

-- slots: { { bag, slot, itemID, count }, ... } -> itemID -> its stacks.
local function stacksByItem(slots, skip)
    local byItem = {}
    local index
    for index = 1, #(slots or {}) do
        local slot = slots[index]
        if type(slot.itemID) == "number" and (slot.count or 0) > 0 and not (skip ~= nil and skip(slot)) then
            byItem[slot.itemID] = byItem[slot.itemID] or {}
            table.insert(byItem[slot.itemID], slot)
        end
    end
    return byItem
end

-- Moves `wanted` of an item out of `stacks`, in the given order: whole
-- stacks while they fit, then one split for the rest. Returns the moves
-- and how many they move.
local function pick(itemID, stacks, wanted, ascending)
    table.sort(stacks, function(a, b)
        if a.count ~= b.count then
            if ascending then
                return a.count < b.count
            end
            return a.count > b.count
        end
        if a.bag ~= b.bag then
            return a.bag < b.bag
        end
        return a.slot < b.slot
    end)
    local moves, moved = {}, 0
    local remaining = wanted
    local index
    if not ascending then
        -- Big stacks first: whole while they don't cover what's left, then
        -- the exact rest off the next one.
        for index = 1, #stacks do
            if remaining <= 0 then
                break
            end
            local stack = stacks[index]
            local count = math.min(stack.count, remaining)
            table.insert(moves, { itemID = itemID, bag = stack.bag, slot = stack.slot, count = count,
                split = count < stack.count })
            remaining = remaining - count
            moved = moved + count
        end
        return moves, moved
    end
    for index = 1, #stacks do
        if remaining <= 0 then
            break
        end
        local stack = stacks[index]
        if stack.count <= remaining then
            table.insert(moves, { itemID = itemID, bag = stack.bag, slot = stack.slot, count = stack.count,
                split = false })
            remaining = remaining - stack.count
            moved = moved + stack.count
        end
    end
    if remaining > 0 then
        -- The smallest stack still holding more than what's left.
        local best
        for index = 1, #stacks do
            local stack = stacks[index]
            local used = false
            local moveIndex
            for moveIndex = 1, #moves do
                if moves[moveIndex].bag == stack.bag and moves[moveIndex].slot == stack.slot then
                    used = true
                end
            end
            if not used and stack.count > remaining and (best == nil or stack.count < best.count) then
                best = stack
            end
        end
        if best ~= nil then
            table.insert(moves, { itemID = itemID, bag = best.bag, slot = best.slot, count = remaining, split = true })
            moved = moved + remaining
        end
    end
    return moves, moved
end

-- items: { { itemID, count }, ... } in order. Returns { moves, count }.
local function plan(items, byItem, ascending)
    local result = { moves = {}, count = 0 }
    local index
    for index = 1, #items do
        local item = items[index]
        local stacks = byItem[item.itemID]
        if stacks ~= nil and (item.count or 0) > 0 then
            local moves, moved = pick(item.itemID, stacks, item.count, ascending)
            local moveIndex
            for moveIndex = 1, #moves do
                table.insert(result.moves, moves[moveIndex])
            end
            result.count = result.count + moved
        end
    end
    return result
end

-- options:
--   extras      { { itemID, extra, action }, ... } (resolved actions)
--   shortfalls  { { itemID, shortfall }, ... }
--   bagSlots    the carried stacks ({ bag, slot, itemID, count }); worn
--               items (isWorn true) are never moved
--   bankSlots   this character's bank stacks, the same shape
-- Returns { stash = { moves, count }, take = { moves, count } }.
function ErrandPlan.Bank(options)
    local stash = {}
    local index
    for index = 1, #(options.extras or {}) do
        local extra = options.extras[index]
        if extra.action == "bank" then
            table.insert(stash, { itemID = extra.itemID, count = extra.extra })
        end
    end
    local take = {}
    for index = 1, #(options.shortfalls or {}) do
        local short = options.shortfalls[index]
        table.insert(take, { itemID = short.itemID, count = short.shortfall })
    end
    return {
        stash = plan(stash, stacksByItem(options.bagSlots, function(slot)
            return slot.isWorn == true
        end), true),
        take = plan(take, stacksByItem(options.bankSlots), false),
    }
end

-- "Stash 6", "Take 12".
function ErrandPlan.Label(job, count)
    return ErrandPlan.LABELS[job] .. " " .. tostring(count)
end

-- "Stashing… 3 / 6".
function ErrandPlan.Progress(job, done, total)
    return ErrandPlan.BUSY[job] .. " " .. tostring(done) .. " / " .. tostring(total)
end

-- "Bank full · 2 left".
function ErrandPlan.Full(job, left)
    return ErrandPlan.FULL[job] .. " · " .. tostring(left) .. " left"
end
