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

-- rows: SupplyPlan.Build's rows. reserved (optional): itemID -> bag items
-- kept out of the sends (SupplyPlan.Sends).
-- Returns { { kind = "bank" | "mailbox" | "craft", label, recipient (mailbox
-- only), rows = { { itemID, count, forWhom, reagents, statusText } } }, ... }
-- in that order, empty groups left out; rows by item name inside a group.
function SupplyGroups.Build(rows, reserved)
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
            forWhom = forWhom(row) })
    end
    if #bank.rows > 0 then
        table.insert(groups, bank)
    end

    local sends = addon.SupplyPlan.Sends(rows, reserved)
    for index = 1, #sends do
        local send = sends[index]
        local group = { kind = "mailbox", label = "Mail to " .. send.name, recipient = send.recipient, rows = {} }
        local itemIndex
        for itemIndex = 1, #send.items do
            local item = send.items[itemIndex]
            local row = byItem[item.itemID]
            table.insert(group.rows, { itemID = item.itemID, name = row.name, count = item.count,
                forWhom = send.name })
        end
        table.insert(groups, group)
    end

    local craft = { kind = "craft", label = SupplyGroups.CRAFT, rows = {} }
    for index = 1, #(rows or {}) do
        local row = rows[index]
        if (row.craft or 0) > 0 then
            table.insert(craft.rows, { itemID = row.itemID, name = row.name, count = row.craft,
                forWhom = forWhom(row, "craft"), reagents = row.reagents, statusText = row.statusText })
        end
    end
    if #craft.rows > 0 then
        table.insert(groups, craft)
    end
    return groups
end
