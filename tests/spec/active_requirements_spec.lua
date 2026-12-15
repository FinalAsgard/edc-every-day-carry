local test = require("tests.test_helper")

local addon = test.newAddon("Core/Persistence.lua", "Core/Requirement.lua", "Core/Library.lua",
    "Core/ActiveRequirements.lua")

local ITEM = 100

local function entry(mode, count, allowExtras)
    return { itemID = ITEM, mode = mode, count = count, allowExtras = allowExtras == true, anyRank = false }
end

-- The design's scenarios: a base list and one modifier ("Raid"), both on
-- unless `inactive`. Returns ITEM's requirement and the active names.
local function scenario(baseEntry, modifierEntry, inactive)
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    local library = addon.Library.Create(database)
    local id = library:CreateList("Raid", "aria", "Raid")
    table.insert(database.lists[id].items, modifierEntry)
    if not inactive then
        library:SetActive("aria", id, true)
    end
    local requirements, names = addon.ActiveRequirements.Build({ baseEntry }, library, "aria")
    return requirements[ITEM], names
end

test.test("Carry 20 on Base + Limit 5 on a modifier needs 20, with a max of 20", function()
    local requirement = scenario(entry("carry", 20), entry("limit", 5))

    test.assertEqual(20, requirement.min)
    test.assertEqual(20, requirement.max)
    test.assertEqual("Base", requirement.minSource)
    test.assertEqual("Base", requirement.maxSource)
    test.assertEqual("carry", requirement.maxMode)
end)

test.test("Limit 0 on Base + Limit 40 on a modifier allows up to 40, needing none", function()
    local requirement = scenario(entry("limit", 0), entry("limit", 40))

    test.assertEqual(0, requirement.min)
    test.assertEqual(40, requirement.max)
    test.assertEqual("Raid", requirement.maxSource, "the modifier loosened the limit")
    test.assertEqual("limit", requirement.maxMode)
    test.assertEqual("ok", addon.Requirement.Status(requirement, 40))
    test.assertEqual("over", addon.Requirement.Status(requirement, 41))
end)

test.test("Limit 0 on Base + Carry 20 on a modifier needs 20, with a max of 20", function()
    local requirement = scenario(entry("limit", 0), entry("carry", 20))

    test.assertEqual(20, requirement.min)
    test.assertEqual(20, requirement.max)
    test.assertEqual("Raid", requirement.minSource)
    test.assertEqual("Raid", requirement.maxSource)
    test.assertEqual("missing", addon.Requirement.Status(requirement, 0))
end)

test.test("Carry 5 with extras + Limit 3 has no maximum", function()
    local requirement = scenario(entry("carry", 5, true), entry("limit", 3))

    test.assertEqual(5, requirement.min)
    test.assertEqual(addon.Requirement.UNBOUNDED, requirement.max)
    test.assertEqual("Base", requirement.maxSource)
    test.assertEqual("ok", addon.Requirement.Status(requirement, 500))
end)

test.test("an inactive modifier contributes nothing", function()
    local requirement, names = scenario(entry("carry", 5), entry("carry", 20), true)

    test.assertEqual(5, requirement.min)
    test.assertEqual(5, requirement.max)
    test.assertEqual("Base", requirement.minSource)
    test.assertEqual("Base", table.concat(names, ","))
end)

test.test("two active lists need the highest Carry, not the sum, and name the deciding list", function()
    local requirement, names = scenario(entry("carry", 5), entry("carry", 8))

    test.assertEqual(8, requirement.min)
    test.assertEqual("Raid", requirement.minSource)
    test.assertEqual("Base,Raid", table.concat(names, ","))
end)

test.test("on a tie Base decides, ahead of the modifier", function()
    local requirement = scenario(entry("carry", 10), entry("carry", 10))

    test.assertEqual("Base", requirement.minSource)
    test.assertEqual("Base", requirement.maxSource)
end)

test.test("without a library only Base applies", function()
    local requirements, names = addon.ActiveRequirements.Build({ entry("carry", 3) }, nil, "aria")

    test.assertEqual(3, requirements[ITEM].min)
    test.assertEqual("Base", table.concat(names, ","))
end)
