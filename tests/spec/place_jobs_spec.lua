local test = require("tests.test_helper")

local addon = test.newAddon("Core/SupplyPlan.lua", "Core/PlaceJobs.lua")
local PlaceJobs = addon.PlaceJobs

test.test("each place pulses its own action's extras; Craft and Destroy never pulse", function()
    test.assertTrue(PlaceJobs.Pulses("bank", "bank"))
    test.assertTrue(PlaceJobs.Pulses("merchant", "vendor"))
    test.assertTrue(PlaceJobs.Pulses("mailbox", "mail"))
    test.assertTrue(PlaceJobs.Pulses("auction", "ah"))
    test.assertFalse(PlaceJobs.Pulses("bank", "vendor"))
    test.assertFalse(PlaceJobs.Pulses(nil, "bank"), "no window open")
    local place
    for _, place in ipairs(PlaceJobs.PLACES) do
        test.assertFalse(PlaceJobs.Pulses(place, "craft"))
        test.assertFalse(PlaceJobs.Pulses(place, "destroy"))
    end
end)

test.test("the pulse set holds the items whose disposition on this character matches the place", function()
    local requirements = { [1] = {}, [2] = {}, [3] = {} }
    local dispositions = { [2] = "vendor", [3] = "craft" }
    local function actionOf(itemID)
        return dispositions[itemID] or "bank"
    end

    local atBank = PlaceJobs.PulseItems("bank", requirements, actionOf)
    test.assertTrue(atBank[1])
    test.assertEqual(nil, atBank[2])
    local atMerchant = PlaceJobs.PulseItems("merchant", requirements, actionOf)
    test.assertTrue(atMerchant[2])
    test.assertEqual(nil, atMerchant[1])
    test.assertEqual(nil, next(PlaceJobs.PulseItems(nil, requirements, actionOf)), "nothing with no window open")
    local index
    for index = 1, #PlaceJobs.PLACES do
        test.assertEqual(nil, PlaceJobs.PulseItems(PlaceJobs.PLACES[index], requirements, actionOf)[3],
            "Craft never pulses")
    end
end)

test.test("the bank has a job for Bank extras or shortfalls its bank holds", function()
    test.assertTrue(PlaceJobs.HasJob("bank", { leaveBehind = { { itemID = 1, action = "bank" } } }))
    test.assertTrue(PlaceJobs.HasJob("bank", { stillNeed = { { itemID = 2, shortfall = 5, inBank = 1 } } }))
    test.assertFalse(PlaceJobs.HasJob("bank", { leaveBehind = { { itemID = 1, action = "vendor" } },
        stillNeed = { { itemID = 2, shortfall = 5, inBank = 0 } } }))
end)

test.test("a merchant has a job for Vendor extras, or Vendor-sourced shortfalls it sells beyond the bank", function()
    local function sellsTwo(itemID)
        return itemID == 2
    end
    test.assertTrue(PlaceJobs.HasJob("merchant", { leaveBehind = { { itemID = 1, action = "vendor" } } }))
    test.assertTrue(PlaceJobs.HasJob("merchant", { sells = sellsTwo,
        stillNeed = { { itemID = 2, shortfall = 5, source = "vendor", inBank = 2 } } }))
    test.assertFalse(PlaceJobs.HasJob("merchant", { sells = sellsTwo,
        stillNeed = { { itemID = 2, shortfall = 5, source = "vendor", inBank = 5 } } }), "the bank covers it")
    test.assertFalse(PlaceJobs.HasJob("merchant", { sells = sellsTwo,
        stillNeed = { { itemID = 3, shortfall = 5, source = "vendor" } } }), "this merchant doesn't sell it")
    test.assertFalse(PlaceJobs.HasJob("merchant", { sells = sellsTwo,
        stillNeed = { { itemID = 2, shortfall = 5, source = "craftedOn" } } }), "not Vendor-sourced")
    test.assertFalse(PlaceJobs.HasJob("merchant", {
        stillNeed = { { itemID = 2, shortfall = 5, source = "vendor" } } }), "unknown goods: no job")
end)

test.test("the mailbox has a job for Mail extras; the Auction House never has one", function()
    test.assertTrue(PlaceJobs.HasJob("mailbox", { leaveBehind = { { itemID = 1, action = "mail" } } }))
    test.assertFalse(PlaceJobs.HasJob("mailbox", { leaveBehind = { { itemID = 1, action = "bank" } } }))
    test.assertFalse(PlaceJobs.HasJob("auction", { leaveBehind = { { itemID = 1, action = "ah" } } }),
        "glow only")
end)

test.test("it opens only folded, enabled, with a job and out of combat", function()
    local facts = { enabled = true, folded = true, job = true, inCombat = false }
    test.assertTrue(PlaceJobs.ShouldOpen(facts))
    local key
    for _, key in ipairs({ "enabled", "folded", "job" }) do
        local changed = { enabled = true, folded = true, job = true, inCombat = false }
        changed[key] = false
        test.assertFalse(PlaceJobs.ShouldOpen(changed), key)
    end
    test.assertFalse(PlaceJobs.ShouldOpen({ enabled = true, folded = true, job = true, inCombat = true }))
end)

test.test("the mailbox has a job with Supply sends, and an auto-open there shows Supply", function()
    local PlaceJobs = addon.PlaceJobs
    local sends = { { recipient = "druid", name = "Druid", items = { { itemID = 1, count = 4 } } } }
    test.assertTrue(PlaceJobs.HasJob("mailbox", { leaveBehind = {}, stillNeed = {}, supplySends = sends }))
    test.assertFalse(PlaceJobs.HasJob("mailbox", { leaveBehind = {}, stillNeed = {}, supplySends = {} }),
        "no sends and no Mail extras: the mailbox opens nothing")
    test.assertFalse(PlaceJobs.HasJob("bank", { leaveBehind = {}, stillNeed = {}, supplySends = sends }))
    test.assertEqual("supply", PlaceJobs.OpenTab("mailbox", { supplySends = sends }))
    test.assertEqual("kit", PlaceJobs.OpenTab("mailbox", { supplySends = {} }))
    test.assertEqual("kit", PlaceJobs.OpenTab("bank", { supplySends = sends }))
end)

-- A Supply row: the alts need 6 of item 7, this character has 8 in the
-- bank and 0 in the bags, none reserved. Withdrawals -> 6 of 7.
local function bankRow()
    return { itemID = 7, need = 6, bank = 8, bags = 0, have = 8, ownNeed = 0, reserve = 0, spare = 8, craft = 0,
        alts = { { key = "druid", name = "Druid", need = 6, kind = "from" } } }
end

-- The same item in the bags, ready to mail.
local function bagRow()
    return { itemID = 7, need = 6, bank = 0, bags = 8, have = 8, ownNeed = 0, reserve = 0, spare = 8, craft = 0,
        alts = { { key = "druid", name = "Druid", need = 6, kind = "from" } } }
end

local withdrawals = { { itemID = 7, count = 6 } }
local sends = { { recipient = "druid", name = "Druid", items = { { itemID = 7, count = 6 } } } }

test.test("the bank has Supply work only when there are withdrawals", function()
    test.assertTrue(PlaceJobs.HasSupplyJob("bank", { supplyWithdrawals = withdrawals }))
    test.assertFalse(PlaceJobs.HasSupplyJob("bank", { supplyWithdrawals = {} }))
    test.assertFalse(PlaceJobs.HasSupplyJob("bank", {}), "no field at all")
    test.assertFalse(PlaceJobs.HasSupplyJob("bank", nil), "no jobs table")
    test.assertFalse(PlaceJobs.HasSupplyJob("bank", { supplySends = sends }), "sends belong to the mailbox")
end)

test.test("the mailbox has Supply work only when there are sends", function()
    test.assertTrue(PlaceJobs.HasSupplyJob("mailbox", { supplySends = sends }))
    test.assertFalse(PlaceJobs.HasSupplyJob("mailbox", { supplySends = {} }))
    test.assertFalse(PlaceJobs.HasSupplyJob("mailbox", { supplyWithdrawals = withdrawals }),
        "withdrawals belong to the bank")
    test.assertFalse(PlaceJobs.HasSupplyJob("mailbox", nil))
end)

test.test("merchants, the Auction House and no place never have Supply work", function()
    local jobs = { supplyWithdrawals = withdrawals, supplySends = sends }
    test.assertFalse(PlaceJobs.HasSupplyJob("merchant", jobs))
    test.assertFalse(PlaceJobs.HasSupplyJob("auction", jobs))
    test.assertFalse(PlaceJobs.HasSupplyJob(nil, jobs))
    test.assertFalse(PlaceJobs.HasJob("merchant", jobs))
    test.assertFalse(PlaceJobs.HasJob("auction", jobs))
end)

test.test("Supply withdrawals alone are a bank job, and Kit-only bank work still is", function()
    test.assertTrue(PlaceJobs.HasJob("bank", { leaveBehind = {}, stillNeed = {}, supplyWithdrawals = withdrawals }))
    test.assertFalse(PlaceJobs.HasJob("bank", { leaveBehind = {}, stillNeed = {}, supplyWithdrawals = {} }))
    test.assertTrue(PlaceJobs.HasJob("bank", { leaveBehind = { { itemID = 1, action = "bank" } },
        stillNeed = {}, supplyWithdrawals = {} }))
    test.assertTrue(PlaceJobs.HasKitJob("bank", { leaveBehind = { { itemID = 1, action = "bank" } } }))
    test.assertFalse(PlaceJobs.HasKitJob("bank", { supplyWithdrawals = withdrawals }), "Supply is not Kit work")
    test.assertFalse(PlaceJobs.HasKitJob("mailbox", { supplySends = sends }), "Supply is not Kit work")
end)

test.test("Mail extras are Kit work at the mailbox, so Kit wins the tab there", function()
    local jobs = { leaveBehind = { { itemID = 1, action = "mail" } }, stillNeed = {}, supplySends = sends }
    test.assertTrue(PlaceJobs.HasKitJob("mailbox", jobs))
    test.assertEqual("kit", PlaceJobs.OpenTab("mailbox", jobs))
end)

test.test("the bank opens on Kit when Kit has work, on Supply when only Supply does", function()
    local both = { leaveBehind = {}, stillNeed = { { itemID = 2, shortfall = 5, inBank = 1 } },
        supplyWithdrawals = withdrawals }
    test.assertEqual("kit", PlaceJobs.OpenTab("bank", both))
    local supplyOnly = { leaveBehind = {}, stillNeed = {}, supplyWithdrawals = withdrawals }
    test.assertEqual("supply", PlaceJobs.OpenTab("bank", supplyOnly))
    local kitOnly = { leaveBehind = { { itemID = 1, action = "bank" } }, stillNeed = {}, supplyWithdrawals = {} }
    test.assertEqual("kit", PlaceJobs.OpenTab("bank", kitOnly))
end)

test.test("with nothing to do, or somewhere without Supply, the tab is Kit", function()
    test.assertEqual("kit", PlaceJobs.OpenTab("bank", {}))
    test.assertEqual("kit", PlaceJobs.OpenTab("bank", nil))
    test.assertEqual("kit", PlaceJobs.OpenTab("mailbox", nil))
    test.assertEqual("kit", PlaceJobs.OpenTab("merchant", { supplyWithdrawals = withdrawals, supplySends = sends }))
    test.assertEqual("kit", PlaceJobs.OpenTab("auction", { supplySends = sends }))
    test.assertEqual("kit", PlaceJobs.OpenTab(nil, { supplySends = sends }))
end)

test.test("Supply items at the bank are the withdrawn items, with the amounts the plan gives", function()
    local items = PlaceJobs.SupplyItems("bank", { bankRow() })
    test.assertTrue(items[7])
    test.assertEqual(nil, next(PlaceJobs.SupplyItems("bank", { bagRow() })), "already in the bags: nothing to take")
    test.assertEqual(nil, next(PlaceJobs.SupplyItems("bank", {})))
    test.assertEqual(nil, next(PlaceJobs.SupplyItems("bank", nil)))
end)

test.test("Supply items at the mailbox are the items to send, less what Mail extras promise", function()
    test.assertTrue(PlaceJobs.SupplyItems("mailbox", { bagRow() })[7])
    test.assertEqual(nil, next(PlaceJobs.SupplyItems("mailbox", { bankRow() })), "the mailbox can't reach the bank")
    test.assertEqual(nil, next(PlaceJobs.SupplyItems("mailbox", { bagRow() }, { [7] = 8 })),
        "every bag item is promised to a Mail extra")
    test.assertTrue(PlaceJobs.SupplyItems("mailbox", { bagRow() }, { [7] = 2 })[7], "some is left to send")
end)

test.test("Supply items glow nowhere but the bank and the mailbox", function()
    local place
    for _, place in ipairs({ "merchant", "auction" }) do
        test.assertEqual(nil, next(PlaceJobs.SupplyItems(place, { bankRow(), bagRow() })), place)
    end
    test.assertEqual(nil, next(PlaceJobs.SupplyItems(nil, { bankRow(), bagRow() })))
end)

test.test("storage work at a place: bank overage at the bank, Vendor storage shortfalls this merchant sells (#178)", function()
    local overage = { { itemID = 9, shortfall = 15, inBank = 15 } }
    local storage = { { itemID = 3, shortfall = 6, source = "vendor", inBank = 0 } }
    local sells = function(itemID)
        return itemID == 3
    end
    test.assertTrue(PlaceJobs.HasStorageJob("bank", { overage = overage }))
    test.assertFalse(PlaceJobs.HasStorageJob("bank", { overage = {} }))
    test.assertTrue(PlaceJobs.HasStorageJob("merchant", { storage = storage, sells = sells }))
    test.assertFalse(PlaceJobs.HasStorageJob("merchant", { storage = storage, sells = function()
        return false
    end }), "this merchant does not sell it")
    test.assertFalse(PlaceJobs.HasStorageJob("merchant", { storage = { { itemID = 3, shortfall = 6, source = "ah" } },
        sells = sells }), "not a Vendor source")
    test.assertFalse(PlaceJobs.HasStorageJob("mailbox", { overage = overage, storage = storage, sells = sells }))
    test.assertFalse(PlaceJobs.HasStorageJob(nil, { overage = overage }))
end)

test.test("storage-only work at a place never glows the launcher, but still opens the Storage tab (#178)", function()
    local overage = { { itemID = 9, shortfall = 15, inBank = 15 } }
    local jobs = { overage = overage }
    -- The launcher glows on Kit or Supply work only.
    test.assertFalse(PlaceJobs.HasKitJob("bank", jobs), "no Kit glow")
    test.assertFalse(PlaceJobs.HasSupplyJob("bank", jobs), "no Supply glow")
    test.assertEqual("storage", PlaceJobs.OpenTab("bank", jobs), "the place still opens on Storage")
end)

test.test("storage work is not Kit work, and opens the Storage tab only when the Kit has nothing to do (#178)", function()
    local overage = { { itemID = 9, shortfall = 15, inBank = 15 } }
    test.assertFalse(PlaceJobs.HasKitJob("bank", { overage = overage }), "overage is not a Kit job")
    test.assertTrue(PlaceJobs.HasJob("bank", { overage = overage }), "but it is a job at the bank")
    test.assertEqual("storage", PlaceJobs.OpenTab("bank", { overage = overage }))
    local kit = { stillNeed = { { itemID = 1, shortfall = 2, source = "gather", inBank = 3 } } }
    kit.overage = overage
    test.assertEqual("kit", PlaceJobs.OpenTab("bank", kit), "Kit work first")
    test.assertEqual("supply", PlaceJobs.OpenTab("bank", { overage = overage, supplyWithdrawals = { { itemID = 7, count = 1 } } }),
        "Supply before Storage")
    test.assertEqual("kit", PlaceJobs.OpenTab("bank", { overage = {} }))
    test.assertTrue(PlaceJobs.ShouldOpen({ enabled = true, folded = true, job = PlaceJobs.HasJob("bank", { overage = overage }),
        inCombat = false }))
end)
