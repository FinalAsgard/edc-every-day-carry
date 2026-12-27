local test = require("tests.test_helper")

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Requirement.lua", "Core/Library.lua",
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
    local id = library:CreateList("Raid", "aria", "cat3")
    table.insert(database.lists[id].items, modifierEntry)
    if not inactive then
        addon.Profiles.SetChecked(library:Character("aria"), "custom", id, true)
    end
    local requirements, names = addon.ActiveRequirements.Build({ character = { baseEntry }, library = library,
        characterKey = "aria" })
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
    test.assertEqual("", table.concat(names, ","), "no modifier is on")
end)

test.test("two active lists need the highest Carry, not the sum, and name the deciding list", function()
    local requirement, names = scenario(entry("carry", 5), entry("carry", 8))

    test.assertEqual(8, requirement.min)
    test.assertEqual("Raid", requirement.minSource)
    test.assertEqual("Raid", table.concat(names, ","))
end)

test.test("on a tie Base decides, ahead of the modifier", function()
    local requirement = scenario(entry("carry", 10), entry("carry", 10))

    test.assertEqual("Base", requirement.minSource)
    test.assertEqual("Base", requirement.maxSource)
end)

test.test("without a library only the Base kit applies", function()
    local requirements, names = addon.ActiveRequirements.Build({ character = { entry("carry", 3) },
        characterKey = "aria" })

    test.assertEqual(3, requirements[ITEM].min)
    test.assertEqual(0, #names)
end)

local OTHER = 200

local function other(mode, count)
    return { itemID = OTHER, mode = mode, count = count, allowExtras = false, anyRank = false }
end

-- Universal, Aria's own list and an active "Raid" modifier.
local function baseKit(universal, character, modifier)
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    local library = addon.Library.Create(database)
    local id = library:CreateList("Raid", "aria", "cat3")
    database.lists[id].items = modifier or {}
    addon.Profiles.SetChecked(library:Character("aria"), "custom", id, true)
    return addon.ActiveRequirements.Build({
        universal = universal,
        character = character,
        characterName = "Aria",
        library = library,
        characterKey = "aria",
    })
end

test.test("Universal, the character list and the modifiers all count, in that order", function()
    local sources = addon.ActiveRequirements.Sources({
        universal = { entry("carry", 1) },
        character = { other("carry", 2) },
        characterName = "Aria",
    })

    test.assertEqual(2, #sources)
    test.assertEqual("Universal", sources[1].name)
    test.assertEqual("Aria", sources[2].name)
end)

test.test("a Universal item is required on its own and named Universal", function()
    local requirements, names = baseKit({ entry("carry", 4) }, { other("carry", 2) }, {})

    test.assertEqual(4, requirements[ITEM].min)
    test.assertEqual("Universal", requirements[ITEM].minSource)
    test.assertEqual(2, requirements[OTHER].min)
    test.assertEqual("Aria", requirements[OTHER].minSource, "the character list is named after the character")
    test.assertEqual("Raid", table.concat(names, ","), "only modifiers are listed as active lists")
end)

test.test("the combining rules are unchanged across Universal, the character list and modifiers", function()
    local requirement = baseKit({ entry("limit", 0) }, { entry("carry", 3) }, { entry("carry", 6) })[ITEM]

    test.assertEqual(6, requirement.min, "the highest Carry")
    test.assertEqual(6, requirement.max)
    test.assertEqual("Raid", requirement.minSource)

    requirement = baseKit({ entry("limit", 0) }, {}, { entry("limit", 10) })[ITEM]
    test.assertEqual(0, requirement.min)
    test.assertEqual(10, requirement.max, "a modifier's limit loosens Universal's Never")
    test.assertEqual("Raid", requirement.maxSource)
end)

test.test("on a tie Universal decides ahead of the character list, which beats a modifier", function()
    local requirement = baseKit({ entry("carry", 5) }, { entry("carry", 5) }, { entry("carry", 5) })[ITEM]
    test.assertEqual("Universal", requirement.minSource)
    test.assertEqual("Universal", requirement.maxSource)

    requirement = baseKit({}, { entry("carry", 5) }, { entry("carry", 5) })[ITEM]
    test.assertEqual("Aria", requirement.minSource)
end)

test.test("only the selected profile's lists count, and a Carry there beats a Never in the Base", function()
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    local aria = database.characters.aria
    local library = addon.Library.Create(database)
    local forge = library:CreateList("Forge Work", "aria")
    database.lists[forge].items = { entry("carry", 1) }
    local crafting = addon.Profiles.Create(aria, "Crafting")
    addon.Profiles.SetChecked(aria, crafting, forge, true)
    local options = { character = { entry("limit", 0) }, characterName = "Aria", library = library,
        characterKey = "aria" }

    local requirements, names = addon.ActiveRequirements.Build(options)
    test.assertEqual(0, requirements[ITEM].max, "on Custom the hammer stays home")
    test.assertEqual(0, #names)

    addon.Profiles.Select(aria, crafting)
    requirements, names = addon.ActiveRequirements.Build(options)
    test.assertEqual(1, requirements[ITEM].min, "Crafting brings it back")
    test.assertEqual("Forge Work", requirements[ITEM].minSource)
    test.assertEqual("Forge Work", names[1])
end)

test.test("ignored items leave their list only; one on another active list still counts", function()
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    local aria = database.characters.aria
    local library = addon.Library.Create(database)
    local raid = library:CreateList("Raid", "aria")
    database.lists[raid].items = { entry("carry", 5), other("carry", 3) }
    addon.Profiles.SetChecked(aria, "custom", raid, true)
    local options = { universal = { entry("carry", 2) }, character = {}, characterName = "Aria",
        library = library, characterKey = "aria", record = aria }
    addon.Ignores.Ignore(aria, raid, ITEM, 0)
    addon.Ignores.Ignore(aria, raid, OTHER, 0)

    local requirements = addon.ActiveRequirements.Build(options)
    test.assertEqual(2, requirements[ITEM].min, "Universal still needs it")
    test.assertEqual("Universal", requirements[ITEM].minSource)
    test.assertEqual("universal", requirements[ITEM].minSourceId)
    test.assertEqual(nil, requirements[OTHER], "only on the ignored list: not required at all")

    addon.Ignores.Ignore(aria, "universal", ITEM, 0)
    requirements = addon.ActiveRequirements.Build(options)
    test.assertEqual(nil, requirements[ITEM])
end)
