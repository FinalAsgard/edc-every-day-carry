local test = require("tests.test_helper")

local addon = test.newAddon("Core/AutoOpenPolicy.lua", "Core/Exclusions.lua", "Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua")
local AutoOpenPolicy, Exclusions = addon.AutoOpenPolicy, addon.Exclusions

local function newPolicy()
    local clock = { now = 1000 }
    local policy = AutoOpenPolicy.Create(function()
        return clock.now
    end)
    return policy, clock
end

local function facts(overrides)
    local value = { enabled = true, resting = true, short = 1, over = 0, windowOpen = false, inCombat = false,
        inInstance = false, excluded = false }
    local key, setting
    for key, setting in pairs(overrides or {}) do
        value[key] = setting
    end
    return value
end

test.test("it opens on entering rest while something is short or over", function()
    local policy = newPolicy()
    test.assertEqual("open", policy:Decide(facts()))
    test.assertEqual("open", policy:Decide(facts({ short = 0, over = 2 })))
    test.assertEqual(nil, policy:Decide(facts({ short = 0, over = 0 })), "squared away: no")
    test.assertEqual(nil, policy:Decide(facts({ enabled = false })), "setting off: no")
    test.assertEqual(nil, policy:Decide(facts({ resting = false })))
    test.assertEqual(nil, policy:Decide(facts({ windowOpen = true })), "an open window blocks it")
    test.assertEqual(nil, policy:Decide(facts({ inInstance = true })), "never in an instance")
    test.assertEqual(nil, policy:Decide(facts({ excluded = true })), "never in an excluded place")
end)

test.test("in combat it waits for combat to end", function()
    local policy = newPolicy()
    test.assertEqual("wait", policy:Decide(facts({ inCombat = true })))
    test.assertTrue(policy.pending)
    test.assertEqual("open", policy:Decide(facts()), "combat over, still resting and short")
    test.assertFalse(policy.pending)
    policy:Decide(facts({ inCombat = true }))
    policy:RestChanged(false)
    test.assertFalse(policy.pending, "left rest during combat: nothing pending")
end)

test.test("suppression lasts 10 minutes after opening or dismissing", function()
    local policy, clock = newPolicy()
    policy:Suppress()
    clock.now = clock.now + 599
    test.assertEqual(nil, policy:Decide(facts()), "9:59: still suppressed")
    clock.now = clock.now + 1
    test.assertEqual("open", policy:Decide(facts()), "10:00: free again")
end)

test.test("suppression ends after more than 2 minutes out of rest", function()
    local policy, clock = newPolicy()
    policy:Suppress()
    policy:RestChanged(false)
    clock.now = clock.now + 119
    policy:RestChanged(true)
    test.assertEqual(nil, policy:Decide(facts()), "1:59 away: still suppressed")

    policy:RestChanged(false)
    clock.now = clock.now + 121
    policy:RestChanged(true)
    test.assertEqual("open", policy:Decide(facts()), "2:01 away: suppression over")
end)

test.test("a zone exclusion covers its subzones; a subzone exclusion covers only itself", function()
    local store = Exclusions.Create({})
    test.assertTrue(store:Add("Elwynn Forest", "Goldshire"))
    test.assertTrue(store:Matches("Elwynn Forest", "Goldshire"))
    test.assertFalse(store:Matches("Elwynn Forest", "Northshire"), "the rest of the zone is fine")
    test.assertFalse(store:Matches("Elwynn Forest", ""))

    test.assertTrue(store:Add("Stormwind City", nil))
    test.assertTrue(store:Matches("Stormwind City", "Trade District"))
    test.assertTrue(store:Matches("Stormwind City", ""))
    test.assertFalse(store:Matches("", ""))
end)

test.test("no duplicates; remove takes one out; labels name the place", function()
    local store = Exclusions.Create({})
    store:Add("Stormwind City", "Trade District")
    test.assertFalse(store:Add("Stormwind City", "Trade District"))
    test.assertFalse(store:Add("", "x"), "no zone, no entry")
    test.assertTrue(store:Add("Stormwind City", ""), "an empty subzone means the whole zone")
    test.assertFalse(store:Add("Stormwind City"))
    test.assertEqual(2, #store:All())
    test.assertEqual("Trade District, Stormwind City", Exclusions.Label(store:All()[1]))
    test.assertEqual("All of Stormwind City", Exclusions.Label(store:All()[2]))
    test.assertTrue(store:Remove("Stormwind City", "Trade District"))
    test.assertEqual(1, #store:All())
end)

test.test("saved exclusions are repaired: bad entries go", function()
    local database = addon.Persistence.NewDatabase()
    database.exclusions = { { zone = "Ironforge" }, { zone = 5 }, "x", { zone = "Darnassus", subzone = "" },
        { zone = "Orgrimmar", subzone = "Valley of Honor" } }
    local repaired = addon.Persistence.Repair(database)
    test.assertEqual(2, #repaired.exclusions)
    test.assertEqual("Valley of Honor", repaired.exclusions[2].subzone)
end)
