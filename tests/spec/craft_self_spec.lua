local test = require("tests.test_helper")
local Support = require("tests.requests_support")

-- Craft (self) through CarryState: the maintainer's Cooked Fish walk-through
-- end to end (derived needs, Kit check summary, errands, outlines and the
-- tooltip line).
local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua",
    "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua",
    "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Requirement.lua", "Core/ListEditing.lua", "Core/EditableList.lua",
    "Core/CarrySummary.lua", "Core/Library.lua", "Core/ActiveRequirements.lua", "Core/CarryState.lua",
    "Core/SupplyPlan.lua", "Core/SupplyGroups.lua", "Core/BankSnapshot.lua", "Core/CharacterSnapshot.lua", "Core/PlaceJobs.lua",
    "Core/ErrandPlan.lua", "Core/OutlineAllocation.lua", "Core/TooltipLine.lua", "Core/CraftTools.lua")

local COOKED, RAW, SPICE, BREAD, FLOUR = 10, 20, 30, 40, 50
local NAMES = { [COOKED] = "Cooked Fish", [RAW] = "Raw Fish", [SPICE] = "Mild Spices", [BREAD] = "Spiced Bread",
    [FLOUR] = "Flour" }

local function carry(itemID, count)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = false, anyRank = false }
end

local function limit(itemID, count)
    return { itemID = itemID, mode = "limit", count = count, allowExtras = false, anyRank = false }
end

-- Aria cooks. Cooking (key "185") is read with `recipes`; Raw Fish is on a
-- Junk list as "Never" (limit 0) unless `junk` says otherwise.
local function newWorld(options)
    options = options or {}
    local database = addon.Persistence.NewDatabase()
    local record = addon.Persistence.NewCharacter("Aria")
    database.characters.aria = record
    record.characterList = options.base or { carry(COOKED, 5) }
    database.universalList = options.junk or { limit(RAW, 0) }
    local library = addon.Library.Create(database)
    local world = { database = database, record = record, professions = { { key = "185", name = "Cooking" } },
        available = true }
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
            return world.professions, world.available
        end,
    })
    if options.recipes ~= false then
        addon.RecipeBook.Record(record.recipes, { key = "185", name = "Cooking", recipes = options.recipes or {
            { itemID = COOKED, recipeID = 1, minYield = 2,
                reagents = { { itemIDs = { RAW }, count = 2 }, { itemIDs = { SPICE }, count = 1 } } },
        } }, 1)
    end
    addon.CharacterRoutes.SetSource(record, COOKED, "craft", "aria", "Aria", "aria")
    addon.CharacterRoutes.SetSource(record, SPICE, "vendor")
    return world
end

local function bank(world, counts)
    addon.BankSnapshot.Record(world.record.bank, counts, 100)
end

local function needRow(summary, itemID)
    local index
    for index = 1, #summary.stillNeed do
        if summary.stillNeed[index].itemID == itemID then
            return summary.stillNeed[index]
        end
    end
end

local function leaveRow(summary, itemID)
    local index
    for index = 1, #summary.leaveBehind do
        if summary.leaveBehind[index].itemID == itemID then
            return summary.leaveBehind[index]
        end
    end
end

local function bankCount(world)
    return function(itemID)
        return addon.BankSnapshot.Count(world.record.bank, itemID)
    end
end

local function shortfallsAndExtras(world)
    local jobs = world.state:Jobs(bankCount(world))
    return jobs.stillNeed, jobs.leaveBehind
end

test.test("walk-through: Craft (self) Cooked Fish turns its shortfall into Raw Fish and Mild Spices", function()
    local world = newWorld()
    bank(world, { [COOKED] = 1, [RAW] = 10, [SPICE] = 1 })
    world.state:SetCounts({ [COOKED] = 1 })

    -- 1. The profile wants 5; bags 1 + bank 1, so 3 must be crafted.
    local crafts = world.state:Crafts()
    test.assertEqual(3, crafts[COOKED].shortfall)
    test.assertEqual(2, crafts[COOKED].crafts, "ceil(3 / quantityMin 2)")
    local summary = world.state:Summary()
    local cooked = needRow(summary, COOKED)
    test.assertEqual("known", cooked.craft.status)
    test.assertEqual("Craft 2", addon.DerivedNeeds.CraftText(cooked.craft))

    -- 2. Raw Fish (normally Never) is needed: 2 crafts x 2 each, from the bank.
    local raw = needRow(summary, RAW)
    test.assertEqual(4, raw.need)
    test.assertEqual(COOKED, raw.derived[1].craftedItemID)
    test.assertTrue(raw.sourceDerived, "no list asks for it")
    test.assertEqual(nil, leaveRow(summary, RAW), "no longer left behind")
    test.assertTrue(addon.BankSnapshot.Covers(world.record.bank, RAW, 4), "the Kit check says Bank")

    -- 3. Mild Spices (Vendor) is in the Buy errand, less what the bank holds.
    local shortfalls = shortfallsAndExtras(world)
    local merchant = addon.ErrandPlan.Merchant({ shortfalls = shortfalls, money = 1000,
        goods = { [SPICE] = { index = 1, price = 5, bundle = 1 }, [RAW] = { index = 2, price = 5, bundle = 1 },
            [COOKED] = { index = 3, price = 5, bundle = 1 } } })
    test.assertEqual(1, merchant.buy.count, "2 needed, 1 in the bank: buy 1")
    test.assertEqual(SPICE, merchant.buy.moves[1].itemID, "Craft (self) and bank-only items aren't bought")
    local take = addon.ErrandPlan.Bank({ shortfalls = shortfalls,
        bankSlots = { { bag = -1, slot = 1, itemID = RAW, count = 10 }, { bag = -1, slot = 2, itemID = SPICE, count = 1 },
            { bag = -1, slot = 3, itemID = COOKED, count = 1 } } }).take
    local taken = {}
    local index
    for index = 1, #take.moves do
        taken[take.moves[index].itemID] = (taken[take.moves[index].itemID] or 0) + take.moves[index].count
    end
    test.assertEqual(4, taken[RAW], "Take fetches the Raw Fish")
    test.assertEqual(1, taken[SPICE])
    test.assertEqual(1, taken[COOKED], "and the banked Cooked Fish first")

    -- 4. After crafting: the shortfall is 0, the derived needs vanish, and
    -- the leftover Raw Fish goes back to its own disposition (Bank: stash).
    bank(world, { [RAW] = 4 })
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 2 })
    test.assertEqual(0, world.state:Crafts()[COOKED].shortfall)
    summary = world.state:Summary()
    test.assertEqual(nil, needRow(summary, RAW))
    test.assertEqual(nil, needRow(summary, SPICE))
    test.assertEqual(2, leaveRow(summary, RAW).extra, "Never again")
    local _, extras = shortfallsAndExtras(world)
    local stash = addon.ErrandPlan.Bank({ extras = extras,
        bagSlots = { { bag = 0, slot = 1, itemID = RAW, count = 2 } } }).stash
    test.assertEqual(2, stash.count, "Stash banks the leftover Raw Fish")
end)

test.test("what is in the mail is not crafted again, but the Kit stays short until pickup", function()
    local world = newWorld()
    world.database.characters.thrall = addon.Persistence.NewCharacter("Thrall")
    world.record.incoming = { { itemID = COOKED, count = 4, from = "thrall", sentAt = 1 } }
    world.state:SetCounts({})
    local crafts = world.state:Crafts()
    test.assertEqual(1, crafts[COOKED].shortfall, "5 wanted less the 4 in the mail")
    test.assertEqual(1, crafts[COOKED].crafts, "one craft, not three")
    test.assertEqual(2, needRow(world.state:Summary(), RAW).need, "reagents for that one craft only")
    test.assertEqual(0, needRow(world.state:Summary(), COOKED).have, "in the mail is not carried")
end)

test.test("derived needs are added to a Carry the lists already ask for", function()
    local world = newWorld({ junk = { carry(RAW, 3) } })
    world.state:SetCounts({})

    local raw = needRow(world.state:Summary(), RAW)
    test.assertEqual(3 + 6, raw.need, "Carry 3 plus 3 crafts x 2")
    test.assertEqual("Universal", raw.source, "the list keeps its name")
    test.assertEqual(nil, raw.sourceDerived)
end)

test.test("a Craft (self) reagent on a Limit row reads Craft N and its own reagents join Still need", function()
    -- Issue #128: Raw Fish is a "Never" (limit 0) on Junk, with Craft (self)
    -- as its source, like the maintainer's Heavy Armor Kit.
    local world = newWorld({ recipes = {
        { itemID = COOKED, recipeID = 1, minYield = 1, reagents = { { itemIDs = { RAW }, count = 1 } } },
        { itemID = RAW, recipeID = 2, minYield = 1, reagents = { { itemIDs = { FLOUR }, count = 4 } } },
    } })
    addon.CharacterRoutes.SetSource(world.record, RAW, "craft", "aria", "Aria", "aria")
    world.state:SetCounts({ [RAW] = 2 })

    local summary = world.state:Summary()
    test.assertEqual(5, needRow(summary, RAW).need)
    test.assertEqual("Craft 3", addon.DerivedNeeds.CraftText(needRow(summary, RAW).craft), "5 needed, 2 carried")
    test.assertEqual(1, needRow(summary, RAW).craft.depth)
    test.assertEqual(12, needRow(summary, FLOUR).need, "3 Raw Fish crafts x 4 Flour")
    test.assertEqual("craft", world.state:Routes(RAW).source, "its source still reads Craft")
end)

test.test("a reagent shared by two Craft (self) items sums", function()
    local world = newWorld({ base = { carry(COOKED, 2), carry(BREAD, 3) }, recipes = {
        { itemID = COOKED, recipeID = 1, minYield = 1, reagents = { { itemIDs = { SPICE }, count = 1 } } },
        { itemID = BREAD, recipeID = 2, minYield = 1, reagents = { { itemIDs = { SPICE }, count = 2 } } },
    } })
    addon.CharacterRoutes.SetSource(world.record, BREAD, "craft", "aria", "Aria", "aria")
    world.state:SetCounts({})

    local spice = needRow(world.state:Summary(), SPICE)
    test.assertEqual(2 + 6, spice.need)
    test.assertEqual(2, #spice.derived)
end)

test.test("unscanned and unknown recipes give their status and derive nothing", function()
    local world = newWorld({ recipes = false })
    world.state:SetCounts({})
    local cooked = needRow(world.state:Summary(), COOKED)
    test.assertEqual("Open the profession window that crafts this item",
        addon.DerivedNeeds.CraftText(cooked.craft))
    test.assertEqual("Cooking", cooked.craft.professionNames[1])
    test.assertEqual(nil, needRow(world.state:Summary(), RAW))

    addon.RecipeBook.Record(world.record.recipes, { key = "185", name = "Cooking", recipes = {} }, 2)
    cooked = needRow(world.state:Summary(), COOKED)
    test.assertEqual("You don't know this recipe", addon.DerivedNeeds.CraftText(cooked.craft))
    test.assertEqual(nil, needRow(world.state:Summary(), SPICE))

    world.available = false
    cooked = needRow(world.state:Summary(), COOKED)
    test.assertEqual("This client can't read recipes yet", addon.DerivedNeeds.CraftText(cooked.craft))
end)

test.test("ignoring a derived reagent on recipes removes it; an ignored crafted item derives nothing", function()
    local world = newWorld()
    world.state:SetCounts({})
    test.assertTrue(world.state:CanIgnore(addon.Ignores.RECIPES))
    test.assertTrue(world.state:Ignore(addon.Ignores.RECIPES, SPICE))

    local summary = world.state:Summary()
    test.assertEqual(nil, needRow(summary, SPICE))
    test.assertEqual(6, needRow(summary, RAW).need, "the other reagent stays")
    test.assertEqual("Recipes", world.state:Ignored()[1].listName)

    world.state:Ignore(addon.Ignores.CHARACTER, COOKED)
    summary = world.state:Summary()
    test.assertEqual(nil, needRow(summary, COOKED))
    test.assertEqual(nil, needRow(summary, RAW), "ignoring the crafted item ignores its reagents")
end)

test.test("switching profile changes the derived needs", function()
    local world = newWorld({ base = {} })
    local id = world.state:CreateList("Fishing", "cat1")
    world.state:ListEditor(id):Add(COOKED)
    world.state:ListEditor(id):SetCount(COOKED, 4)
    world.state:SetCounts({})
    test.assertEqual(nil, needRow(world.state:Summary(), RAW), "the list is off")

    world.state:SetChecked(addon.Profiles.CUSTOM_ID, id, true)
    test.assertEqual(4, needRow(world.state:Summary(), RAW).need)
end)

test.test("derived reagents are outlined gold or blue and the tooltip names the craft", function()
    local world = newWorld()
    world.state:SetCounts({ [RAW] = 3 })
    local requirements = world.state:Requirements()

    local short = addon.OutlineAllocation.Allocate(requirements, { { bag = 0, slot = 1, itemID = RAW, count = 3 } })
    test.assertEqual("gold", short["0:1"], "3 of 6: short, not red")
    local full = addon.OutlineAllocation.Allocate(requirements, { { bag = 0, slot = 1, itemID = RAW, count = 6 } })
    test.assertEqual("blue", full["0:1"])
    test.assertEqual("EDC: 3 / 6 · 3 short (Craft: Cooked Fish)", addon.TooltipLine.Build(requirements[RAW], 3))
end)

test.test("derived needs count toward Still need, so the launcher's short count includes them", function()
    local world = newWorld()
    bank(world, { [COOKED] = 5 })
    world.state:SetCounts({})
    test.assertEqual(1, #world.state:Summary().stillNeed, "the bank covers the Cooked Fish: nothing to craft")

    bank(world, {})
    test.assertEqual(3, #world.state:Summary().stillNeed, "Cooked Fish, Raw Fish and Mild Spices")
end)

-- Crafting for other characters: Druid sets Cooked Fish to "Craft on Aria".
local function addDruid(world, need, bags)
    local druid = addon.Persistence.NewCharacter("Druid")
    druid.characterList = { carry(COOKED, need) }
    druid.bags = { seenAt = 100, counts = bags or {} }
    addon.CharacterRoutes.SetSource(druid, COOKED, "craft", "aria", "Aria", "druid")
    world.database.characters.druid = druid
    Support.LogIn(addon, world.database, "druid")
    return druid
end

local function oneToOne()
    return { { itemID = COOKED, recipeID = 1, minYield = 1,
        reagents = { { itemIDs = { RAW }, count = 1 }, { itemIDs = { SPICE }, count = 1 } } } }
end

local function names(itemID)
    return NAMES[itemID]
end

test.test("an alt's Craft on Aria counts toward Aria's crafts, with the reagents in her needs", function()
    local world = newWorld({ recipes = oneToOne() })
    addDruid(world, 8)
    world.state:SetCounts({})

    local crafts = world.state:Crafts()[COOKED]
    test.assertEqual(5, crafts.shortfall, "her own kit's 5")
    test.assertEqual(13, crafts.crafts, "5 for her kit + 8 for the Druid")
    test.assertEqual(13, needRow(world.state:Summary(), RAW).need, "the Raw Fish for all 13")
    test.assertEqual(13, needRow(world.state:Summary(), SPICE).need)
end)

test.test("the Supply row reads Craft 8 with the reagents", function()
    local world = newWorld({ base = { carry(FLOUR, 1) }, recipes = oneToOne() })
    addDruid(world, 8)
    world.state:SetCounts({ [FLOUR] = 1 })

    local rows = world.state:Supply(200)
    test.assertEqual(1, #rows)
    test.assertEqual(8, rows[1].craft)
    test.assertEqual("Cooked Fish: asked for 8 · you have 0 (0 bank, 0 bags) · Craft 8 · 8 Raw Fish, 8 Mild Spices",
        addon.SupplyPlan.Line(rows[1], names))
end)

test.test("reagents only the alts need are in Take and Buy but never make the launcher short", function()
    local world = newWorld({ base = { carry(FLOUR, 1) }, recipes = oneToOne() })
    addDruid(world, 8)
    bank(world, { [RAW] = 10, [SPICE] = 1 })
    world.state:SetCounts({ [FLOUR] = 1 })

    local summary = world.state:Summary()
    test.assertEqual(8, needRow(summary, RAW).need)
    test.assertTrue(needRow(summary, RAW).supplyOnly)
    test.assertTrue(needRow(summary, SPICE).supplyOnly)
    test.assertEqual(0, summary.short, "nothing of her own is short")
    test.assertEqual(2, #summary.stillNeed, "still listed for the errands")

    local shortfalls = shortfallsAndExtras(world)
    local merchant = addon.ErrandPlan.Merchant({ shortfalls = shortfalls, money = 1000,
        goods = { [SPICE] = { index = 1, price = 5, bundle = 1 } } })
    test.assertEqual(7, merchant.buy.count, "8 Mild Spices, 1 in the bank")

    -- Her own shortage does count.
    world.record.characterList[1] = carry(COOKED, 2)
    world.state:SetCounts({})
    summary = world.state:Summary()
    test.assertEqual(3, summary.short, "Cooked Fish, Raw Fish and Mild Spices")
    test.assertEqual(false, needRow(summary, RAW).supplyOnly, "she needs 2 of the 10 herself")
end)

test.test("a reagent the alts' crafts draw from her bank is never asked of her own supplier for storage", function()
    local world = newWorld({ base = { carry(FLOUR, 1) }, junk = {}, recipes = oneToOne() })
    world.database.characters.alfred = addon.Persistence.NewCharacter("Alfred")
    world.state.clock = function()
        return 1000
    end
    addDruid(world, 8)
    bank(world, { [RAW] = 10, [SPICE] = 8 })
    world.state:AddStorage(RAW)
    world.state:SetStorageKeep(RAW, 10)
    world.state:SetSource(RAW, "from", "alfred", "Alfred")
    world.state:SetCounts({ [FLOUR] = 1 })

    test.assertEqual(8, world.state:StorageNeeds()[1].need, "her errands: the Druid's crafts draw 8 of the 10")
    test.assertEqual(nil, world.record.requests.alfred, "her own needs leave the bank at its keep: nothing asked")
end)

test.test("Craft (self) is assumed when the crafter has no source, and a source she set wins", function()
    local world = newWorld({ base = { carry(FLOUR, 1) }, recipes = oneToOne() })
    addDruid(world, 8)
    world.state:SetCounts({ [FLOUR] = 1 })
    addon.CharacterRoutes.SetSource(world.record, COOKED, nil)
    test.assertEqual(nil, addon.CharacterRoutes.Source(world.record, COOKED))

    test.assertEqual(8, world.state:Requirements()[RAW].min, "assumed Craft (self) for the reagents")
    test.assertEqual(8, world.state:Supply(200)[1].reagents[1].count)
    test.assertEqual(nil, addon.CharacterRoutes.Source(world.record, COOKED), "the table isn't written")

    addon.CharacterRoutes.SetSource(world.record, COOKED, "vendor")
    test.assertEqual(0, world.state:Requirements()[RAW].min, "a Vendor source wins: nothing derived")
    test.assertEqual(nil, world.state:Supply(200)[1].reagents)
end)

test.test("an alt's request uses the bags it had when it last logged in", function()
    local world = newWorld({ base = { carry(FLOUR, 1) }, recipes = oneToOne() })
    local druid = addDruid(world, 8, { [COOKED] = 3 })
    world.state:SetCounts({ [FLOUR] = 1 })
    test.assertEqual(5, world.state:Requirements()[RAW].min)

    druid.bags.counts[COOKED] = 8
    Support.LogIn(addon, world.database, "druid")
    test.assertEqual(0, world.state:Requirements()[RAW].min, "the Druid has all 8")
end)

test.test("a recipe EDC can't read says why on the Supply row and derives nothing", function()
    local world = newWorld({ base = { carry(FLOUR, 1) }, recipes = false })
    addDruid(world, 8)
    world.state:SetCounts({ [FLOUR] = 1 })
    local rows = world.state:Supply(200)
    test.assertEqual("unscanned", rows[1].status)
    test.assertEqual("Cooked Fish: asked for 8 · you have 0 (0 bank, 0 bags) · Craft 8 · "
        .. "Open the profession window that crafts this item", addon.SupplyPlan.Line(rows[1], names))
    test.assertEqual(0, world.state:Requirements()[RAW].min)
end)

-- An alt's derived reagents in this character's Supply: Druid crafts Heavy
-- Linen Bandages itself, and gets the Linen Cloth its recipe derives From
-- Banker (the maintainer's bandage example, issue #104 / PR #114).
local BANDAGE, LINEN, THREAD = 60, 70, 80
NAMES[BANDAGE], NAMES[LINEN], NAMES[THREAD] = "Heavy Linen Bandage", "Linen Cloth", "Coarse Thread"

local function bankerWorld(options)
    options = options or {}
    local database = addon.Persistence.NewDatabase()
    local banker = addon.Persistence.NewCharacter("Banker")
    banker.characterList = options.base or { carry(FLOUR, 1) }
    database.characters.banker = banker
    database.universalList = {}
    local druid = addon.Persistence.NewCharacter("Druid")
    druid.characterList = { carry(BANDAGE, options.bandages or 10) }
    druid.bags = { seenAt = options.seenAt or 100, counts = options.druidBags or {} }
    if options.druidBank ~= nil then
        addon.BankSnapshot.Record(druid.bank, options.druidBank, 100)
    end
    if options.recipes ~= false then
        addon.RecipeBook.Record(druid.recipes, { key = "129", name = "First Aid", recipes = {
            { itemID = BANDAGE, recipeID = 7, minYield = 1,
                reagents = { { itemIDs = { LINEN }, count = 2 }, { itemIDs = { THREAD }, count = 1 } } },
        } }, 1)
    end
    addon.CharacterRoutes.SetSource(druid, BANDAGE, "craft", "druid", "Druid", "druid")
    addon.CharacterRoutes.SetSource(druid, LINEN, "from", "banker", "Banker", "druid")
    addon.CharacterRoutes.SetSource(druid, THREAD, "vendor")
    database.characters.druid = druid
    local library = addon.Library.Create(database)
    local world = { database = database, record = banker, druid = druid }
    world.state = addon.CarryState.Create({
        base = banker.characterList,
        universal = database.universalList,
        characterName = "Banker",
        nameOf = function(itemID)
            return NAMES[itemID] or ("Thing " .. itemID)
        end,
        library = library,
        characterKey = "banker",
    })
    world.druidState = addon.CarryState.Create({
        base = druid.characterList,
        universal = database.universalList,
        characterName = "Druid",
        nameOf = world.state.nameOf,
        library = library,
        characterKey = "druid",
        clock = function()
            return druid.bags.seenAt
        end,
        recipeContext = function()
            return { { key = "129", name = "First Aid" } }, true
        end,
    })
    -- The Druid has logged in: its requests are saved. Tests that change it
    -- afterwards call world.druidState:Changed() to save them again.
    world.druidState:SetCounts(druid.bags.counts)
    return world
end

local function supplyRow(rows, itemID)
    local index
    for index = 1, #rows do
        if rows[index].itemID == itemID then
            return rows[index]
        end
    end
end

test.test("walk-through: an alt's derived Linen Cloth From Banker reaches Banker's Supply, mailbox and bank", function()
    local world = bankerWorld({ druidBags = { [BANDAGE] = 2, [LINEN] = 4 }, druidBank = { [BANDAGE] = 1 } })
    addon.BankSnapshot.Record(world.record.bank, { [LINEN] = 20 }, 100)
    world.state:SetCounts({ [FLOUR] = 1, [LINEN] = 3 })
    world.druidState:SetCounts({ [BANDAGE] = 2, [LINEN] = 4 })

    -- 1. The Druid's own Kit check: 10 - (2 bags + 1 bank) = 7 crafts x 2 = 14
    -- Linen Cloth, 4 carried, so 10 still from Banker.
    local druidRow = needRow(world.druidState:Summary(), LINEN)
    test.assertEqual(14, druidRow.need)
    test.assertEqual(4, druidRow.have)
    test.assertEqual("from", world.druidState:Routes(LINEN).source)

    -- 2. Banker's Supply lists it, with the Druid's 10.
    local rows = world.state:Supply(200)
    local linen = supplyRow(rows, LINEN)
    test.assertTrue(linen ~= nil, "the derived reagent is supplied")
    test.assertEqual(10, linen.need, "matches the Druid's Kit check: 14 less 4 carried")
    test.assertEqual("from", linen.kind)
    test.assertEqual(0, linen.craft, "From adds no Craft count")
    test.assertEqual("Druid", linen.alts[1].name)
    test.assertEqual(10, linen.alts[1].need)
    test.assertEqual(nil, supplyRow(rows, BANDAGE), "the Druid crafts the bandages itself")
    test.assertEqual(nil, supplyRow(rows, THREAD), "Coarse Thread is the Druid's Vendor")

    -- 3. The mailbox: Attach for Druid with the 3 in Banker's bags.
    local sends = addon.SupplyPlan.Sends(rows)
    test.assertEqual(1, #sends)
    test.assertEqual("druid", sends[1].recipient)
    test.assertEqual("Druid", sends[1].name)
    test.assertEqual(LINEN, sends[1].items[1].itemID)
    test.assertEqual(3, sends[1].items[1].count)

    -- 4. The bank's Take brings the other 7.
    local withdrawals = addon.SupplyPlan.Withdrawals(rows)
    test.assertEqual(1, #withdrawals)
    test.assertEqual(LINEN, withdrawals[1].itemID)
    test.assertEqual(7, withdrawals[1].count)

    -- 5. Only the alt needs it: Banker's own kit isn't short and doesn't glow.
    local summary = world.state:Summary()
    test.assertEqual(0, summary.short)
    test.assertEqual(nil, needRow(summary, LINEN), "no Linen Cloth row on Banker's own Kit check")
    test.assertTrue(summary.allSet, "nothing to open the Kit check for")
end)

test.test("an alt's derived reagent need is gone once the alt has crafted its kit", function()
    local world = bankerWorld({ druidBags = { [BANDAGE] = 10 } })
    world.state:SetCounts({ [FLOUR] = 1 })
    test.assertEqual(nil, supplyRow(world.state:Supply(200), LINEN))
end)

test.test("an alt with no recipe cache adds no derived reagents to Supply and doesn't error", function()
    local world = bankerWorld({ recipes = false })
    world.druid.recipes = nil
    world.state:SetCounts({ [FLOUR] = 1 })
    local rows = world.state:Supply(200)
    test.assertEqual(0, #rows)
    test.assertEqual(0, #addon.SupplyPlan.Sends(rows))
    test.assertEqual(0, #addon.SupplyPlan.Withdrawals(rows))
end)

test.test("an alt's derived reagent ignored on its Recipes never reaches Supply", function()
    local world = bankerWorld()
    addon.Ignores.Ignore(world.druid, addon.Ignores.RECIPES, LINEN, 0)
    world.druidState:Changed()
    world.state:SetCounts({ [FLOUR] = 1 })
    test.assertEqual(nil, supplyRow(world.state:Supply(200), LINEN))
end)

test.test("a stale request's derived reagent row is dimmed like any From row", function()
    local world = bankerWorld({ seenAt = 100 })
    world.state:SetCounts({ [FLOUR] = 1 })
    local linen = supplyRow(world.state:Supply(100 + 2 * 86400), LINEN)
    test.assertEqual(20, linen.need, "10 bandages x 2, as the Druid last asked")
    test.assertTrue(linen.alts[1].stale)
    test.assertEqual("Druid asked for 20 (Asked 2 days ago)",
        addon.SupplyPlan.AltText(linen.alts[1], 100 + 2 * 86400))
end)

test.test("an alt's derived reagent From another character derives nothing below it", function()
    local world = bankerWorld()
    -- Linen Cloth would be craftable from Wool by the Druid, but it's a derived
    -- reagent (From Banker), so nothing below it derives.
    local WOOL = 90
    addon.RecipeBook.Record(world.druid.recipes, { key = "197", name = "Tailoring", recipes = {
        { itemID = LINEN, recipeID = 8, minYield = 1, reagents = { { itemIDs = { WOOL }, count = 1 } } },
    } }, 1)
    addon.CharacterRoutes.SetSource(world.druid, WOOL, "from", "banker", "Banker", "druid")
    world.druidState:Changed()
    world.state:SetCounts({ [FLOUR] = 1 })
    local rows = world.state:Supply(200)
    test.assertEqual(20, supplyRow(rows, LINEN).need)
    test.assertEqual(nil, supplyRow(rows, WOOL))
end)

test.test("an alt's derived reagent it crafts itself derives its own reagents into Supply", function()
    local world = bankerWorld()
    local WOOL = 90
    NAMES[WOOL] = "Wool Cloth"
    addon.RecipeBook.Record(world.druid.recipes, { key = "197", name = "Tailoring", recipes = {
        { itemID = LINEN, recipeID = 8, minYield = 1, reagents = { { itemIDs = { WOOL }, count = 1 } } },
    } }, 1)
    addon.CharacterRoutes.SetSource(world.druid, LINEN, "craft", "druid", "Druid", "druid")
    addon.CharacterRoutes.SetSource(world.druid, WOOL, "from", "banker", "Banker", "druid")
    world.druidState:Changed()
    world.state:SetCounts({ [FLOUR] = 1 })
    local rows = world.state:Supply(200)
    test.assertEqual(nil, supplyRow(rows, LINEN), "the Druid crafts Linen Cloth now")
    test.assertEqual(20, supplyRow(rows, WOOL).need, "10 bandages x 2 linen x 1 wool")
end)

test.test("Supply glow items: the bank's withdrawals, the mailbox's sends, nothing elsewhere", function()
    local world = bankerWorld()
    addon.BankSnapshot.Record(world.record.bank, { [LINEN] = 20 }, 100)
    world.state:SetCounts({ [FLOUR] = 1 })
    test.assertTrue(world.state:SupplyPulseItems("bank")[LINEN], "Linen is in the bank, for the Druid")
    test.assertEqual(nil, next(world.state:SupplyPulseItems("mailbox")), "nothing in the bags to send yet")
    test.assertEqual(nil, next(world.state:SupplyPulseItems("merchant")))
    test.assertEqual(nil, next(world.state:SupplyPulseItems("auction")))
    test.assertEqual(nil, next(world.state:SupplyPulseItems(nil)))

    -- Once taken into the bags it's the mailbox's.
    addon.BankSnapshot.Record(world.record.bank, {}, 100)
    world.state:SetCounts({ [FLOUR] = 1, [LINEN] = 20 })
    test.assertEqual(nil, next(world.state:SupplyPulseItems("bank")), "nothing left to take")
    test.assertTrue(world.state:SupplyPulseItems("mailbox")[LINEN])
end)

test.test("Supply glow items: the mailbox's sends credit the open letter, the bank's never do", function()
    local world = bankerWorld()
    world.state:SetCounts({ [FLOUR] = 1, [LINEN] = 20 })
    local function letterHoldsAll(rows)
        local credited = {}
        local index
        for index = 1, #rows do
            local copy = {}
            local key, value
            for key, value in pairs(rows[index]) do
                copy[key] = value
            end
            copy.alts = {}
            local alt
            for _, alt in ipairs(rows[index].alts) do
                table.insert(copy.alts, { key = alt.key, name = alt.name, kind = alt.kind, need = 0 })
            end
            credited[index] = copy
        end
        return credited
    end
    test.assertTrue(world.state:SupplyPulseItems("mailbox")[LINEN], "uncredited: still a send")
    test.assertEqual(nil, next(world.state:SupplyPulseItems("mailbox", letterHoldsAll)),
        "the letter already holds it: Attach has nothing left, so no glow")
    addon.BankSnapshot.Record(world.record.bank, { [LINEN] = 20 }, 100)
    world.state:SetCounts({ [FLOUR] = 1 })
    test.assertTrue(world.state:SupplyPulseItems("bank", letterHoldsAll)[LINEN], "the bank ignores the letter")
end)

test.test("Supply glow items are empty with no Supply work, and Mail extras hold back sends", function()
    local world = bankerWorld({ druidBags = { [BANDAGE] = 10 } })
    world.state:SetCounts({ [FLOUR] = 1, [LINEN] = 20 })
    test.assertEqual(nil, next(world.state:SupplyPulseItems("mailbox")), "the Druid needs nothing")
    test.assertEqual(nil, next(world.state:MailPromised()), "no Mail extras")
end)

test.test("a Craft (self) item with partial bank stock: the bank covers part, the craft count is the remainder", function()
    local world = newWorld({ base = { carry(COOKED, 10) } })
    bank(world, { [COOKED] = 4 })
    world.state:SetCounts({})
    local row = needRow(world.state:Summary(), COOKED)
    local shortfall = row.need - (row.have or 0)
    local banked = addon.BankSnapshot.Count(world.record.bank, COOKED)
    test.assertEqual(10, shortfall)
    test.assertFalse(addon.BankSnapshot.Covers(world.record.bank, COOKED, shortfall), "only partly covered")
    test.assertEqual(shortfall - banked, row.craft.shortfall, "Craft counts the remainder: need - bags - bank")
    test.assertEqual(3, row.craft.crafts, "6 left, 2 per craft")
end)

-- CodeRabbit on PR #126, round on 056573d: one credited plan.
local function letterCredits(rows)
    local credited = {}
    local index
    for index = 1, #rows do
        local copy = {}
        local key, value
        for key, value in pairs(rows[index]) do
            copy[key] = value
        end
        copy.alts = {}
        local alt
        for _, alt in ipairs(rows[index].alts) do
            table.insert(copy.alts, { key = alt.key, name = alt.name, kind = alt.kind, need = 0 })
        end
        credited[index] = copy
    end
    return credited
end

test.test("finished items already in the open letter derive no intermediate crafts for the alt", function()
    -- Cooked Fish takes 1 Spiced Bread, which Aria bakes from 1 Flour.
    local world = newWorld({ base = {}, junk = {}, recipes = {
        { itemID = COOKED, recipeID = 1, minYield = 1, reagents = { { itemIDs = { BREAD }, count = 1 } } },
        { itemID = BREAD, recipeID = 2, minYield = 1, reagents = { { itemIDs = { FLOUR }, count = 1 } } },
    } })
    addon.CharacterRoutes.SetSource(world.record, BREAD, "craft", "aria", "Aria", "aria")
    addDruid(world, 6)
    world.state:SetCounts({ [FLOUR] = 6 })
    test.assertEqual(6, world.state:Crafts()[BREAD].crafts, "uncredited: 6 Spiced Bread for the Druid's 6")

    -- All six Cooked Fish are attached to the Druid's letter.
    world.state:SetSupplyCredit(letterCredits)
    local crafts = world.state:Crafts()
    test.assertEqual(nil, crafts[BREAD], "the letter covers the Druid: no Spiced Bread")
    test.assertEqual(nil, crafts[COOKED], "and no Cooked Fish")
    test.assertEqual(nil, needRow(world.state:Summary(), FLOUR), "nor Flour to take")
end)

test.test("Supply glow items read the state's letter credit when none is passed", function()
    local world = bankerWorld()
    world.state:SetCounts({ [FLOUR] = 1, [LINEN] = 20 })
    test.assertTrue(world.state:SupplyPulseItems("mailbox")[LINEN], "no credit: still a send")
    world.state:SetSupplyCredit(letterCredits)
    test.assertEqual(nil, next(world.state:SupplyPulseItems("mailbox")), "the shared credit holds it all")
end)

test.test("Craft into: CraftOffer rounds the count up from the saved recipe", function()
    local world = newWorld()
    local recipes = world.state:CraftRecipes(RAW)
    test.assertEqual(1, #recipes)
    test.assertEqual(COOKED, recipes[1].itemID)
    test.assertEqual(2, recipes[1].perCraft)
    test.assertEqual(COOKED, #world.state:CraftMenuRecipes(RAW) == 1 and recipes[1].itemID)
    test.assertEqual(nil, world.state:CraftOffer(RAW, 5), "no recipe saved: label only")
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    local offer = world.state:CraftOffer(RAW, 5)
    test.assertEqual(3, offer.count)
    test.assertEqual(COOKED, offer.itemID)
    test.assertEqual(1, world.state:Routes(RAW).actionRecipe)
    world.state:SetAction(RAW, "craft", nil, nil, 99)
    test.assertEqual(nil, world.state:CraftOffer(RAW, 5), "a recipe no longer known")
end)

test.test("Craft into: the shortfall is borrowed from the bank's storage amount and taken, not stashed", function()
    local world = newWorld()
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 5, [SPICE] = 20 })
    world.state:AddStorage(RAW)
    world.state:SetStorageKeep(RAW, 4)
    bank(world, { [RAW] = 4 })
    local jobs = world.state:Jobs(bankCount(world))
    test.assertEqual(1, #jobs.leaveBehind, "nothing is stashed to the keep amount")
    test.assertEqual("craft", jobs.leaveBehind[1].action)
    test.assertEqual(5, jobs.leaveBehind[1].extra)
    test.assertEqual(3, jobs.leaveBehind[1].craft.count)
    test.assertEqual(1, #jobs.borrows)
    test.assertEqual(1, jobs.borrows[1].count, "3 crafts x 2 - 5 surplus")
    test.assertEqual(0, #world.state:Summary().storing)
end)

test.test("Craft into: a bank that can't lend the borrow borrows nothing", function()
    local world = newWorld()
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 5, [SPICE] = 20 })
    local jobs = world.state:Jobs(bankCount(world))
    test.assertEqual(0, #jobs.borrows, "no storage amount")
    test.assertEqual(false, jobs.leaveBehind[1].craft.covered)
end)

test.test("Craft into: CraftPlan is not covered with no storage amount or a short bank, so nothing is crafted", function()
    local world = newWorld()
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 5, [SPICE] = 20 })
    local planned = world.state:CraftPlan(RAW, 5)
    test.assertEqual(false, planned.plan.covered, "no storage amount: nothing to borrow from")
    test.assertEqual(1, planned.plan.borrow)
    world.state:AddStorage(RAW)
    world.state:SetStorageKeep(RAW, 4)
    bank(world, { [RAW] = 0 })
    local low = world.state:CraftPlan(RAW, 5).plan
    test.assertEqual(1, low.count, "pool 5 is over storage 4 by 1: one craft")
    test.assertEqual(3, low.stash, "the other 3 top up the bank")
    test.assertEqual(0, low.borrow)
    bank(world, { [RAW] = 4 })
    test.assertEqual(true, world.state:CraftPlan(RAW, 5).plan.covered)
    world.state:SetStorageKeep(RAW, 1)
    bank(world, { [RAW] = 50 })
    test.assertEqual(false, world.state:CraftPlan(RAW, 5).plan.covered, "the Take is more than the bank holds of its storage amount")
    test.assertEqual(nil, world.state:CraftPlan(COOKED, 5), "no recipe saved for this item")
end)

test.test("Craft into: an uncovered craft keeps the surplus in the bags, no Take, no Stash", function()
    local world = newWorld()
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 5, [SPICE] = 20 })
    world.state:AddStorage(RAW)
    world.state:SetStorageKeep(RAW, 1)
    bank(world, { [RAW] = 50 })
    local jobs = world.state:Jobs(bankCount(world))
    test.assertEqual(0, #jobs.borrows)
    test.assertEqual(5, jobs.leaveBehind[1].extra, "the surplus stays in the bags")
    test.assertEqual(false, jobs.leaveBehind[1].craft.covered)
    test.assertEqual(0, #world.state:Summary().storing)
end)

test.test("Craft into pool rule: Take or Stash the net, never both, in the plan", function()
    local world = newWorld()
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    world.state:AddStorage(RAW)
    world.state:SetStorageKeep(RAW, 40)
    -- COOKED takes 2 RAW per craft here; surplus 5, bank 40: pool 45, over 5, N 3, used 6: Take 1
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 5, [SPICE] = 20 })
    bank(world, { [RAW] = 40 })
    local jobs = world.state:Jobs(bankCount(world))
    test.assertEqual(1, #jobs.borrows)
    test.assertEqual(1, jobs.borrows[1].count)
    local stashed = 0
    for _, row in ipairs(jobs.leaveBehind) do
        if row.itemID == RAW and row.action == "bank" then
            stashed = stashed + row.extra
        end
    end
    test.assertEqual(0, stashed, "a Take means no Stash")
    -- bank 38: pool 43, over 3, N 2, used 4: Stash 1
    bank(world, { [RAW] = 38 })
    jobs = world.state:Jobs(bankCount(world))
    test.assertEqual(0, #jobs.borrows)
    stashed = 0
    for _, row in ipairs(jobs.leaveBehind) do
        if row.itemID == RAW and row.action == "bank" then
            stashed = stashed + row.extra
        end
    end
    test.assertEqual(1, stashed)
    -- bank 30: pool 35 under storage: no craft, Stash all 5
    bank(world, { [RAW] = 30 })
    test.assertEqual(0, world.state:CraftPlan(RAW, 5).plan.count)
    test.assertEqual(5, world.state:CraftPlan(RAW, 5).plan.stash)
end)

test.test("Craft into pool rule: the bank's overage is in the pool, so it is not taken a second time", function()
    local world = newWorld()
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    world.state:AddStorage(RAW)
    world.state:SetStorageKeep(RAW, 40)
    -- 2 RAW per craft; surplus 5, bank 44: pool 49, over 9, N 5, used 10: Take 5, the bank ends at 39
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 5, [SPICE] = 20 })
    bank(world, { [RAW] = 44 })
    local jobs = world.state:Jobs(bankCount(world))
    test.assertEqual(1, #jobs.borrows)
    test.assertEqual(5, jobs.borrows[1].count)
    local taken = 0
    for _, row in ipairs(jobs.stillNeed) do
        if row.itemID == RAW and row.overage then
            taken = taken + row.shortfall
        end
    end
    test.assertEqual(0, taken, "the pool's Take already brings the bank under its storage amount")
    test.assertEqual(0, #(world.state:Summary().overage or {}))
end)

test.test("Craft into: an item under its Limit has no surplus to set aside, so its stock still tops up the bank", function()
    local world = newWorld({ junk = { limit(RAW, 20) } })
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    world.state:AddStorage(RAW)
    world.state:SetStorageKeep(RAW, 5)
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 10 })
    bank(world, { [RAW] = 0 })
    local summary = world.state:Summary()
    test.assertEqual(nil, leaveRow(summary, RAW), "under the Limit: no surplus")
    local stored = 0
    for _, row in ipairs(summary.storing) do
        if row.itemID == RAW then
            stored = stored + row.extra
        end
    end
    test.assertEqual(5, stored, "the storage top-up is not cancelled")
end)

test.test("Craft into: a long recipe list pages with More, like the character pickers", function()
    local recipes = {}
    for index = 1, 30 do
        table.insert(recipes, { recipeID = index, label = "R" .. index })
    end
    local chosen
    local page = addon.RouteMenus.CraftRecipes(nil, recipes, function(_, _, _, recipeID)
        chosen = recipeID
    end)
    local pageSize = addon.RouteMenus.PAGE
    test.assertEqual(pageSize + 2, #page, "No recipe, a page of recipes, then More")
    test.assertEqual("More ›", page[#page][1])
    local second = page[#page].submenu()
    test.assertEqual("Craft into R" .. (pageSize + 1), second[1][1])
    second[1][2]()
    test.assertEqual(pageSize + 1, chosen)
    local third = second[#second].submenu()
    test.assertEqual(30 - 2 * pageSize, #third, "the last page has no More")
end)

-- #171: Craft into accounts for the recipe's other reagents ----------------

local function otherReagentWorld(bags, bankCounts, options)
    local world = newWorld(options)
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    world.state:AddStorage(RAW)
    world.state:SetStorageKeep(RAW, 4)
    -- 5 RAW over, bank 4 of 4: 3 crafts of 2 RAW, 1 SPICE each.
    local counts = { [COOKED] = 5, [RAW] = 5 }
    local item, count
    for item, count in pairs(bags) do
        counts[item] = count
    end
    world.state:SetCounts(counts)
    local held = { [RAW] = 4 }
    for item, count in pairs(bankCounts) do
        held[item] = count
    end
    bank(world, held)
    return world
end

test.test("Craft into other reagents: covered by the bags needs nothing more", function()
    local world = otherReagentWorld({ [SPICE] = 3 }, {})
    local planned = world.state:CraftPlan(RAW, 5)
    test.assertTrue(planned.plan.covered)
    test.assertEqual(3, planned.plan.count)
    test.assertEqual(nil, planned.plan.missing)
    test.assertEqual(nil, needRow(world.state:Summary(), SPICE), "no Take for what the bags hold")
    local jobs = world.state:Jobs(bankCount(world))
    test.assertEqual(3, jobs.leaveBehind[1].craft.count)
end)

test.test("Craft into other reagents: the bank's share tops up the bags as a Take", function()
    local world = otherReagentWorld({ [SPICE] = 1 }, { [SPICE] = 5 })
    local planned = world.state:CraftPlan(RAW, 5)
    test.assertTrue(planned.plan.covered)
    test.assertEqual(3, planned.plan.count)
    local row = needRow(world.state:Summary(), SPICE)
    test.assertTrue(row ~= nil, "the shortfall is a Still need row, taken from the bank")
    test.assertEqual(3, row.need)
    test.assertEqual(1, row.have)
    local taken
    for _, job in ipairs(world.state:Jobs(bankCount(world)).stillNeed) do
        if job.itemID == SPICE then
            taken = job
        end
    end
    test.assertEqual(2, taken.shortfall)
    test.assertEqual(5, taken.inBank)
    local stashed = 0
    for _, job in ipairs(world.state:Jobs(bankCount(world)).leaveBehind) do
        if job.itemID == SPICE then
            stashed = stashed + job.extra
        end
    end
    test.assertEqual(0, stashed, "what was taken is not stashed back")
    test.assertEqual(0, #(world.state:Summary().overage or {}))
end)

test.test("Craft into other reagents: more than bags and bank hold crafts nothing and names what is missing", function()
    local world = otherReagentWorld({ [SPICE] = 1 }, { [SPICE] = 0 })
    local planned = world.state:CraftPlan(RAW, 5)
    test.assertFalse(planned.plan.covered)
    test.assertEqual(1, #planned.plan.missing)
    test.assertEqual(SPICE, planned.plan.missing[1].itemID)
    test.assertEqual(2, planned.plan.missing[1].short)
    test.assertEqual("Need 2 more " .. NAMES[SPICE] .. " to craft",
        addon.RecipeBook.MissingText(planned.plan.missing, function(itemID)
            return NAMES[itemID]
        end))
    local jobs = world.state:Jobs(bankCount(world))
    test.assertEqual(0, #jobs.borrows, "no Take for a craft that is not made")
    test.assertFalse(jobs.leaveBehind[1].craft.covered)
    test.assertEqual(nil, needRow(world.state:Summary(), SPICE), "nothing to shop for")
    test.assertEqual(0, #world.state:Summary().storing)
end)

test.test("Craft into other reagents: a reagent ignored on recipes is not needed", function()
    local world = otherReagentWorld({}, {})
    addon.Ignores.Ignore(world.record, addon.Ignores.RECIPES, SPICE, 0)
    local planned = world.state:CraftPlan(RAW, 5)
    test.assertTrue(planned.plan.covered)
    test.assertEqual(0, #planned.plan.others)
end)

test.test("Craft into other reagents: a Kit need is held on top, the craft only takes what is left", function()
    local requirements = { [SPICE] = { itemID = SPICE, min = 3, max = 3, extrasAllowed = false, maxMode = "carry" } }
    local held = addon.CraftTools.Hold(requirements, { [SPICE] = { from = { { craftedItemID = COOKED, crafts = 3,
        perCraft = 1, need = 3, reagent = true } } } }, function(itemID)
        return NAMES[itemID]
    end)
    test.assertEqual(6, held[SPICE].min, "the Kit's 3 plus the craft's 3")
    test.assertEqual(6, held[SPICE].max)
end)

test.test("Craft into other reagents: the Kit's own reagent stock is not the craft's to use", function()
    local base = { carry(COOKED, 5), carry(SPICE, 3) }
    -- Bags 3 SPICE, all the Kit's; the bank has none: nothing to craft with.
    local world = otherReagentWorld({ [SPICE] = 3 }, {}, { base = base })
    local planned = world.state:CraftPlan(RAW, 5)
    test.assertFalse(planned.plan.covered, "the Kit's 3 are not counted for the craft too")
    test.assertEqual(3, planned.plan.missing[1].short)
    -- The bank holds 3 more: taken on top of the Kit's 3.
    world = otherReagentWorld({ [SPICE] = 3 }, { [SPICE] = 3 }, { base = base })
    planned = world.state:CraftPlan(RAW, 5)
    test.assertTrue(planned.plan.covered)
    local row = needRow(world.state:Summary(), SPICE)
    test.assertEqual(6, row.need, "Kit 3 + craft 3")
    test.assertEqual(3, row.have)
end)

test.test("Craft into other reagents: the bank's storage amount is not lent to the craft", function()
    local world = otherReagentWorld({}, { [SPICE] = 5 })
    world.state:AddStorage(SPICE)
    world.state:SetStorageKeep(SPICE, 5)
    local planned = world.state:CraftPlan(RAW, 5)
    test.assertFalse(planned.plan.covered, "the bank's 5 SPICE are its storage amount")
    test.assertEqual(3, planned.plan.missing[1].short)
end)

test.test("Craft into other reagents: CoverOthers uses bag stock of any rank before the bank", function()
    local R1, R2 = 61, 62
    local bagsHeld, banked = { [R1] = 0, [R2] = 3 }, { [R1] = 10, [R2] = 0 }
    local holds, missing = addon.RecipeBook.CoverOthers({ { itemIDs = { R1, R2 }, count = 3 } }, function(itemID)
        return bagsHeld[itemID]
    end, function(itemID)
        return banked[itemID]
    end)
    test.assertEqual(0, #missing)
    test.assertEqual(1, #holds)
    test.assertEqual(R2, holds[1].itemID, "the bags' rank 2 covers it, nothing is taken")
    test.assertEqual(3, holds[1].count)
end)

-- PR #164 review: the storage shortfall credits the Stash a Craft into row
-- plans, without a second Bank errand.
test.test("Craft into: the storage shortfall counts the planned Stash", function()
    local world = newWorld()
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    addon.CharacterRoutes.SetSource(world.record, RAW, "vendor")
    world.state:AddStorage(RAW)
    world.state:SetStorageKeep(RAW, 40)
    -- Surplus 5, bank 30 of 40: nothing to craft, Stash 5, so 5 short, not 10.
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 5 })
    bank(world, { [RAW] = 30 })
    local planned = world.state:CraftPlan(RAW, 5)
    test.assertEqual(0, planned.plan.count)
    test.assertEqual(5, planned.plan.stash)
    local need
    for _, row in ipairs(world.state:StorageNeeds()) do
        if row.itemID == RAW then
            need = row
        end
    end
    test.assertTrue(need ~= nil)
    test.assertEqual(5, need.need, "the Stash of 5 is credited")
    local banked = 0
    for _, job in ipairs(world.state:Jobs(bankCount(world)).leaveBehind) do
        if job.itemID == RAW and job.craft ~= nil then
            banked = banked + job.craft.stash
        end
    end
    test.assertEqual(5, banked, "one Stash, from the Craft row only")
end)

-- CodeRabbit on PR #164 (44131d9): Craft into plans share one ledger.
local function twoIntoWorld(recipes, surplus, options)
    options = options or {}
    options.recipes = recipes
    local world = newWorld(options)
    local item
    for item in pairs(surplus) do
        world.state:SetAction(item, "craft", nil, nil, 1)
        world.state:AddStorage(item)
        world.state:SetStorageKeep(item, 4)
    end
    return world
end

test.test("Craft into: two plans needing the same other reagent share it, the later one crafts nothing", function()
    -- Raw Fish and Flour each round up to 3 crafts, each craft needing 1 Mild Spices; 3 Spices in the bags.
    local world = twoIntoWorld({
        { itemID = COOKED, recipeID = 1, minYield = 2,
            reagents = { { itemIDs = { RAW }, count = 2 }, { itemIDs = { SPICE }, count = 1 } } },
        { itemID = BREAD, recipeID = 2, minYield = 2,
            reagents = { { itemIDs = { FLOUR }, count = 2 }, { itemIDs = { SPICE }, count = 1 } } },
    }, { [RAW] = true, [FLOUR] = true })
    world.state:SetAction(FLOUR, "craft", nil, nil, 2)
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 5, [FLOUR] = 5, [SPICE] = 3 })
    bank(world, { [RAW] = 4, [FLOUR] = 4 })
    local summary = world.state:Summary()
    local covered, uncovered = 0, 0
    local item
    for _, item in ipairs({ RAW, FLOUR }) do
        local planned = world.state:CraftPlanFor(summary, item, 5)
        if planned.plan.covered then
            covered = covered + 1
        else
            uncovered = uncovered + 1
            test.assertEqual(SPICE, planned.plan.missing[1].itemID)
            test.assertEqual(3, planned.plan.missing[1].short)
        end
    end
    test.assertEqual(1, covered, "the 3 Mild Spices are allocated once")
    test.assertEqual(1, uncovered)
    test.assertEqual(nil, needRow(summary, SPICE), "no shopping for stock the plan claimed")
end)

test.test("Craft into: two dispositions selecting one recipe keep one executable Craft row", function()
    -- The recipe takes 2 Raw Fish and 1 Flour; each is the other's other reagent.
    local world = twoIntoWorld({
        { itemID = COOKED, recipeID = 1, minYield = 2,
            reagents = { { itemIDs = { RAW }, count = 2 }, { itemIDs = { FLOUR }, count = 1 } } },
    }, { [RAW] = true, [FLOUR] = true })
    world.state:SetCounts({ [COOKED] = 5, [RAW] = 6, [FLOUR] = 3 })
    bank(world, { [RAW] = 4, [FLOUR] = 4 })
    local crafts = 0
    local _, row
    for _, row in ipairs(world.state:Jobs(bankCount(world)).leaveBehind) do
        if row.action == "craft" and row.craft ~= nil and row.craft.covered and row.craft.count > 0 then
            crafts = crafts + 1
        end
    end
    test.assertEqual(1, crafts, "one covered Craft job, not none and not two")
end)

-- CodeRabbit on PR #164 (10a0363): a plan that becomes covered once the
-- holds shrink its surplus is held too.
test.test("Craft into: a plan covered only after the holds are applied holds its own reagents", function()
    local world = twoIntoWorld({
        { itemID = COOKED, recipeID = 1, minYield = 1,
            reagents = { { itemIDs = { RAW }, count = 2 }, { itemIDs = { SPICE }, count = 1 } } },
        { itemID = BREAD, recipeID = 2, minYield = 1,
            reagents = { { itemIDs = { FLOUR }, count = 1 }, { itemIDs = { RAW }, count = 1 },
                { itemIDs = { SPICE }, count = 1 } } },
    }, { [RAW] = true, [FLOUR] = true }, { base = {}, junk = { limit(RAW, 0), limit(FLOUR, 0) } })
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    world.state:SetAction(FLOUR, "craft", nil, nil, 2)
    world.state:SetCounts({ [FLOUR] = 3, [RAW] = 5 })
    bank(world, { [FLOUR] = 4, [RAW] = 4, [SPICE] = 4 })
    local summary = world.state:Summary()
    local need = needRow(summary, SPICE)
    test.assertTrue(need ~= nil, "the Spice is held for both crafts")
    test.assertEqual(4, need.need, "3 for the Flour crafts and 1 for the Raw craft")
    for _, item in ipairs({ FLOUR, RAW }) do
        local planned = world.state:CraftPlanFor(summary, item, leaveRow(summary, item).extra)
        test.assertTrue(planned.plan.covered)
    end
end)

-- The world of the test above: Raw Fish and Flour plans, the Raw Fish one
-- covered only once the holds are applied.
local function heldIntoWorld()
    local world = twoIntoWorld({
        { itemID = COOKED, recipeID = 1, minYield = 1,
            reagents = { { itemIDs = { RAW }, count = 2 }, { itemIDs = { SPICE }, count = 1 } } },
        { itemID = BREAD, recipeID = 2, minYield = 1,
            reagents = { { itemIDs = { FLOUR }, count = 1 }, { itemIDs = { RAW }, count = 1 },
                { itemIDs = { SPICE }, count = 1 } } },
    }, { [RAW] = true, [FLOUR] = true }, { base = {}, junk = { limit(RAW, 0), limit(FLOUR, 0) } })
    world.state:SetAction(RAW, "craft", nil, nil, 1)
    world.state:SetAction(FLOUR, "craft", nil, nil, 2)
    world.state:SetCounts({ [FLOUR] = 3, [RAW] = 5 })
    bank(world, { [FLOUR] = 4, [RAW] = 4, [SPICE] = 4 })
    return world
end

-- Counts CraftTools.Plan calls while fn runs.
local function countPlans(fn)
    local plan, calls = addon.CraftTools.Plan, 0
    addon.CraftTools.Plan = function(...)
        calls = calls + 1
        return plan(...)
    end
    local ok, result = pcall(fn)
    addon.CraftTools.Plan = plan
    if not ok then
        error(result, 0)
    end
    return calls, result
end

test.test("Craft into: a held plan that now crafts more than it was held for is planned again", function()
    local world = heldIntoWorld()
    local settled = countPlans(function()
        return world.state:Summary()
    end)
    -- The summary rebuilt with the re-plan's holds crafts one more of each
    -- plan than those holds were made for.
    local covered, seen = world.state.CoveredIntos, 0
    world.state.CoveredIntos = function(self, summary)
        local result = covered(self, summary)
        seen = seen + 1
        if seen == 3 then
            local itemID
            for itemID in pairs(result) do
                result[itemID] = result[itemID] + 1
            end
        end
        return result
    end
    local calls, summary = countPlans(function()
        return world.state:Summary()
    end)
    world.state.CoveredIntos = nil
    test.assertTrue(calls > settled, "the plans are worked out again for the larger counts")
    test.assertTrue(world.state:CraftPlanFor(summary, FLOUR, leaveRow(summary, FLOUR).extra).plan.covered)
end)

test.test("Craft into: plans that never settle craft nothing, with an alert and no shortfall text", function()
    local world = heldIntoWorld()
    -- Every rebuilt summary crafts more Flour than the holds were made for.
    local covered, calls = world.state.CoveredIntos, 0
    world.state.CoveredIntos = function(self, summary)
        local result = covered(self, summary)
        calls = calls + 1
        if result[FLOUR] ~= nil then
            result[FLOUR] = result[FLOUR] + calls
        end
        return result
    end
    local plans, summary = countPlans(function()
        return world.state:Summary()
    end)
    test.assertEqual(4, plans, "the first plan and three more, then it stops")
    local flour = world.state:CraftPlanFor(summary, FLOUR, leaveRow(summary, FLOUR).extra)
    test.assertFalse(flour.plan.covered, "unsure: the Flour crafts nothing")
    test.assertEqual(0, #flour.plan.missing)
    local jobs = world.state:Jobs(bankCount(world))
    world.state.CoveredIntos = nil
    local found = false
    local row
    for _, row in ipairs(jobs.leaveBehind) do
        if row.itemID == FLOUR and row.craft ~= nil then
            found = true
            test.assertFalse(row.craft.covered, "the Craft button has nothing to craft")
        end
        test.assertFalse(row.itemID == FLOUR and row.action == "bank", "no Stash for a craft that won't run")
    end
    test.assertTrue(found)
end)
