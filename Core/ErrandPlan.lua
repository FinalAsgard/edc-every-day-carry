local _, addon = ...

-- The moves behind each errand button, and the button's words. Pure, so
-- every count is testable; ErrandRunner carries the moves out.
--
-- A move is { itemID, bag, slot, count, split }: take `count` from the
-- stack in bag/slot, the whole stack when `split` is false, or split
-- `count` off it when true (exact counts).
--
-- Merchant:
--   sell   every extra whose action is Vendor, the same way as stash;
--          items worth nothing at a vendor are skipped. Selling needs no
--          confirmation: buyback undoes it.
--   buy    each Vendor-sourced shortfall this merchant sells, less what
--          this character's bank holds, rounded up to whole bundles. Rows
--          set to Craft are never bought. When money runs short it buys
--          what fits, from the top of the list.
--
-- Bank:
--   stash  every extra whose action is Bank, from the bags. Small stacks go
--          first and whole while they fit, so the big stacks stay; the rest
--          is split off.
--   take   each shortfall, as far as this character's bank holds it. Big
--          stacks go first, whole while they don't cover what's left; the
--          rest is split off the next one (12 from 20 and 5: 12 off the 20).
local ErrandPlan = {
    LABELS = { stash = "Stash", take = "Take", takeStorage = "Take", sell = "Sell", buy = "Buy", buyStorage = "Buy", attach = "Attach for" },
    BUSY = { stash = "Stashing…", take = "Taking…", takeStorage = "Taking…", sell = "Selling…", buy = "Buying…", buyStorage = "Buying…", attach = "Attaching…" },
    FULL = { stash = "Bank full", take = "Bags full", takeStorage = "Bags full", sell = "Bags full", buy = "Bags full", buyStorage = "Bags full", attach = "Letter full" },
    -- Attachments per letter when the client doesn't say.
    ATTACHMENTS = 12,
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
            -- A copy: planning spends it down, so each stack is used once.
            table.insert(byItem[slot.itemID], { bag = slot.bag, slot = slot.slot, itemID = slot.itemID,
                count = slot.count })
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
                split = count < stack.count, stackCount = stack.count })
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
                split = false, stackCount = stack.count })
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
            table.insert(moves, { itemID = itemID, bag = best.bag, slot = best.slot, count = remaining, split = true,
                stackCount = best.count })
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
                local move = moves[moveIndex]
                table.insert(result.moves, move)
                -- Spend what this move takes, so a later item (or letter)
                -- never plans the same stack again.
                local stackIndex
                for stackIndex = #stacks, 1, -1 do
                    local stack = stacks[stackIndex]
                    if stack.bag == move.bag and stack.slot == move.slot then
                        stack.count = stack.count - move.count
                        if stack.count <= 0 then
                            table.remove(stacks, stackIndex)
                        end
                    end
                end
            end
            result.count = result.count + moved
        end
    end
    return result
end

-- options:
--   extras      { { itemID, extra, action }, ... } (resolved actions)
--   shortfalls  { { itemID, shortfall }, ... }
--   withdrawals { { itemID, count }, ... } (optional) more to take for the
--               alts' Supply letters (SupplyPlan.Withdrawals), added to
--               the same item's shortfall
--   borrows     { { itemID, count }, ... } (optional) the reagents a Craft
--               borrows from the bank's storage amount (State:Jobs), taken
--               like a shortfall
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
    local more = {}
    for index = 1, #(options.withdrawals or {}) do
        table.insert(more, options.withdrawals[index])
    end
    for index = 1, #(options.borrows or {}) do
        table.insert(more, options.borrows[index])
    end
    for index = 1, #more do
        local extra = more[index]
        local merged = false
        local at
        for at = 1, #take do
            if take[at].itemID == extra.itemID then
                take[at] = { itemID = extra.itemID, count = (take[at].count or 0) + extra.count }
                merged = true
                break
            end
        end
        if not merged then
            table.insert(take, { itemID = extra.itemID, count = extra.count })
        end
    end
    return {
        stash = plan(stash, stacksByItem(options.bagSlots, function(slot)
            return slot.isWorn == true
        end), true),
        take = plan(take, stacksByItem(options.bankSlots), false),
    }
end

-- options:
--   extras      { { itemID, extra, action }, ... } (resolved actions)
--   shortfalls  { { itemID, shortfall, source, inBank }, ... } (resolved
--               sources; inBank from this character's bank snapshot)
--   bagSlots    the carried stacks (worn ones never sold)
--   sellPrice   function(itemID) -> copper a vendor pays, 0 for nothing
--   goods       itemID -> { index, price (copper per purchase), bundle
--               (items per purchase), maxStack } for what this merchant
--               sells for gold
--   money       copper on hand
-- Returns { sell = { moves, count }, buy = { moves, count, cost, left } }:
-- a buy move is { itemID, buy = true, index, count (items, whole
-- bundles) }; `left` is how many needed items money didn't cover.
function ErrandPlan.Merchant(options)
    local sellPrice = options.sellPrice or function()
        return 0
    end
    local sell = {}
    local index
    for index = 1, #(options.extras or {}) do
        local extra = options.extras[index]
        if extra.action == "vendor" and (sellPrice(extra.itemID) or 0) > 0 then
            table.insert(sell, { itemID = extra.itemID, count = extra.extra })
        end
    end
    local buy = { moves = {}, count = 0, cost = 0, left = 0 }
    local money = options.money or 0
    local goods = options.goods or {}
    for index = 1, #(options.shortfalls or {}) do
        local short = options.shortfalls[index]
        local good = goods[short.itemID]
        local need = (short.shortfall or 0) - (short.inBank or 0)
        if short.source == "vendor" and good ~= nil and need > 0 and (good.price or 0) >= 0 then
            local bundle = math.max(1, good.bundle or 1)
            local bundles = math.ceil(need / bundle)
            local affordable = bundles
            if (good.price or 0) > 0 then
                affordable = math.min(bundles, math.floor(money / good.price))
            end
            if affordable < bundles then
                buy.left = buy.left + math.max(0, need - affordable * bundle)
            end
            if affordable > 0 then
                money = money - affordable * (good.price or 0)
                buy.cost = buy.cost + affordable * (good.price or 0)
                buy.count = buy.count + affordable * bundle
                -- One purchase per stack at most.
                local perCall = math.max(bundle, math.floor((good.maxStack or bundle) / bundle) * bundle)
                local items = affordable * bundle
                while items > 0 do
                    local count = math.min(items, perCall)
                    table.insert(buy.moves, { itemID = short.itemID, buy = true, index = good.index, count = count,
                        price = good.price })
                    items = items - count
                end
            end
        end
    end
    return {
        sell = plan(sell, stacksByItem(options.bagSlots, function(slot)
            return slot.isWorn == true
        end), true),
        buy = buy,
    }
end

-- Mailbox: each recipient's Mail-action extras, one letter at a time.
-- options:
--   extras       { { itemID, extra, action, recipient (key), recipientName }, ... }
--   bagSlots     the carried stacks (worn ones never attached)
--   attachments  free attachment slots in the letter (default 12)
--   first        the recipient key whose letter is about to be filled
--                (optional): planned first, from the bags as they are, so
--                its moves never assume another letter was filled before
-- Returns { { recipient, name, moves, count, left }, ... } sorted by name:
-- `moves` fill at most `attachments` slots (one stack each, part of a
-- stack split off); `left` is how many items wait for the next letter.
function ErrandPlan.Mail(options)
    local attachments = options.attachments or ErrandPlan.ATTACHMENTS
    local byRecipient, order = {}, {}
    local index
    for index = 1, #(options.extras or {}) do
        local extra = options.extras[index]
        if extra.action == "mail" and extra.recipient ~= nil then
            local group = byRecipient[extra.recipient]
            if group == nil then
                group = { recipient = extra.recipient, name = extra.recipientName or extra.recipient, items = {} }
                byRecipient[extra.recipient] = group
                table.insert(order, group)
            end
            -- One request per item: the same item twice for one recipient
            -- (a Mail extra and a Supply send) is added up.
            local merged = false
            local itemIndex
            for itemIndex = 1, #group.items do
                if group.items[itemIndex].itemID == extra.itemID then
                    group.items[itemIndex].count = group.items[itemIndex].count + (extra.extra or 0)
                    merged = true
                end
            end
            if not merged then
                table.insert(group.items, { itemID = extra.itemID, count = extra.extra })
            end
        end
    end
    table.sort(order, function(a, b)
        return a.name < b.name
    end)
    local stacks = stacksByItem(options.bagSlots, function(slot)
        return slot.isWorn == true
    end)
    -- Stacks are spent in planning order; the letter being filled goes
    -- first so its moves match the bags, then the rest in name order.
    local planning = {}
    for index = 1, #order do
        if order[index].recipient == options.first then
            table.insert(planning, 1, order[index])
        else
            table.insert(planning, order[index])
        end
    end
    local planned = {}
    for index = 1, #planning do
        planned[planning[index]] = plan(planning[index].items, stacks, true)
    end
    local letters = {}
    for index = 1, #order do
        local group = order[index]
        local all = planned[group]
        local letter = { recipient = group.recipient, name = group.name, moves = {}, count = 0, left = 0 }
        local move
        for move = 1, #all.moves do
            if move <= attachments then
                table.insert(letter.moves, all.moves[move])
                letter.count = letter.count + all.moves[move].count
            else
                letter.left = letter.left + all.moves[move].count
            end
        end
        if #all.moves > 0 then
            table.insert(letters, letter)
        end
    end
    return letters
end

-- The name to send mail to from `current` (this character's display
-- name): Forever names ("First Last") as they are; Retail "Name-Realm"
-- loses the realm when it's this character's realm.
function ErrandPlan.Recipient(name, current)
    if type(name) ~= "string" then
        return nil
    end
    local base, realm = string.match(name, "^([^%-]+)%-(.+)$")
    local _, currentRealm = string.match(current or "", "^([^%-]+)%-(.+)$")
    if base ~= nil and realm == currentRealm then
        return base
    end
    return name
end

-- "Attach for Thrall", "Attach for Thrall · 3 left".
function ErrandPlan.AttachLabel(letter)
    local label = ErrandPlan.LABELS.attach .. " " .. ErrandPlan.Recipient(letter.name, letter.current)
    if (letter.left or 0) > 0 then
        label = label .. " · " .. letter.left .. " left"
    end
    return label
end

-- "2g 40s", "35s", "12c", "1g": copper as gold, silver and copper.
function ErrandPlan.Money(copper)
    copper = math.max(0, math.floor(copper or 0))
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local rest = copper % 100
    local parts = {}
    if gold > 0 then
        table.insert(parts, gold .. "g")
    end
    if silver > 0 then
        table.insert(parts, silver .. "s")
    end
    if rest > 0 or #parts == 0 then
        table.insert(parts, rest .. "c")
    end
    return table.concat(parts, " ")
end

-- "Buy 8 · 2g 40s", and " · 3 left" when money didn't cover everything.
function ErrandPlan.BuyLabel(buy)
    local label = ErrandPlan.Label("buy", buy.count) .. " · " .. ErrandPlan.Money(buy.cost)
    if (buy.left or 0) > 0 then
        label = label .. " · " .. buy.left .. " left"
    end
    return label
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
