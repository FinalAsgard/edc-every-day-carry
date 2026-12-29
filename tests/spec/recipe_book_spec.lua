local test = require("tests.test_helper")

local addon = test.newAddon("Core/RecipeBook.lua")
local RecipeBook = addon.RecipeBook

local function scan(key, name, recipes)
    return { key = key, name = name, recipes = recipes }
end

local function recipe(itemID, recipeID, minYield, reagents)
    return { itemID = itemID, recipeID = recipeID, minYield = minYield,
        reagents = reagents or { { itemIDs = { 700 }, count = 1 } } }
end

test.test("Record replaces the profession's entries as a whole", function()
    local cache = {}
    test.assertTrue(RecipeBook.Record(cache, scan("185", "Cooking", { recipe(500, 11, 1), recipe(501, 12, 1) }), 100))
    test.assertEqual("Cooking", cache["185"].name)
    test.assertEqual(100, cache["185"].scannedAt)
    test.assertEqual(11, cache["185"].recipes[500].recipeID)
    RecipeBook.Record(cache, scan("185", "Cooking", { recipe(501, 12, 1) }), 200)
    test.assertEqual(nil, cache["185"].recipes[500], "a recipe that is gone drops out")
    test.assertEqual(200, cache["185"].scannedAt)
    RecipeBook.Record(cache, scan("171", "Alchemy", { recipe(600, 21, 1) }), 300)
    test.assertEqual(12, cache["185"].recipes[501].recipeID, "another profession is untouched")
    test.assertFalse(RecipeBook.Record(cache, { name = "x", recipes = {} }, 1), "a scan needs a key")
end)

test.test("Record skips malformed recipes and keeps the best of two for one item", function()
    local cache = {}
    RecipeBook.Record(cache, scan("185", "Cooking", {
        recipe(500, 11, 0),
        recipe(501, 12, 1, { { itemIDs = {}, count = 1 } }),
        recipe(502, 13, 1, { { itemIDs = { 7 }, count = 0 } }),
        recipe(503, 14, 1, {}),
        recipe(504, 15, 1),
        recipe(504, 16, 3),
        recipe(504, 14, 3),
    }), 1)
    test.assertEqual(nil, cache["185"].recipes[500])
    test.assertEqual(nil, cache["185"].recipes[501])
    test.assertEqual(nil, cache["185"].recipes[502])
    test.assertEqual(nil, cache["185"].recipes[503])
    test.assertEqual(14, cache["185"].recipes[504].recipeID, "highest yield, then lowest recipe ID")
    test.assertEqual(3, cache["185"].recipes[504].minYield)
end)

test.test("Forget drops a profession and Stale marks one for a rescan", function()
    local cache = {}
    RecipeBook.Record(cache, scan("185", "Cooking", { recipe(500, 11, 1) }), 1)
    RecipeBook.MarkStale(cache, "185")
    test.assertTrue(RecipeBook.IsStale(cache, "185"))
    RecipeBook.Record(cache, scan("185", "Cooking", { recipe(500, 11, 1) }), 2)
    test.assertFalse(RecipeBook.IsStale(cache, "185"), "a scan clears it")
    test.assertTrue(RecipeBook.Forget(cache, "185"))
    test.assertFalse(RecipeBook.Forget(cache, "185"))
    test.assertFalse(RecipeBook.Scanned(cache, "185"))
end)

test.test("Lookup reports known, unscanned, unknown and unavailable", function()
    local cache = {}
    local professions = { { key = "185", name = "Cooking" }, { key = "171", name = "Alchemy" } }
    RecipeBook.Record(cache, scan("185", "Cooking", { recipe(500, 11, 2) }), 1)

    local status, found, extra = RecipeBook.Lookup(cache, 500, professions)
    test.assertEqual("known", status)
    test.assertEqual(11, found.recipeID)
    test.assertEqual("Cooking", extra)

    status, found, extra = RecipeBook.Lookup(cache, 999, professions)
    test.assertEqual("unscanned", status)
    test.assertEqual(nil, found)
    test.assertEqual("Alchemy", extra[1], "names the professions not read yet")
    test.assertEqual(1, #extra)

    RecipeBook.Record(cache, scan("171", "Alchemy", {}), 2)
    test.assertEqual("unknown", (RecipeBook.Lookup(cache, 999, professions)))
    test.assertEqual("unavailable", (RecipeBook.Lookup(cache, 500, professions, false)))
    test.assertEqual("unscanned", (RecipeBook.Lookup({}, 500, nil)), "professions that can't be read")
end)

test.test("Lookup picks the highest minimum yield, then the lowest recipe ID, across professions", function()
    local cache = {}
    RecipeBook.Record(cache, scan("1", "A", { recipe(500, 30, 1) }), 1)
    RecipeBook.Record(cache, scan("2", "B", { recipe(500, 20, 2) }), 1)
    RecipeBook.Record(cache, scan("3", "C", { recipe(500, 10, 2) }), 1)
    local _, found, extra = RecipeBook.Lookup(cache, 500, {})
    test.assertEqual(10, found.recipeID)
    test.assertEqual("C", extra)
end)

test.test("Repair keeps only well-formed professions and recipe entries", function()
    local repaired = RecipeBook.Repair({
        ["185"] = { name = "Cooking", scannedAt = 5, stale = true, recipes = {
            [500] = { recipeID = 11, minYield = 1, reagents = { { itemIDs = { 700, 701 }, count = 2 } } },
            [501] = { recipeID = 12, minYield = -1, reagents = { { itemIDs = { 700 }, count = 1 } } },
            [502] = { recipeID = 13, minYield = 1, reagents = { { itemIDs = { 700 }, count = 0 } } },
            [503] = { recipeID = 14, minYield = 1, reagents = { { itemIDs = {}, count = 1 } } },
            [504] = "junk",
            [-5] = { recipeID = 15, minYield = 1, reagents = { { itemIDs = { 700 }, count = 1 } } },
            future = { recipeID = 16, minYield = 1, reagents = { { itemIDs = { 700 }, count = 1 } } },
        } },
        [7] = { name = "bad key", recipes = {} },
        ["171"] = "junk",
        ["164"] = { recipes = "junk" },
    })
    test.assertEqual("Cooking", repaired["185"].name)
    test.assertEqual(5, repaired["185"].scannedAt)
    test.assertTrue(repaired["185"].stale)
    test.assertEqual(701, repaired["185"].recipes[500].reagents[1].itemIDs[2])
    local count = 0
    for _ in pairs(repaired["185"].recipes) do
        count = count + 1
    end
    test.assertEqual(1, count)
    test.assertEqual(nil, repaired[7])
    test.assertEqual(nil, repaired["171"])
    test.assertEqual("164", repaired["164"].name)
    test.assertEqual(0, #repaired["164"].recipes)
    test.assertEqual(0, #RecipeBook.Repair("junk"))
end)

test.test("Clear empties a recipe cache in place and ClearAll touches only recipes", function()
    local cache = {}
    RecipeBook.Record(cache, scan("185", "Cooking", { recipe(500, 11, 1) }), 1)
    RecipeBook.Record(cache, scan("171", "Alchemy", { recipe(600, 21, 1) }), 1)
    local same = cache
    test.assertEqual(2, RecipeBook.Clear(cache))
    test.assertTrue(same == cache and next(cache) == nil)
    test.assertFalse(RecipeBook.Scanned(cache, "185"))
    test.assertEqual(0, RecipeBook.Clear(nil))

    local characters = { a = { recipes = {}, characterList = { 1 } }, b = { recipes = {}, ignores = { x = 1 } } }
    RecipeBook.Record(characters.a.recipes, scan("185", "Cooking", { recipe(500, 11, 1) }), 1)
    RecipeBook.Record(characters.b.recipes, scan("171", "Alchemy", { recipe(600, 21, 1) }), 1)
    local dropped, seen = RecipeBook.ClearAll(characters)
    test.assertEqual(2, dropped)
    test.assertEqual(2, seen)
    test.assertEqual(1, characters.a.characterList[1], "other data stays")
    test.assertEqual(1, characters.b.ignores.x)
end)

test.test("ByReagent lists the recipes that use an item, with the count per craft", function()
    local cache = {}
    RecipeBook.Record(cache, scan("165", "Leatherworking", {
        recipe(900, 31, 1, { { itemIDs = { 700 }, count = 5 }, { itemIDs = { 701 }, count = 1 } }),
        recipe(901, 32, 1, { { itemIDs = { 702 }, count = 2 } }),
        recipe(899, 33, 1, { { itemIDs = { 700, 703 }, count = 3 } }),
    }), 1)
    local found = RecipeBook.ByReagent(cache, 700)
    test.assertEqual(2, #found)
    test.assertEqual(899, found[1].itemID, "by crafted item ID")
    test.assertEqual(3, found[1].perCraft, "a slot accepting several ranks counts")
    test.assertEqual(900, found[2].itemID)
    test.assertEqual(5, found[2].perCraft)
    test.assertEqual(31, found[2].recipeID)
    test.assertEqual("Leatherworking", found[2].profession)
    test.assertEqual(0, #RecipeBook.ByReagent(cache, 999), "no recipe uses it")
    test.assertEqual(0, #RecipeBook.ByReagent(nil, 700))
end)

test.test("CraftCount rounds up", function()
    test.assertEqual(3, RecipeBook.CraftCount(12, 5))
    test.assertEqual(2, RecipeBook.CraftCount(10, 5))
    test.assertEqual(1, RecipeBook.CraftCount(1, 5))
    test.assertEqual(0, RecipeBook.CraftCount(0, 5))
    test.assertEqual(0, RecipeBook.CraftCount(5, 0))
end)

test.test("Borrow rounds up and lends only from the bank's storage amount", function()
    -- 12 surplus, 5 per craft, storage 40, bank 40: 3 crafts, 3 borrowed
    local plan = RecipeBook.Borrow(12, 5, 40, 40)
    test.assertEqual(3, plan.count)
    test.assertEqual(3, plan.borrow)
    test.assertEqual(true, plan.covered)
    test.assertEqual(0, RecipeBook.Borrow(10, 5, 40, 40).borrow, "exact multiple borrows nothing")
    test.assertEqual(true, RecipeBook.Borrow(10, 5, nil, nil).covered, "nothing to borrow needs no bank")
end)

test.test("Borrow plans on the pool: Take or Stash, never both (perCraft 5, storage 40)", function()
    local a = RecipeBook.Borrow(12, 5, 40, 40)
    test.assertEqual(3, a.count, "pool 52, over 12")
    test.assertEqual(3, a.borrow, "Take 3, bank ends 37")
    test.assertEqual(0, a.stash)
    local b = RecipeBook.Borrow(12, 5, 40, 37)
    test.assertEqual(2, b.count, "pool 49, over 9")
    test.assertEqual(2, b.stash, "Stash 2, bank ends 39")
    test.assertEqual(0, b.borrow)
    local c = RecipeBook.Borrow(3, 5, 40, 36)
    test.assertEqual(0, c.count, "pool 39, over -1: no craft")
    test.assertEqual(3, c.stash)
    test.assertEqual(true, c.covered)
    local bank, surplus
    for bank = 0, 60, 3 do
        for surplus = 1, 30 do
            local plan = RecipeBook.Borrow(surplus, 5, 40, bank)
            test.assertEqual(true, plan.borrow == 0 or plan.stash == 0, "never both")
        end
    end
end)

test.test("Borrow is not covered when the bank can't lend the Take", function()
    test.assertEqual(false, RecipeBook.Borrow(12, 5, 2, 50).covered, "Take 48 from a bank holding 2 of its storage amount")
    test.assertEqual(false, RecipeBook.Borrow(12, 5, nil, 40).covered, "no storage amount, a borrow needed")
    test.assertEqual(false, RecipeBook.Borrow(12, 5, 40, nil).covered, "bank never seen, a borrow needed")
    test.assertEqual(true, RecipeBook.Borrow(10, 5, nil, nil).covered, "exact multiple needs nothing")
    test.assertEqual(2, RecipeBook.Borrow(10, 5, 40, nil).count)
    test.assertEqual(0, RecipeBook.Borrow(0, 5, 40, 40).count)
end)

test.test("recipe requirements are kept, cleaned, exposed, and old entries without them still load", function()
    local cache = {}
    RecipeBook.Record(cache, { key = "185", name = "Cooking", recipes = { { itemID = 500, recipeID = 11, minYield = 1,
        reagents = { { itemIDs = { 700 }, count = 1 } },
        tools = { { name = "Flint and Tinder", itemID = 800 }, { name = "" }, { itemID = 5 } },
        places = { "Anvil", 7 } } } }, 1)
    local recipe = cache["185"].recipes[500]
    test.assertEqual(1, #recipe.tools)
    test.assertEqual(800, recipe.tools[1].itemID)
    test.assertEqual("Anvil", recipe.places[1])
    local tools, places = RecipeBook.Requirements(recipe)
    test.assertEqual("Flint and Tinder", tools[1].name)
    test.assertEqual(1, #places)
    local repaired = RecipeBook.Repair(cache)
    test.assertEqual("Anvil", repaired["185"].recipes[500].places[1], "survives repair")
    local old = { recipeID = 12, minYield = 1, reagents = { { itemIDs = { 700 }, count = 1 } } }
    local oldTools, oldPlaces = RecipeBook.Requirements(RecipeBook.Repair({ ["1"] = { recipes = { [501] = old } } })["1"].recipes[501])
    test.assertEqual(0, #oldTools)
    test.assertEqual(0, #oldPlaces)
end)
