local test = require("tests.test_helper")

local addon = test.newAddon("Core/ErrandPlan.lua")
local ErrandPlan = addon.ErrandPlan

local function stack(bag, slot, itemID, count, isWorn)
    return { bag = bag, slot = slot, itemID = itemID, count = count, isWorn = isWorn }
end

-- "bag:slot×count" (+"s" for a split) for each move.
local function movesText(moves)
    local parts = {}
    local index
    for index = 1, #moves do
        local move = moves[index]
        table.insert(parts, move.bag .. ":" .. move.slot .. "×" .. move.count .. (move.split and "s" or ""))
    end
    return table.concat(parts, ",")
end

test.test("stash moves every Bank extra, small stacks whole first, then splits the rest", function()
    local plan = ErrandPlan.Bank({
        extras = { { itemID = 1, extra = 12, action = "bank" } },
        bagSlots = { stack(0, 1, 1, 20), stack(0, 2, 1, 5), stack(1, 1, 1, 20) },
    })
    test.assertEqual(12, plan.stash.count)
    test.assertEqual("0:2×5,0:1×7s", movesText(plan.stash.moves), "the 5 whole, then 7 split off a 20")
end)

test.test("stash leaves extras with another action, and never moves worn items", function()
    local plan = ErrandPlan.Bank({
        extras = {
            { itemID = 1, extra = 1, action = "vendor" },
            { itemID = 2, extra = 1, action = "bank" },
            { itemID = 3, extra = 2, action = "craft" },
        },
        bagSlots = { stack(0, 1, 1, 1), stack(-100, 16, 2, 1, true), stack(0, 2, 2, 1), stack(0, 3, 3, 2) },
    })
    test.assertEqual(1, plan.stash.count)
    test.assertEqual("0:2×1", movesText(plan.stash.moves), "the spare, not the worn one")
end)

test.test("take withdraws each shortfall from the bank, big stacks first, splitting for exact counts", function()
    local plan = ErrandPlan.Bank({
        shortfalls = { { itemID = 1, shortfall = 12 }, { itemID = 2, shortfall = 30 } },
        bankSlots = { stack(-1, 1, 1, 20), stack(-1, 2, 1, 5), stack(-1, 3, 2, 10), stack(-1, 4, 2, 4) },
    })
    test.assertEqual(26, plan.take.count, "12, plus all 14 of item 2 the bank holds")
    test.assertEqual("-1:1×12s,-1:3×10,-1:4×4", movesText(plan.take.moves))
end)

test.test("nothing to do gives empty jobs", function()
    local plan = ErrandPlan.Bank({ shortfalls = { { itemID = 9, shortfall = 3 } }, bankSlots = {} })
    test.assertEqual(0, plan.take.count)
    test.assertEqual(0, #plan.take.moves)
    test.assertEqual(0, plan.stash.count)
end)

test.test("button words: the job, its progress and a full stop", function()
    test.assertEqual("Stash 6", ErrandPlan.Label("stash", 6))
    test.assertEqual("Take 12", ErrandPlan.Label("take", 12))
    test.assertEqual("Stashing… 3 / 6", ErrandPlan.Progress("stash", 3, 6))
    test.assertEqual("Bank full · 2 left", ErrandPlan.Full("stash", 2))
    test.assertEqual("Bags full · 4 left", ErrandPlan.Full("take", 4))
end)

test.test("take adds withdrawals for the alts' letters to the same item's shortfall", function()
    local plan = ErrandPlan.Bank({
        shortfalls = { { itemID = 1, shortfall = 5 } },
        withdrawals = { { itemID = 1, count = 10 }, { itemID = 2, count = 4 } },
        bagSlots = {},
        bankSlots = { stack(-1, 1, 1, 20), stack(-1, 2, 2, 9) },
    })
    test.assertEqual(19, plan.take.count)
    test.assertEqual("-1:1×15s,-1:2×4s", movesText(plan.take.moves))
end)

test.test("take withdraws a craft's borrow from the bank; stash leaves craft surplus", function()
    local plan = ErrandPlan.Bank({
        extras = { { itemID = 1, extra = 12, action = "craft" } },
        borrows = { { itemID = 1, count = 3 } },
        bagSlots = { stack(0, 1, 1, 12) },
        bankSlots = { stack(-1, 1, 1, 40) },
    })
    test.assertEqual(0, plan.stash.count, "earmarked surplus is not stashed")
    test.assertEqual(3, plan.take.count)
    test.assertEqual("-1:1×3s", movesText(plan.take.moves))
end)

test.test("a borrow adds to the same item's shortfall", function()
    local plan = ErrandPlan.Bank({
        shortfalls = { { itemID = 1, shortfall = 2 } },
        borrows = { { itemID = 1, count = 3 } },
        bankSlots = { stack(-1, 1, 1, 40) },
    })
    test.assertEqual(5, plan.take.count)
end)
