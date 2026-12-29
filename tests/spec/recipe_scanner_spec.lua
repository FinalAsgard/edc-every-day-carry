local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon("Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Adapters/RecipeScanner.lua")
local RecipeScanner = addon.RecipeScanner

-- A faked C_TradeSkillUI with Cooking open: one learned recipe with a basic
-- slot, a ranked basic slot, an optional slot and a finishing slot, one
-- unlearned recipe.
local function setup(overrides)
    local state = {
        window = { professionID = 185, professionName = "Cooking" },
        linked = false,
        guild = false,
        ids = { 11, 12 },
        recipes = {
            [11] = { name = "Roast Boar", learned = true },
            [12] = { name = "Iron Oven", learned = false },
        },
        schematics = {
            [11] = { outputItemID = 500, quantityMin = 2, quantityMax = 3, reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 3, reagents = { { itemID = 700 } } },
                { reagentType = 1, quantityRequired = 2, reagents = { { itemID = 701 }, { itemID = 702 } } },
                { reagentType = 0, quantityRequired = 1, reagents = { { itemID = 703 } } },
                { reagentType = 2, quantityRequired = 1, reagents = { { itemID = 704 } } },
            } },
            [12] = { outputItemID = 501, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 1, reagents = { { itemID = 705 } } },
            } },
        },
        professions = { { "Tailoring", 197 }, { "Cooking", 185 } },
    }
    local environment = FakeFrames.install({
        C_TradeSkillUI = {
            GetAllRecipeIDs = function() return state.ids end,
            GetRecipeInfo = function(id) return state.recipes[id] end,
            GetRecipeSchematic = function(id) return state.schematics[id] end,
            GetBaseProfessionInfo = function() return state.window end,
            IsTradeSkillLinked = function() return state.linked end,
            IsTradeSkillGuild = function() return state.guild end,
        },
        GetProfessions = function() return 1, 2 end,
        GetProfessionInfo = function(index)
            local profession = state.professions[index]
            return profession[1], nil, 1, 300, 0, 0, profession[2]
        end,
    })
    local key, value
    for key, value in pairs(overrides or {}) do
        environment[key] = value
    end
    local cache, changes = {}, 0
    local clock = 100
    local scanner = RecipeScanner.Create({ environment = environment, recipes = cache, now = function()
        return clock
    end, onChange = function()
        changes = changes + 1
    end })
    return scanner, state, cache, function() return changes end, environment
end

test.test("opening your own profession caches its learned recipes", function()
    local scanner, _, cache, changes = setup()
    scanner:OnEvent("TRADE_SKILL_SHOW")
    local cooking = cache["185"]
    test.assertEqual("Cooking", cooking.name)
    test.assertEqual(100, cooking.scannedAt)
    test.assertEqual(nil, cooking.recipes[501], "unlearned recipes are skipped")
    local recipe = cooking.recipes[500]
    test.assertEqual(11, recipe.recipeID)
    test.assertEqual(2, recipe.minYield, "quantityMin is the yield")
    test.assertEqual(2, #recipe.reagents, "basic slots only")
    test.assertEqual(3, recipe.reagents[1].count)
    test.assertEqual(700, recipe.reagents[1].itemIDs[1])
    test.assertEqual(701, recipe.reagents[2].itemIDs[1])
    test.assertEqual(702, recipe.reagents[2].itemIDs[2], "every rank of a slot is kept")
    test.assertEqual(1, changes())
end)

test.test("the scan is filed under the open profession and never covers the others", function()
    local scanner, state, cache = setup()
    scanner:OnEvent("TRADE_SKILL_SHOW")
    state.window = { professionID = 197, professionName = "Tailoring" }
    state.ids = { 11 }
    scanner:OnEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
    test.assertTrue(cache["185"] ~= nil)
    test.assertTrue(cache["197"] ~= nil)
    local scanned = 0
    for _ in pairs(cache) do
        scanned = scanned + 1
    end
    test.assertEqual(2, scanned)
end)

test.test("linked, guild, closed and foreign windows are ignored", function()
    local scanner, state, cache, changes = setup()
    state.linked = true
    scanner:OnEvent("TRADE_SKILL_SHOW")
    state.linked, state.guild = false, true
    scanner:OnEvent("TRADE_SKILL_LIST_UPDATE")
    state.guild = false
    state.window = { professionID = 0, professionName = "" }
    scanner:OnEvent("TRADE_SKILL_SHOW")
    state.window = { professionID = 333, professionName = "Enchanting" }
    scanner:OnEvent("TRADE_SKILL_SHOW")
    test.assertEqual(nil, next(cache))
    test.assertEqual(0, changes())
    state.window = { professionID = 185, professionName = "Cooking" }
    state.ids = {}
    scanner:OnEvent("TRADE_SKILL_SHOW")
    test.assertEqual(nil, next(cache), "an empty list means the data hasn't loaded")
end)

test.test("list updates rescan while the window is open, debounced, and not after it closes", function()
    local queued = {}
    local scanner, state, cache, changes = setup({ C_Timer = { After = function(_, fn) table.insert(queued, fn) end } })
    scanner:OnEvent("TRADE_SKILL_LIST_UPDATE")
    test.assertEqual(0, #queued, "closed: nothing")
    scanner:OnEvent("TRADE_SKILL_SHOW")
    state.recipes[12].learned = true
    scanner:OnEvent("TRADE_SKILL_LIST_UPDATE")
    scanner:OnEvent("TRADE_SKILL_LIST_UPDATE")
    test.assertEqual(1, #queued, "one pending scan")
    queued[1]()
    test.assertTrue(cache["185"].recipes[501] ~= nil, "a recipe learned since is picked up")
    scanner:OnEvent("TRADE_SKILL_LIST_UPDATE")
    scanner:OnEvent("TRADE_SKILL_CLOSE")
    local before = changes()
    queued[2]()
    test.assertEqual(before, changes(), "a scan after the window closed saves nothing")
    test.assertEqual(100, cache["185"].scannedAt)
end)

test.test("NEW_RECIPE_LEARNED marks the cache stale and the next scan clears it", function()
    local scanner, _, cache = setup()
    scanner:OnEvent("TRADE_SKILL_SHOW")
    scanner:OnEvent("TRADE_SKILL_CLOSE")
    scanner:OnEvent("NEW_RECIPE_LEARNED")
    test.assertTrue(cache["185"].stale)
    test.assertTrue(cache["185"].recipes[500] ~= nil, "the cache is kept")
    scanner:OnEvent("TRADE_SKILL_SHOW")
    test.assertEqual(nil, cache["185"].stale)
end)

test.test("a profession the character no longer has is forgotten", function()
    local scanner, state, cache = setup()
    scanner:OnEvent("TRADE_SKILL_SHOW")
    state.professions = { { "Tailoring", 197 } }
    scanner:OnEvent("SKILL_LINES_CHANGED")
    test.assertEqual(nil, cache["185"])
    cache["999"] = { name = "Smithing", recipes = {} }
    scanner:Start()
    test.assertEqual(nil, cache["999"], "and at login")
end)

test.test("an unreadable profession list forgets nothing", function()
    local scanner, _, cache = setup({ GetProfessions = false })
    cache["185"] = { name = "Cooking", recipes = {} }
    scanner:OnEvent("SKILL_LINES_CHANGED")
    test.assertTrue(cache["185"] ~= nil)
end)

test.test("recipes are unavailable when a call is missing, and nothing raises", function()
    local scanner, _, cache, _, environment = setup()
    environment.C_TradeSkillUI.GetRecipeSchematic = nil
    test.assertFalse(scanner:Available())
    scanner:OnEvent("TRADE_SKILL_SHOW")
    test.assertEqual(nil, next(cache))
    test.assertEqual("EDC recipes: unavailable on this client", scanner:ProbeLines()[1])
    environment.C_TradeSkillUI = nil
    scanner:OnEvent("TRADE_SKILL_SHOW")
    scanner:OnEvent("TRADE_SKILL_LIST_UPDATE")
    test.assertEqual(nil, next(cache))
end)

test.test("a schematic that raises skips that recipe only", function()
    local scanner, state, cache, _, environment = setup()
    state.ids = { 11, 12 }
    state.recipes[12].learned = true
    environment.C_TradeSkillUI.GetRecipeSchematic = function(id)
        if id == 12 then
            error("boom")
        end
        return state.schematics[id]
    end
    scanner:OnEvent("TRADE_SKILL_SHOW")
    test.assertTrue(cache["185"].recipes[500] ~= nil)
    test.assertEqual(nil, cache["185"].recipes[501])
end)

test.test("the probe prints the cache lines", function()
    local scanner, _, _ = setup()
    local lines = scanner:ProbeLines()
    test.assertContains(lines[1], "empty (open each profession window once)")
    test.assertContains(lines[2], "Tailoring (not scanned), Cooking (not scanned)")
    scanner:OnEvent("TRADE_SKILL_SHOW")
    lines = scanner:ProbeLines()
    test.assertContains(lines[1], "Cooking (id 185): 1 recipes")
    test.assertContains(lines[2], "Tailoring (not scanned), Cooking")
    test.assertContains(lines[3], "window: open, events TRADE_SKILL_SHOW x1")
end)

local function withRequirements(requirements, seen, names)
    local scanner, state, cache, changes, environment = setup({
        C_Item = { GetItemNameByID = function(id) return (names or {})[id] end },
    })
    scanner.seenItems = function() return seen or {} end
    environment.C_TradeSkillUI.GetRecipeRequirements = function(id) return requirements[id] end
    return scanner, state, cache, changes, environment
end

test.test("typed requirements are saved as tools and places", function()
    local scanner, _, cache = withRequirements({ [11] = {
        { name = "Flint and Tinder", type = "Tool", itemID = 800 },
        { name = "Mining Pick", type = "totem" },
        { name = "Cooking Fire", type = "spell focus" },
        { name = "Stormwind", type = "area" },
    } })
    scanner:OnEvent("TRADE_SKILL_SHOW")
    local recipe = cache["185"].recipes[500]
    test.assertEqual(2, #recipe.tools)
    test.assertEqual("Flint and Tinder", recipe.tools[1].name)
    test.assertEqual(800, recipe.tools[1].itemID)
    test.assertEqual("Mining Pick", recipe.tools[2].name)
    test.assertEqual(nil, recipe.tools[2].itemID, "name only when it can't be resolved")
    test.assertEqual("Cooking Fire", recipe.places[1])
    test.assertEqual("Stormwind", recipe.places[2])
end)

test.test("untyped requirements: a name matching a seen item is a tool, anything else a place", function()
    local scanner, _, cache = withRequirements({ [11] = {
        { name = "Flint and Tinder" }, { name = "Anvil" }, "Forge",
    } }, { 800, 801 }, { [800] = "Flint and Tinder", [801] = "Mining Pick" })
    scanner:OnEvent("TRADE_SKILL_SHOW")
    local recipe = cache["185"].recipes[500]
    test.assertEqual(1, #recipe.tools)
    test.assertEqual(800, recipe.tools[1].itemID)
    test.assertEqual("Anvil", recipe.places[1])
    test.assertEqual("Forge", recipe.places[2])
end)

test.test("a missing, failing or unusable requirements call leaves a recipe with none", function()
    local scanner, _, cache, _, environment = setup()
    scanner:OnEvent("TRADE_SKILL_SHOW")
    test.assertEqual(nil, cache["185"].recipes[500].tools, "call missing")
    environment.C_TradeSkillUI.GetRecipeRequirements = function() error("boom") end
    scanner:OnEvent("TRADE_SKILL_SHOW")
    test.assertTrue(cache["185"].recipes[500] ~= nil, "raising never drops the recipe")
    test.assertEqual(nil, cache["185"].recipes[500].tools)
    environment.C_TradeSkillUI.GetRecipeRequirements = function() return 5 end
    scanner:OnEvent("TRADE_SKILL_SHOW")
    test.assertEqual(nil, cache["185"].recipes[500].places)
end)
