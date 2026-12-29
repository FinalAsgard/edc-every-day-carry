local test = require("tests.test_helper")

-- A planned craft's tools and places: held like a need of 1 (even when a list
-- limits the tool), taken out of the bank, alerted when missing, and places
-- only as a hint.
local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua",
    "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua",
    "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Requirement.lua",
    "Core/ListEditing.lua", "Core/EditableList.lua", "Core/CarrySummary.lua", "Core/Library.lua",
    "Core/ActiveRequirements.lua", "Core/CarryState.lua", "Core/SupplyPlan.lua", "Core/SupplyGroups.lua",
    "Core/BankSnapshot.lua", "Core/CharacterSnapshot.lua", "Core/PlaceJobs.lua", "Core/ErrandPlan.lua",
    "Core/CraftTools.lua")

local KIT, TWINE, FLINT = 10, 20, 30
local NAMES = { [KIT] = "Basic Campfire Kit", [TWINE] = "Twine", [FLINT] = "Flint and Tinder" }

local function carry(itemID, count)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = false, anyRank = false }
end

local function limit(itemID, count)
    return { itemID = itemID, mode = "limit", count = count, allowExtras = false, anyRank = false }
end

-- Aria crafts the kit from twine, with Flint and Tinder as a tool (when
-- `tools` is not false) and an Anvil as a place.
local function newWorld(options)
    options = options or {}
    local database = addon.Persistence.NewDatabase()
    local record = addon.Persistence.NewCharacter("Aria")
    database.characters.aria = record
    record.characterList = options.base or { carry(KIT, 2) }
    database.universalList = options.universal or {}
    local library = addon.Library.Create(database)
    local world = { database = database, record = record }
    world.state = addon.CarryState.Create({
        base = record.characterList,
        universal = database.universalList,
        characterName = "Aria",
        nameOf = function(itemID)
            return NAMES[itemID] or ("Thing " .. itemID)
        end,
        library = library,
        characterKey = "aria",
        recipeContext = function()
            return { { key = "185", name = "Cooking" } }, true
        end,
    })
    addon.RecipeBook.Record(record.recipes, { key = "185", name = "Cooking", recipes = { {
        itemID = KIT, recipeID = 1, minYield = 1, reagents = { { itemIDs = { TWINE }, count = 2 } },
        tools = options.tools ~= false and { { name = "Flint and Tinder", itemID = FLINT } } or nil,
        places = { "Anvil" } } } }, 1)
    addon.CharacterRoutes.SetSource(record, KIT, "craft", "aria", "Aria", "aria")
    return world
end

local function bank(world, counts)
    addon.BankSnapshot.Record(world.record.bank, counts, 100)
end

local function stillNeed(summary, itemID)
    local index
    for index = 1, #summary.stillNeed do
        if summary.stillNeed[index].itemID == itemID then
            return summary.stillNeed[index]
        end
    end
end

local function bankCount(world)
    return function(itemID)
        return addon.BankSnapshot.Count(world.record.bank, itemID)
    end
end

test.test("a banked tool is a shortfall of 1 the bank's Take errand withdraws", function()
    local world = newWorld()
    world.state:SetCounts({ [TWINE] = 4 })
    bank(world, { [FLINT] = 1 })
    local jobs = world.state:Jobs(bankCount(world))
    local found
    local index
    for index = 1, #jobs.stillNeed do
        if jobs.stillNeed[index].itemID == FLINT then
            found = jobs.stillNeed[index]
        end
    end
    test.assertEqual(1, found.shortfall)
    test.assertEqual(1, found.inBank)
    local row = stillNeed(world.state:Summary(), FLINT)
    test.assertEqual("for Basic Campfire Kit", addon.DerivedNeeds.ForText(row.derived, world.state.nameOf))
end)

test.test("a limited tool stays in the bags while a craft needs it, then falls back", function()
    local world = newWorld({ universal = { limit(FLINT, 0) } })
    world.state:SetCounts({ [FLINT] = 1 })
    local summary = world.state:Summary()
    test.assertEqual(0, #summary.leaveBehind, "held like a need of 1 despite Leave behind 0")
    -- No craft needs it any more: the kit is covered.
    world.state:SetCounts({ [FLINT] = 1, [KIT] = 2 })
    summary = world.state:Summary()
    test.assertEqual(1, #summary.leaveBehind, "normal rules apply again")
    test.assertEqual(FLINT, summary.leaveBehind[1].itemID)
    test.assertEqual(1, summary.leaveBehind[1].extra)
end)

test.test("a tool in neither bags nor bank is an alert, never a shortfall to buy", function()
    local world = newWorld()
    world.state:SetCounts({ [TWINE] = 4 })
    bank(world, {})
    local summary = world.state:Summary()
    test.assertEqual(nil, stillNeed(summary, FLINT))
    test.assertEqual("Needs Flint and Tinder", addon.CraftTools.MissingText(summary.craftNotes[KIT]))
    local jobs = world.state:Jobs(bankCount(world))
    local index
    for index = 1, #jobs.stillNeed do
        test.assertEqual(true, jobs.stillNeed[index].itemID ~= FLINT)
    end
end)

test.test("a place is a hint only: never a need, errand or shortfall", function()
    local world = newWorld({ tools = false })
    world.state:SetCounts({ [TWINE] = 4 })
    bank(world, {})
    local summary = world.state:Summary()
    test.assertEqual("Needs: Anvil", addon.CraftTools.PlaceText(summary.craftNotes[KIT]))
    test.assertEqual(nil, addon.CraftTools.MissingText(summary.craftNotes[KIT]))
    local index
    for index = 1, #summary.stillNeed do
        test.assertEqual(true, summary.stillNeed[index].itemID == KIT or summary.stillNeed[index].itemID == TWINE)
    end
    test.assertEqual(nil, stillNeed(summary, FLINT))
end)

test.test("a tool is held for Craft into too", function()
    local world = newWorld({ base = {}, universal = { limit(FLINT, 0), limit(TWINE, 0) } })
    world.state:SetAction(TWINE, "craft", nil, nil, 1)
    world.state:SetCounts({ [TWINE] = 4, [FLINT] = 1 })
    local summary = world.state:Summary()
    local twine
    local index
    for index = 1, #summary.leaveBehind do
        if summary.leaveBehind[index].itemID == TWINE then
            twine = summary.leaveBehind[index]
        end
        test.assertEqual(true, summary.leaveBehind[index].itemID ~= FLINT, "the tool is held, not left behind")
    end
    test.assertEqual(4, twine.extra)
end)

test.test("CraftTools.Hold changes nothing for a tool already needed", function()
    local requirements = { [FLINT] = { itemID = FLINT, min = 2, max = 3, extrasAllowed = false, maxMode = "carry" } }
    local held = addon.CraftTools.Hold(requirements, { [FLINT] = { from = { { craftedItemID = KIT, crafts = 1,
        perCraft = 1, tool = true } } } }, function() return "x" end)
    test.assertEqual(2, held[FLINT].min)
    test.assertEqual(3, held[FLINT].max)
end)

test.test("a tool scanned without an item ID is found by name, else flagged missing", function()
    local world = newWorld({ universal = { limit(FLINT, 0) } })
    world.record.recipes["185"].recipes[KIT].tools = { { name = "Flint and Tinder" } }
    world.state:SetCounts({ [TWINE] = 4 })
    bank(world, {})
    local summary = world.state:Summary()
    test.assertEqual("Needs Flint and Tinder", addon.CraftTools.MissingText(summary.craftNotes[KIT]),
        "a tool never seen is still a missing tool, not silence")
    world.state:SetCounts({ [TWINE] = 4, [FLINT] = 1 })
    summary = world.state:Summary()
    test.assertEqual(nil, addon.CraftTools.MissingText(summary.craftNotes[KIT]))
    local index
    for index = 1, #summary.leaveBehind do
        test.assertEqual(true, summary.leaveBehind[index].itemID ~= FLINT, "held once found by name")
    end
end)

test.test("CraftTools.Plan keeps the requirements of two recipes for one output, each once", function()
    local crafts = {
        { itemID = 500, recipe = { tools = { { name = "Hammer", itemID = 7 } }, places = { "Anvil" } } },
        { itemID = 500, recipe = { tools = { { name = "Hammer", itemID = 7 }, { name = "Tongs" } },
            places = { "Anvil", "Forge" } } },
    }
    local plan = addon.CraftTools.Plan(crafts, function(itemID)
        return itemID == 7 and 1 or 0
    end)
    test.assertEqual(1, #plan.holds[7].from, "the Hammer is held once for the output")
    test.assertEqual("Tongs", table.concat(plan.notes[500].missing, ","), "the second recipe's tool is not lost")
    test.assertEqual("Anvil,Forge", table.concat(plan.notes[500].places, ","))
end)
