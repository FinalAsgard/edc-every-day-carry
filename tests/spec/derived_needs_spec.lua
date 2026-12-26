local test = require("tests.test_helper")

local addon = test.newAddon("Core/Requirement.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua")
local Requirement, DerivedNeeds = addon.Requirement, addon.DerivedNeeds

local COOKED, RAW, SPICE, BREAD, FLOUR = 10, 20, 30, 40, 50
local NAMES = { [COOKED] = "Cooked Fish", [RAW] = "Raw Fish", [SPICE] = "Mild Spices", [BREAD] = "Spiced Bread",
    [FLOUR] = "Flour" }

local function nameOf(itemID)
    return NAMES[itemID]
end

local function carry(itemID, count)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = false }
end

local function limit(itemID, count)
    return { itemID = itemID, mode = "limit", count = count }
end

local function reagent(itemID, count, ...)
    return { itemIDs = { itemID, ... }, count = count }
end

local RECIPES = {
    [COOKED] = { recipeID = 1, minYield = 1, reagents = { reagent(RAW, 1), reagent(SPICE, 1) } },
    [BREAD] = { recipeID = 2, minYield = 1, reagents = { reagent(FLOUR, 1), reagent(SPICE, 1) } },
    [RAW] = { recipeID = 3, minYield = 1, reagents = { reagent(FLOUR, 9) } },
}

-- options: entries (one list), craftSelf (set of item IDs), stock, carried,
-- recipes (default RECIPES), status (override every lookup), ignored (set).
local function build(options)
    local requirements = Requirement.Build({ { name = "Base", entries = options.entries } })
    local recipes = options.recipes or RECIPES
    return DerivedNeeds.Build({
        requirements = requirements,
        isCraftSelf = function(itemID)
            return (options.craftSelf or {})[itemID] == true
        end,
        stock = function(itemID)
            return (options.stock or {})[itemID] or 0
        end,
        carried = function(itemID)
            return (options.carried or {})[itemID] or 0
        end,
        recipe = function(itemID)
            if options.status ~= nil then
                return options.status, nil, options.extra
            end
            if recipes[itemID] ~= nil then
                return "known", recipes[itemID], "Cooking"
            end
            return "unknown"
        end,
        ignored = function(itemID)
            return (options.ignored or {})[itemID] == true
        end,
    }), requirements
end

test.test("the shortfall counts bags and bank, and each reagent needs crafts x per craft", function()
    local result = build({ entries = { carry(COOKED, 5) }, craftSelf = { [COOKED] = true },
        stock = { [COOKED] = 2 } })

    test.assertEqual(3, result.crafts[COOKED].shortfall)
    test.assertEqual(3, result.crafts[COOKED].crafts)
    test.assertEqual("known", result.crafts[COOKED].status)
    test.assertEqual(3, result.derived[RAW].count)
    test.assertEqual(3, result.derived[SPICE].count)
    test.assertEqual(COOKED, result.derived[RAW].from[1].craftedItemID)
    test.assertEqual(1, result.derived[RAW].from[1].perCraft)
end)

test.test("crafts round up by the recipe's minimum yield", function()
    local recipes = { [COOKED] = { recipeID = 1, minYield = 2, reagents = { reagent(RAW, 3) } } }
    local result = build({ entries = { carry(COOKED, 5) }, craftSelf = { [COOKED] = true }, recipes = recipes })

    test.assertEqual(5, result.crafts[COOKED].shortfall)
    test.assertEqual(3, result.crafts[COOKED].crafts, "ceil(5 / 2)")
    test.assertEqual(9, result.derived[RAW].count, "3 crafts x 3 each")
end)

test.test("a reagent shared by two recipes adds up their needs", function()
    local result = build({ entries = { carry(COOKED, 2), carry(BREAD, 3) },
        craftSelf = { [COOKED] = true, [BREAD] = true } })

    test.assertEqual(5, result.derived[SPICE].count)
    test.assertEqual(2, #result.derived[SPICE].from)
    test.assertEqual(3, result.derived[FLOUR].count)
end)

test.test("only Craft (self) items derive, and needs go away once the shortfall is 0", function()
    test.assertEqual(nil, next(build({ entries = { carry(COOKED, 5) } }).derived), "not Craft (self)")
    local done = build({ entries = { carry(COOKED, 5) }, craftSelf = { [COOKED] = true },
        stock = { [COOKED] = 5 } })
    test.assertEqual(0, done.crafts[COOKED].crafts)
    test.assertEqual(nil, next(done.derived))
end)

-- The maintainer's chain (issue #128): Mystic Heavy Armor Kit needs a Heavy
-- Armor Kit, which needs Heavy Leather. Both kits are Craft (self).
local MYSTIC, KIT, LEATHER = 100, 110, 120
NAMES[MYSTIC], NAMES[KIT], NAMES[LEATHER] = "Mystic Heavy Armor Kit", "Heavy Armor Kit", "Heavy Leather"
local CHAIN = {
    [MYSTIC] = { recipeID = 10, minYield = 1, reagents = { reagent(KIT, 1), reagent(SPICE, 1) } },
    [KIT] = { recipeID = 11, minYield = 1, reagents = { reagent(LEATHER, 5) } },
}

test.test("a derived reagent that is Craft (self) crafts its shortfall and derives its own reagents", function()
    local result = build({ entries = { carry(MYSTIC, 4) }, craftSelf = { [MYSTIC] = true, [KIT] = true },
        recipes = CHAIN, stock = { [MYSTIC] = 1, [KIT] = 1, [LEATHER] = 3 } })

    test.assertEqual(3, result.crafts[MYSTIC].crafts)
    test.assertEqual(0, result.crafts[MYSTIC].depth)
    test.assertEqual(3, result.derived[KIT].count, "3 Mystic crafts x 1 kit")
    test.assertEqual(2, result.crafts[KIT].shortfall, "3 needed, 1 in stock")
    test.assertEqual(2, result.crafts[KIT].crafts)
    test.assertEqual(1, result.crafts[KIT].depth)
    test.assertEqual("Craft 2", DerivedNeeds.CraftText(result.crafts[KIT]))
    test.assertEqual(10, result.derived[LEATHER].count, "2 kit crafts x 5 leather (stock counts on the row)")
    test.assertEqual(KIT, result.derived[LEATHER].from[1].craftedItemID)
end)

test.test("the passes go on until the depths settle, not only the needs", function()
    -- A needs B, B needs C, C needs D; all listed once. B and C yield 2, so
    -- the needs settle on pass 2 while C's depth only reaches 2 on pass 3.
    local A, B, C, D = 201, 202, 203, 204
    local recipes = {
        [A] = { recipeID = 21, minYield = 1, reagents = { reagent(B, 1) } },
        [B] = { recipeID = 22, minYield = 2, reagents = { reagent(C, 1) } },
        [C] = { recipeID = 23, minYield = 2, reagents = { reagent(D, 1) } },
    }
    local result = build({ entries = { carry(A, 1), carry(B, 1), carry(C, 1) },
        craftSelf = { [A] = true, [B] = true, [C] = true }, recipes = recipes })
    test.assertEqual(0, result.crafts[A].depth)
    test.assertEqual(1, result.crafts[B].depth)
    test.assertEqual(2, result.crafts[C].depth, "C feeds B, which feeds A")
end)

test.test("a listed intermediate crafts its list min plus its derived need", function()
    local result = build({ entries = { carry(MYSTIC, 2), carry(KIT, 3) },
        craftSelf = { [MYSTIC] = true, [KIT] = true }, recipes = CHAIN, stock = { [KIT] = 1 } })

    test.assertEqual(2, result.derived[KIT].count)
    test.assertEqual(4, result.crafts[KIT].shortfall, "3 listed + 2 for Mystic - 1 in stock")
    test.assertEqual(4, result.crafts[KIT].crafts)
    test.assertEqual(20, result.derived[LEATHER].count)
end)

test.test("a derived reagent that isn't Craft (self) derives nothing below it", function()
    local result = build({ entries = { carry(MYSTIC, 2) }, craftSelf = { [MYSTIC] = true }, recipes = CHAIN })
    test.assertEqual(2, result.derived[KIT].count)
    test.assertEqual(nil, result.crafts[KIT])
    test.assertEqual(nil, result.derived[LEATHER])
end)

test.test("a Limit reagent of an intermediate gets the derived need added", function()
    local requirements = Requirement.Build({ { name = "Base", entries = { carry(MYSTIC, 2), limit(LEATHER, 0) } } })
    local result = DerivedNeeds.Build({
        requirements = requirements,
        isCraftSelf = function(itemID)
            return itemID == MYSTIC or itemID == KIT
        end,
        stock = function()
            return 0
        end,
        recipe = function(itemID)
            if CHAIN[itemID] ~= nil then
                return "known", CHAIN[itemID], "Leatherworking"
            end
            return "unknown"
        end,
    })
    local merged = DerivedNeeds.Apply(requirements, result.derived, nameOf)
    test.assertEqual(10, merged[LEATHER].min, "Never becomes carry 10")
    test.assertEqual(10, merged[LEATHER].max)
    test.assertEqual("Craft: Heavy Armor Kit", merged[LEATHER].minSource)
    test.assertEqual(2, merged[KIT].min)
end)

test.test("a two-item cycle of Craft (self) recipes terminates without growing", function()
    local A, B = 200, 210
    local recipes = {
        [A] = { recipeID = 20, minYield = 1, reagents = { reagent(B, 1) } },
        [B] = { recipeID = 21, minYield = 1, reagents = { reagent(A, 1) } },
    }
    local result = build({ entries = { carry(A, 2) }, craftSelf = { [A] = true, [B] = true }, recipes = recipes })
    test.assertEqual(2, result.crafts[A].crafts, "the cycle never feeds back into A's crafts")
    test.assertEqual(2, result.crafts[B].crafts)
    test.assertEqual(2, result.derived[B].count)
    test.assertEqual(2, result.derived[A].count, "the need still shows")
    local self = build({ entries = { carry(A, 2) }, craftSelf = { [A] = true },
        recipes = { [A] = { recipeID = 20, minYield = 1, reagents = { reagent(A, 1) } } } })
    test.assertEqual(2, self.crafts[A].crafts, "a recipe that uses its own item")
end)

test.test("an ignored crafted item (not on the requirements) derives nothing", function()
    local result = build({ entries = {}, craftSelf = { [COOKED] = true } })
    test.assertEqual(nil, next(result.derived))
    test.assertEqual(nil, next(result.crafts))
end)

test.test("a reagent ignored on recipes is left out of every derived need", function()
    local result = build({ entries = { carry(COOKED, 2), carry(BREAD, 3) },
        craftSelf = { [COOKED] = true, [BREAD] = true }, ignored = { [SPICE] = true } })

    test.assertEqual(nil, result.derived[SPICE])
    test.assertEqual(2, result.derived[RAW].count, "the other reagents stay")
end)

test.test("unscanned, unknown and unavailable recipes derive nothing and keep their status", function()
    local unscanned = build({ entries = { carry(COOKED, 5) }, craftSelf = { [COOKED] = true },
        status = "unscanned", extra = { "Cooking" } })
    test.assertEqual("unscanned", unscanned.crafts[COOKED].status)
    test.assertEqual("Cooking", unscanned.crafts[COOKED].professionNames[1])
    test.assertEqual(nil, next(unscanned.derived))
    local unknown = build({ entries = { carry(COOKED, 5) }, craftSelf = { [COOKED] = true }, status = "unknown" })
    test.assertEqual("unknown", unknown.crafts[COOKED].status)
    test.assertEqual(nil, next(unknown.derived))
    local unavailable = build({ entries = { carry(COOKED, 5) }, craftSelf = { [COOKED] = true },
        status = "unavailable" })
    test.assertEqual(nil, next(unavailable.derived))
end)

test.test("Retail ranks: other ranks carried count toward the slot's need", function()
    local recipes = { [COOKED] = { recipeID = 1, minYield = 1, reagents = { reagent(RAW, 2, 21, 22) } } }
    local result = build({ entries = { carry(COOKED, 5) }, craftSelf = { [COOKED] = true }, recipes = recipes,
        carried = { [21] = 3, [22] = 4 } })

    test.assertEqual(3, result.derived[RAW].count, "10 needed, 7 held in other ranks")
    local covered = build({ entries = { carry(COOKED, 5) }, craftSelf = { [COOKED] = true }, recipes = recipes,
        carried = { [21] = 10 } })
    test.assertEqual(nil, covered.derived[RAW], "fully covered by another rank")
end)

test.test("Retail ranks: a rank a list carries isn't credited, and the credited stock stays protected", function()
    local recipes = { [COOKED] = { recipeID = 1, minYield = 1, reagents = { reagent(RAW, 2, 21, 22) } } }
    local result = build({ entries = { carry(COOKED, 5), carry(21, 2) }, craftSelf = { [COOKED] = true },
        recipes = recipes, carried = { [21] = 3, [22] = 4 } })
    test.assertEqual(5, result.derived[RAW].count, "10 needed: 1 spare of rank 21 (its Carry 2 kept), 4 of 22")
    test.assertEqual(1, result.derived[21].count, "the credited rank-21 item joins its requirement")
    test.assertEqual(4, result.derived[22].count, "rank 22 is kept for the craft, not a Leave behind extra")
    test.assertEqual(COOKED, result.derived[22].from[1].craftedItemID)
end)

test.test("Apply turns a Never into carry d, adds d to a Carry and to a Limit's max", function()
    local requirements = Requirement.Build({ { name = "Junk", entries = { limit(RAW, 0), limit(FLOUR, 4) } },
        { name = "Base", entries = { carry(SPICE, 10) } } })
    local from = { { craftedItemID = COOKED, crafts = 5, perCraft = 1 } }
    local merged = DerivedNeeds.Apply(requirements, {
        [RAW] = { count = 5, from = from },
        [SPICE] = { count = 5, from = from },
        [FLOUR] = { count = 2, from = from },
    }, nameOf)

    test.assertEqual(5, merged[RAW].min)
    test.assertEqual(5, merged[RAW].max)
    test.assertEqual("Craft: Cooked Fish", merged[RAW].minSource)
    test.assertTrue(merged[RAW].minSourceDerived)
    test.assertEqual(15, merged[SPICE].min, "added to the Carry, not the higher")
    test.assertEqual(15, merged[SPICE].max)
    test.assertEqual("Base", merged[SPICE].minSource, "the list that asked keeps its name")
    test.assertEqual(2, merged[FLOUR].min)
    test.assertEqual(6, merged[FLOUR].max)
    test.assertEqual(5, merged[RAW].derivedCount)
    test.assertEqual(COOKED, merged[RAW].derived[1].craftedItemID)
    test.assertEqual(0, requirements[RAW].max, "the lists' requirements are untouched")
end)

test.test("Apply keeps an unbounded max unbounded and adds an item on no list", function()
    local requirements = Requirement.Build({ { name = "Base",
        entries = { { itemID = SPICE, mode = "carry", count = 2, allowExtras = true } } } })
    local from = { { craftedItemID = COOKED, crafts = 3, perCraft = 1 } }
    local merged = DerivedNeeds.Apply(requirements, { [SPICE] = { count = 3, from = from },
        [RAW] = { count = 3, from = from } }, nameOf)

    test.assertEqual(5, merged[SPICE].min)
    test.assertEqual(Requirement.UNBOUNDED, merged[SPICE].max)
    test.assertEqual(3, merged[RAW].min)
    test.assertEqual(3, merged[RAW].max)
    test.assertEqual("Craft: Cooked Fish", merged[RAW].minSource)
end)

test.test("row texts: Craft N, the status lines, and what a reagent is for", function()
    test.assertEqual("Craft 5", DerivedNeeds.CraftText({ status = "known", crafts = 5 }))
    test.assertEqual(nil, DerivedNeeds.CraftText({ status = "known", crafts = 0 }))
    test.assertEqual("Open the profession window that crafts this item",
        DerivedNeeds.CraftText({ status = "unscanned" }))
    test.assertEqual("You don't know this recipe", DerivedNeeds.CraftText({ status = "unknown" }))
    test.assertEqual("This client can't read recipes yet", DerivedNeeds.CraftText({ status = "unavailable" }))
    local one = { { craftedItemID = COOKED, crafts = 5, perCraft = 1 } }
    local two = { one[1], { craftedItemID = BREAD, crafts = 2, perCraft = 3 } }
    test.assertEqual("for Cooked Fish", DerivedNeeds.ForText(one, nameOf))
    test.assertEqual("for 2 recipes", DerivedNeeds.ForText(two, nameOf))
    test.assertEqual("Spiced Bread: 2 crafts × 3", DerivedNeeds.DetailLines(two, nameOf)[2])
    test.assertEqual("Craft: Cooked Fish, Spiced Bread", DerivedNeeds.Label(two, nameOf))
end)

test.test("supply crafts add to the total and are kept apart as supply", function()
    local requirements = Requirement.Build({ { name = "Base", entries = { carry(COOKED, 2) } } })
    local result = DerivedNeeds.Build({
        requirements = requirements,
        isCraftSelf = function()
            return true
        end,
        supply = { [COOKED] = 8, [BREAD] = 4 },
        supplyEligible = function(itemID)
            return itemID == COOKED
        end,
        stock = function()
            return 0
        end,
        recipe = function(itemID)
            if RECIPES[itemID] == nil then
                return "unknown"
            end
            return "known", RECIPES[itemID], "Cooking"
        end,
    })
    test.assertEqual(10, result.crafts[COOKED].crafts)
    test.assertEqual(2, result.crafts[COOKED].ownCrafts)
    test.assertEqual(10, result.derived[RAW].count)
    test.assertEqual(2, result.derived[RAW].own)
    test.assertEqual(8, result.derived[RAW].supply)
    test.assertEqual(nil, result.crafts[BREAD], "not eligible: nothing derived")
    local merged = DerivedNeeds.Apply(requirements, result.derived, nameOf)
    test.assertEqual(2, merged[RAW].derivedOwn)
    test.assertEqual(8, merged[RAW].derivedSupply)
end)

test.test("two listed items that use each other settle on one answer, whatever the pass cap", function()
    local A, B = 200, 210
    local recipes = {
        [A] = { recipeID = 20, minYield = 1, reagents = { reagent(B, 1) } },
        [B] = { recipeID = 21, minYield = 1, reagents = { reagent(A, 1) } },
    }
    local saved = DerivedNeeds.MAX_PASSES
    local passes
    for passes = 4, 6 do
        DerivedNeeds.MAX_PASSES = passes
        local result = build({ entries = { carry(A, 2), carry(B, 2) }, craftSelf = { [A] = true, [B] = true },
            recipes = recipes })
        test.assertEqual(2, result.crafts[A].crafts, "A at a cap of " .. passes)
        test.assertEqual(2, result.crafts[B].crafts, "B at a cap of " .. passes)
    end
    DerivedNeeds.MAX_PASSES = saved
end)

test.test("stock a Supply row already hands over doesn't also cover an alt craft's intermediate", function()
    -- One alt gets the 5 Heavy Armor Kits in stock; another wants 2 Mystic
    -- kits crafted, which takes 2 more Heavy Armor Kits.
    local result = DerivedNeeds.Build({
        requirements = {},
        isCraftSelf = function(itemID)
            return itemID == MYSTIC or itemID == KIT
        end,
        supply = { [MYSTIC] = 2 },
        supplySent = { [KIT] = 5 },
        supplyEligible = function(itemID)
            return itemID == MYSTIC
        end,
        stock = function(itemID)
            return itemID == KIT and 5 or 0
        end,
        recipe = function(itemID)
            if CHAIN[itemID] ~= nil then
                return "known", CHAIN[itemID], "Leatherworking"
            end
            return "unknown"
        end,
    })
    test.assertEqual(2, result.crafts[KIT].crafts)
    test.assertEqual(2, result.crafts[KIT].supplyCrafts)
    test.assertEqual(10, result.derived[LEATHER].supply)
end)
