local _, addon = ...

-- The Supply tab's rows grouped by place, from SupplyPlan's rows: Bank
-- (withdrawals for the alts, with who they are for), Mailbox (sends from the
-- bags, one group per recipient, "Mail to <name>") and Craft (crafts for the
-- alts, with reagents). Pure; the view draws the groups.
--
-- An item moves from Bank to Mailbox as it enters the bags (withdrawals and
-- sends both read the bags) and drops off once sent or covered (the alt's
-- need, and so the plan's row, goes away).
local SupplyGroups = {
    BANK = "Bank",
    CRAFT = "Craft",
    WAITING = "Waiting",
}
addon.SupplyGroups = SupplyGroups

-- "Druid, Paladin": the names of the alts that need this row's item, from
-- `kind` ("craft" only counts the Craft alts) or everyone.
local function forWhom(row, kind)
    local names = {}
    local index
    for index = 1, #(row.alts or {}) do
        local alt = row.alts[index]
        if kind == nil or alt.kind == kind then
            table.insert(names, alt.name)
        end
    end
    return table.concat(names, ", ")
end

-- The alts that need this row's item, as { name, seenAt, stale } (`key`
-- limits it to one alt), so a row can show how old each one's data is.
local function whomOf(row, key, kind)
    local whom = {}
    local index
    for index = 1, #(row.alts or {}) do
        local alt = row.alts[index]
        if (key == nil or alt.key == key) and (kind == nil or alt.kind == kind) then
            table.insert(whom, { name = alt.name, seenAt = alt.seenAt, stale = alt.stale })
        end
    end
    return whom
end

-- rows: SupplyPlan.Build's rows. reserved (optional): itemID -> bag items
-- kept out of the sends (SupplyPlan.Sends). sendRows (optional): the rows
-- the sends are shared out from (rows with the open letter's items credited,
-- as the Attach plan does); default rows.
-- Returns { { kind = "bank" | "mailbox" | "craft" | "waiting", label,
-- recipient (mailbox only), rows = { { itemID, name, count, forWhom, whom
-- (alts with seenAt, stale), reagents, statusText, line (waiting only) } } },
-- ... } in that order, empty groups left out; rows by item name inside a
-- group. Waiting holds the plan rows nothing else shows (a From-only
-- shortage with no stock), so a plan never comes out empty.
function SupplyGroups.Build(rows, reserved, sendRows)
    local byItem = {}
    local index
    for index = 1, #(rows or {}) do
        byItem[rows[index].itemID] = rows[index]
    end
    local groups = {}

    local bank = { kind = "bank", label = SupplyGroups.BANK, rows = {} }
    local withdrawals = addon.SupplyPlan.Withdrawals(rows)
    for index = 1, #withdrawals do
        local row = byItem[withdrawals[index].itemID]
        table.insert(bank.rows, { itemID = row.itemID, name = row.name, count = withdrawals[index].count,
            forWhom = forWhom(row), whom = whomOf(row) })
    end
    if #bank.rows > 0 then
        table.insert(groups, bank)
    end

    local sends = addon.SupplyPlan.Sends(sendRows or rows, reserved)
    for index = 1, #sends do
        local send = sends[index]
        local group = { kind = "mailbox", label = "Mail to " .. send.name, recipient = send.recipient, rows = {} }
        local itemIndex
        for itemIndex = 1, #send.items do
            local item = send.items[itemIndex]
            local row = byItem[item.itemID]
            table.insert(group.rows, { itemID = item.itemID, name = row.name, count = item.count,
                forWhom = send.name, whom = whomOf(row, send.recipient) })
        end
        table.insert(groups, group)
    end

    local craft = { kind = "craft", label = SupplyGroups.CRAFT, rows = {} }
    for index = 1, #(rows or {}) do
        local row = rows[index]
        if (row.craft or 0) > 0 then
            table.insert(craft.rows, { itemID = row.itemID, name = row.name, count = row.craft,
                forWhom = forWhom(row, "craft"), whom = whomOf(row, nil, "craft"), reagents = row.reagents, statusText = row.statusText })
        end
    end
    if #craft.rows > 0 then
        table.insert(groups, craft)
    end

    local shown = {}
    local groupIndex
    for groupIndex = 1, #groups do
        for index = 1, #groups[groupIndex].rows do
            shown[groups[groupIndex].rows[index].itemID] = true
        end
    end
    local waiting = { kind = "waiting", label = SupplyGroups.WAITING, rows = {} }
    for index = 1, #(rows or {}) do
        local row = rows[index]
        if not shown[row.itemID] then
            table.insert(waiting.rows, { itemID = row.itemID, name = row.name, count = row.need,
                forWhom = forWhom(row), whom = whomOf(row), line = addon.SupplyPlan.Line(row) })
        end
    end
    if #waiting.rows > 0 then
        table.insert(groups, waiting)
    end
    return groups
end

-- How many distinct items the groups show (an item in both Bank and
-- Mailbox counts once): the Supply tab's badge.
function SupplyGroups.Count(groups)
    local seen, count = {}, 0
    local groupIndex, index
    for groupIndex = 1, #(groups or {}) do
        for index = 1, #groups[groupIndex].rows do
            local itemID = groups[groupIndex].rows[index].itemID
            if not seen[itemID] then
                seen[itemID] = true
                count = count + 1
            end
        end
    end
    return count
end
