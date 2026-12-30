local test = require("tests.test_helper")

-- The Craft N button: cap math, capability gate, count updates and safety
-- stops (CraftPlan, pure), then the CraftButton adapter over a fake client.
local addon = test.newAddon("Core/RecipeBook.lua", "Core/CraftPlan.lua", "Adapters/CraftButton.lua")
local CraftPlan = addon.CraftPlan

local FISH, SPICE, SPICE2 = 20, 30, 31

-- Cooked Fish: 2 Raw Fish + 1 Spice (either rank) per craft.
local function recipe()
    return { recipeID = 900, minYield = 1, reagents = {
        { itemIDs = { FISH }, count = 2 },
        { itemIDs = { SPICE, SPICE2 }, count = 1 },
    } }
end

local function bags(map)
    return function(itemID)
        return map[itemID] or 0
    end
end

local function open(extra)
    local options = { enabled = true, windowOpen = true, openProfession = "185", recipeProfession = "185",
        wanted = 5, recipe = recipe(), have = bags({ [FISH] = 100, [SPICE] = 100 }) }
    local key, value
    for key, value in pairs(extra or {}) do
        options[key] = value
    end
    return options
end

-- Cap math.
test.test("MaxCrafts is limited by the scarcest reagent slot", function()
    test.assertEqual(3, CraftPlan.MaxCrafts(recipe(), bags({ [FISH] = 6, [SPICE] = 10 })))
    test.assertEqual(2, CraftPlan.MaxCrafts(recipe(), bags({ [FISH] = 20, [SPICE] = 2 })))
    test.assertEqual(3, CraftPlan.MaxCrafts(recipe(), bags({ [FISH] = 7, [SPICE] = 10 })), "partial craft doesn't count")
end)

test.test("MaxCrafts sums every quality rank of a reagent slot", function()
    test.assertEqual(4, CraftPlan.MaxCrafts(recipe(), bags({ [FISH] = 40, [SPICE] = 1, [SPICE2] = 3 })))
end)

test.test("MaxCrafts is 0 when a reagent is missing or the recipe has none", function()
    test.assertEqual(0, CraftPlan.MaxCrafts(recipe(), bags({ [FISH] = 40 })))
    test.assertEqual(0, CraftPlan.MaxCrafts({ recipeID = 1, minYield = 1, reagents = {} }, bags({})))
    test.assertEqual(0, CraftPlan.MaxCrafts(nil, bags({})))
end)

test.test("MaxCrafts prefers the client's numAvailable when it is a number", function()
    test.assertEqual(7, CraftPlan.MaxCrafts(recipe(), bags({ [FISH] = 6, [SPICE] = 10 }), 7))
    test.assertEqual(0, CraftPlan.MaxCrafts(recipe(), bags({ [FISH] = 60, [SPICE] = 10 }), 0))
    test.assertEqual(3, CraftPlan.MaxCrafts(recipe(), bags({ [FISH] = 6, [SPICE] = 10 }), nil))
    test.assertEqual(3, CraftPlan.MaxCrafts(recipe(), bags({ [FISH] = 6, [SPICE] = 10 }), "x"))
end)

-- Offer: capped count shown, vanishes at 0.
test.test("Offer crafts the whole batch when the reagents cover it", function()
    local offer = CraftPlan.Offer(open())
    test.assertEqual(5, offer.count)
    test.assertFalse(offer.capped)
    test.assertEqual("Craft 5", offer.text)
end)

test.test("Offer caps N by the reagents and shows the capped count", function()
    local offer = CraftPlan.Offer(open({ have = bags({ [FISH] = 6, [SPICE] = 10 }) }))
    test.assertEqual(3, offer.count)
    test.assertEqual(5, offer.wanted)
    test.assertTrue(offer.capped)
    test.assertEqual("Craft 3 of 5", offer.text)
end)

test.test("Offer vanishes at 0, whether nothing is wanted or no reagents are left", function()
    test.assertEqual(nil, CraftPlan.Offer(open({ wanted = 0 })))
    test.assertEqual(nil, CraftPlan.Offer(open({ have = bags({}) })))
    test.assertEqual(nil, CraftPlan.Offer(open({ numAvailable = 0 })))
end)

test.test("Offer's count follows crafts as they complete", function()
    local stock = { [FISH] = 10, [SPICE] = 10 }
    local offer = CraftPlan.Offer(open({ wanted = 5, have = bags(stock) }))
    test.assertEqual("Craft 5", offer.text)
    -- Two crafts finish: two Cooked Fish appear (wanted falls), reagents are used.
    stock[FISH], stock[SPICE] = 6, 8
    offer = CraftPlan.Offer(open({ wanted = 3, have = bags(stock) }))
    test.assertEqual("Craft 3", offer.text)
    -- Reagents run short before the batch ends: the count is capped, then gone.
    stock[FISH], stock[SPICE] = 2, 6
    offer = CraftPlan.Offer(open({ wanted = 2, have = bags(stock) }))
    test.assertEqual("Craft 1 of 2", offer.text)
    stock[FISH] = 0
    test.assertEqual(nil, CraftPlan.Offer(open({ wanted = 1, have = bags(stock) })))
end)

-- Capability gate.
test.test("CallAvailable needs C_TradeSkillUI.CraftRecipe to be a function", function()
    test.assertTrue(CraftPlan.CallAvailable({ CraftRecipe = function() end }))
    test.assertFalse(CraftPlan.CallAvailable({}))
    test.assertFalse(CraftPlan.CallAvailable({ CraftRecipe = "x" }))
    test.assertFalse(CraftPlan.CallAvailable(nil))
end)

test.test("Enabled: Retail with the call; never where the call is missing; Forever too", function()
    test.assertTrue(CraftPlan.Enabled(true, "retail"))
    test.assertFalse(CraftPlan.Enabled(false, "retail"))
    test.assertTrue(CraftPlan.Enabled(true, "forever"))
    test.assertFalse(CraftPlan.Enabled(false, "forever"))
    test.assertFalse(CraftPlan.Enabled(true, nil))
end)

test.test("Gate shows only with the window open and the recipe in the open profession", function()
    test.assertTrue(CraftPlan.Gate(open()))
    test.assertFalse(CraftPlan.Gate(open({ enabled = false })))
    test.assertFalse(CraftPlan.Gate(open({ windowOpen = false })))
    test.assertFalse(CraftPlan.Gate(open({ openProfession = "164" })))
    test.assertFalse(CraftPlan.Gate(open({ openProfession = false })))
    test.assertFalse(CraftPlan.Gate(open({ recipeProfession = false })))
    local _, reason = CraftPlan.Gate(open({ openProfession = "164" }))
    test.assertEqual(CraftPlan.STOP_PROFESSION, reason)
end)

test.test("Offer is hidden whenever the gate is closed", function()
    test.assertEqual(nil, CraftPlan.Offer(open({ enabled = false })))
    test.assertEqual(nil, CraftPlan.Offer(open({ windowOpen = false })))
    test.assertEqual(nil, CraftPlan.Offer(open({ openProfession = "164" })))
end)

test.test("ProfessionOf finds the profession whose cache holds that recipe for the item", function()
    local cache = {
        ["185"] = { recipes = { [10] = { recipeID = 900 } } },
        ["164"] = { recipes = { [11] = { recipeID = 901 } } },
    }
    test.assertEqual("185", CraftPlan.ProfessionOf(cache, 10, 900))
    test.assertEqual("164", CraftPlan.ProfessionOf(cache, 11, 901))
    test.assertEqual(nil, CraftPlan.ProfessionOf(cache, 10, 901))
    test.assertEqual(nil, CraftPlan.ProfessionOf(nil, 10, 900))
end)

-- Safety stops.
test.test("Stop: combat, closed window and a recipe outside the open profession all stop a craft", function()
    test.assertEqual(nil, CraftPlan.Stop(open({ inCombat = false })))
    test.assertEqual(CraftPlan.STOP_COMBAT, CraftPlan.Stop(open({ inCombat = true })))
    test.assertEqual(CraftPlan.STOP_CLOSED, CraftPlan.Stop(open({ windowOpen = false })))
    test.assertEqual(CraftPlan.STOP_PROFESSION, CraftPlan.Stop(open({ openProfession = "164" })))
    test.assertEqual("unsupported", CraftPlan.Stop(open({ enabled = false })))
end)

-- The adapter over a fake client.
local function fakeButton(options)
    options = options or {}
    local calls = {}
    local api = {
        GetRecipeInfo = function()
            return { numAvailable = options.numAvailable }
        end,
    }
    if options.call ~= false then
        api.CraftRecipe = function(recipeID, count)
            table.insert(calls, { recipeID, count })
            if options.raises then
                error("boom")
            end
        end
    end
    local counts = options.counts or { [FISH] = 6, [SPICE] = 10 }
    local record = { recipes = { ["185"] = { name = "Cooking", recipes = { [10] = recipe() } } } }
    if options.second then
        local other = recipe()
        other.recipeID = 901
        record.recipes["333"] = { name = "Other", recipes = { [10] = other } }
    end
    local scanner = {
        IsOpen = function()
            return options.windowOpen ~= false
        end,
        OpenKey = function()
            return options.windowOpen ~= false and (options.openKey or "185") or nil
        end,
    }
    local state = {
        counts = counts,
        RecipeStatus = function()
            return options.status or "known", recipe()
        end,
        Character = function()
            return record
        end,
    }
    local environment = { C_TradeSkillUI = api, InCombatLockdown = function()
        return options.combat == true
    end }
    return addon.CraftButton.Create({ environment = environment, scanner = scanner, state = state,
        clientId = options.client or "retail" }), calls
end

test.test("the adapter offers the capped batch and crafts it with one call on click", function()
    local button, calls = fakeButton()
    local offer = button:Offer(10, 5)
    test.assertEqual("Craft 3 of 5", offer.text)
    test.assertTrue(button:Craft(10, 5))
    test.assertEqual(1, #calls)
    test.assertEqual(900, calls[1][1])
    test.assertEqual(3, calls[1][2])
end)

test.test("the adapter crafts no more than the limit the button showed", function()
    local button, calls = fakeButton()
    test.assertTrue(button:Craft(10, 5, 2))
    test.assertEqual(2, calls[1][2], "capped at the shown 2, though 3 are craftable")
    test.assertTrue(button:Craft(10, 5, 9))
    test.assertEqual(3, calls[2][2], "the reagents still cap it")
    test.assertFalse(button:Craft(10, 5, 0))
    test.assertEqual(2, #calls)
end)

test.test("the adapter uses the client's numAvailable when given", function()
    local button = fakeButton({ numAvailable = 4 })
    test.assertEqual("Craft 4 of 5", button:Offer(10, 5).text)
end)

test.test("the adapter hides the button and never crafts where the craft call is missing", function()
    local button, calls = fakeButton({ call = false })
    test.assertEqual(nil, button:Offer(10, 5))
    local ok = button:Craft(10, 5)
    test.assertFalse(ok)
    test.assertEqual(0, #calls)
end)

test.test("the adapter crafts on Forever, capping from the bags when numAvailable is nil", function()
    local button, calls = fakeButton({ client = "forever" })
    local offer = button:Offer(10, 5)
    test.assertTrue(offer ~= nil)
    test.assertTrue(button:Craft(10, 5))
    test.assertEqual(1, #calls)
    test.assertEqual(offer.count, calls[1][2])
    test.assertEqual(nil, (fakeButton({ client = "forever", counts = {} }):Offer(10, 5)), "gone at 0")
end)

test.test("MaxCrafts treats a reagent with no count as not craftable", function()
    local broken = { reagents = { { itemIDs = { 1 } } } }
    test.assertEqual(0, CraftPlan.MaxCrafts(broken, function() return 99 end))
    broken = { reagents = { { itemIDs = { 1 }, count = 1 }, { count = 2 } } }
    test.assertEqual(0, CraftPlan.MaxCrafts(broken, function() return 99 end))
    broken = { reagents = { { count = 2 } } }
    test.assertEqual(0, CraftPlan.MaxCrafts(broken, function() return 99 end))
end)

test.test("the adapter stops on combat, a closed window and another profession", function()
    local button, calls = fakeButton({ combat = true })
    local ok, reason = button:Craft(10, 5)
    test.assertFalse(ok)
    test.assertEqual(CraftPlan.STOP_COMBAT, reason)
    button, calls = fakeButton({ windowOpen = false })
    test.assertEqual(nil, button:Offer(10, 5))
    test.assertFalse(button:Craft(10, 5))
    local other
    other, calls = fakeButton({ openKey = "164" })
    test.assertEqual(nil, other:Offer(10, 5))
    test.assertFalse(other:Craft(10, 5))
    test.assertEqual(0, #calls)
end)

test.test("the adapter hides the button for a recipe that isn't known", function()
    local button = fakeButton({ status = "unscanned" })
    test.assertEqual(nil, button:Offer(10, 5))
end)

test.test("the adapter swallows a craft call that raises", function()
    local button = fakeButton({ raises = true })
    test.assertFalse(button:Craft(10, 5))
end)

test.test("the adapter has no button once the reagents are gone", function()
    local button = fakeButton({ counts = {} })
    test.assertEqual(nil, button:Offer(10, 5))
end)

-- Supply rows count items, not crafts.
test.test("CraftsFor rounds the items up to whole crafts by the recipe's yield", function()
    test.assertEqual(5, CraftPlan.CraftsFor(5, 1))
    test.assertEqual(3, CraftPlan.CraftsFor(5, 2))
    test.assertEqual(2, CraftPlan.CraftsFor(4, 2))
    test.assertEqual(5, CraftPlan.CraftsFor(5, nil), "no yield counts as 1")
    test.assertEqual(5, CraftPlan.CraftsFor(5, 0))
    test.assertEqual(0, CraftPlan.CraftsFor(0, 1))
    test.assertEqual(0, CraftPlan.CraftsFor(nil, 1))
end)

test.test("OfferForItems offers the capped crafts for a Supply row's item count", function()
    local button = fakeButton()
    local offer, wanted = button:OfferForItems(10, 5)
    test.assertEqual("Craft 3 of 5", offer.text)
    test.assertEqual(5, wanted)
    local roomy = fakeButton({ counts = { [FISH] = 100, [SPICE] = 100 } })
    offer, wanted = roomy:OfferForItems(10, 4)
    test.assertEqual("Craft 4", offer.text)
    test.assertEqual(4, wanted)
end)

test.test("OfferForItems follows the same gate and safety as the Kit button", function()
        test.assertEqual(nil, (fakeButton({ call = false }):OfferForItems(10, 5)))
    test.assertEqual(nil, (fakeButton({ windowOpen = false }):OfferForItems(10, 5)))
    test.assertEqual(nil, (fakeButton({ openKey = "164" }):OfferForItems(10, 5)))
    test.assertEqual(nil, (fakeButton({ status = "unscanned" }):OfferForItems(10, 5)))
    test.assertEqual(nil, (fakeButton({ counts = {} }):OfferForItems(10, 5)), "gone at 0")
    local button, calls = fakeButton({ combat = true })
    test.assertFalse(button:Craft(10, 5))
    test.assertEqual(0, #calls)
end)

-- CodeRabbit on PR #126 (architecture): a Supply-only craft leaves the bag
-- stock the plan already sends to an alt.
test.test("Offer keeps reserved bag stock out of the cap, even over the client's numAvailable", function()
    local options = open({ have = bags({ [FISH] = 10, [SPICE] = 10 }), numAvailable = 5,
        reserved = { [FISH] = 6 } })
    test.assertEqual(2, CraftPlan.Offer(options).count, "10 Raw Fish less 6 sent: 2 crafts of 2")
    options.reserved = { [FISH] = 10 }
    test.assertEqual(nil, CraftPlan.Offer(options), "every Raw Fish is spoken for")
    options.reserved = { [99] = 10 }
    test.assertEqual(5, CraftPlan.Offer(options).count, "a reagent the recipe doesn't use changes nothing")
end)

test.test("a saved Craft into recipe is offered and crafted as chosen, not the one picked by output", function()
    local button, calls = fakeButton({ second = true, openKey = "333" })
    local offer = button:Offer(10, 5, nil, 901)
    test.assertEqual(901, offer.recipeID)
    test.assertTrue(button:Craft(10, 5, nil, 901))
    test.assertEqual(901, calls[1][1])
    test.assertEqual(nil, button:Offer(10, 5), "the output's own pick (900) is not in the open profession")
    local other = fakeButton({ second = true, openKey = "185" })
    test.assertEqual(nil, other:Offer(10, 5, nil, 901), "the chosen recipe's profession is not open")
end)
