local test = require("tests.test_helper")

local addon = test.newAddon("Core/PlaceJobs.lua")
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

test.test("the pulse set holds the items whose deciding row's action matches the place", function()
    local bankRow, sellRow, craftRow = { action = nil }, { action = "vendor" }, { action = "craft" }
    local requirements = {
        [1] = { maxEntry = bankRow },
        [2] = { maxEntry = sellRow },
        [3] = { maxEntry = craftRow },
    }
    local function actionOf(entry)
        return entry.action or "bank"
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
