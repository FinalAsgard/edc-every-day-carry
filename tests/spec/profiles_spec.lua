local test = require("tests.test_helper")

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Library.lua")
local Profiles = addon.Profiles

-- Aria, linking "Tank" and "Heal", with only Custom.
local function newWorld()
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.bryn = addon.Persistence.NewCharacter("Bryn")
    local library = addon.Library.Create(database)
    local tank = library:CreateList("Tank", "aria")
    local heal = library:CreateList("Heal", "aria")
    library:Link("bryn", tank)
    return {
        database = database,
        library = library,
        aria = database.characters.aria,
        bryn = database.characters.bryn,
        tank = tank,
        heal = heal,
    }
end

test.test("a character starts with Custom, selected", function()
    local world = newWorld()
    local list = Profiles.List(world.aria)
    test.assertEqual(1, #list)
    test.assertEqual("Custom", list[1].name)
    test.assertEqual("custom", Profiles.Selected(world.aria).id)
end)

test.test("create adds a profile at the end with nothing checked, and refuses bad names", function()
    local world = newWorld()
    local id = Profiles.Create(world.aria, "  Questing ")
    test.assertEqual("Questing", Profiles.Get(world.aria, id).name)
    test.assertEqual(2, #Profiles.List(world.aria))
    test.assertFalse(Profiles.IsChecked(world.aria, id, world.tank))
    test.assertEqual("taken", select(2, Profiles.Create(world.aria, "questing")))
    test.assertEqual("taken", select(2, Profiles.Create(world.aria, "custom")))
    test.assertEqual("empty name", select(2, Profiles.Create(world.aria, "  ")))
    test.assertEqual("too long", select(2, Profiles.Create(world.aria, string.rep("x", 25))))
    test.assertEqual(1, #Profiles.List(world.bryn), "profiles belong to one character")
end)

test.test("rename changes a profile's name; Custom keeps its own", function()
    local world = newWorld()
    local id = Profiles.Create(world.aria, "Questing")
    Profiles.Create(world.aria, "Crafting")
    test.assertTrue(Profiles.Rename(world.aria, id, "Healing Dungeon"))
    test.assertEqual("Healing Dungeon", Profiles.Get(world.aria, id).name)
    test.assertEqual("taken", select(2, Profiles.Rename(world.aria, id, "Crafting")))
    test.assertTrue(Profiles.Rename(world.aria, id, "healing dungeon"), "its own name in a new case is fine")
    test.assertEqual("custom", select(2, Profiles.Rename(world.aria, "custom", "Mine")))
    test.assertEqual("unknown profile", select(2, Profiles.Rename(world.aria, "nope", "X")))
end)

test.test("select picks a profile; its checked lists become the active ones", function()
    local world = newWorld()
    local questing = Profiles.Create(world.aria, "Questing")
    Profiles.SetChecked(world.aria, "custom", world.tank, true)
    Profiles.SetChecked(world.aria, questing, world.heal, true)

    test.assertTrue(world.library:IsActive("aria", world.tank))
    test.assertTrue(Profiles.Select(world.aria, questing))
    test.assertFalse(world.library:IsActive("aria", world.tank))
    test.assertTrue(world.library:IsActive("aria", world.heal))
    test.assertTrue(Profiles.ActiveListIds(world.aria)[world.heal])
    test.assertEqual("unknown profile", select(2, Profiles.Select(world.aria, "nope")))
    test.assertEqual(questing, Profiles.Selected(world.aria).id, "a failed select changes nothing")
end)

test.test("Custom can't be deleted; deleting the selected profile selects Custom", function()
    local world = newWorld()
    local questing = Profiles.Create(world.aria, "Questing")
    local crafting = Profiles.Create(world.aria, "Crafting")
    test.assertEqual("custom", select(2, Profiles.Delete(world.aria, "custom")))
    Profiles.Select(world.aria, questing)

    test.assertTrue(Profiles.Delete(world.aria, crafting))
    test.assertEqual(questing, Profiles.Selected(world.aria).id, "deleting another leaves the selection")
    test.assertTrue(Profiles.Delete(world.aria, questing))
    test.assertEqual("custom", Profiles.Selected(world.aria).id)
    test.assertEqual(1, #Profiles.List(world.aria))
end)

test.test("only linked lists can be checked", function()
    local world = newWorld()
    test.assertEqual("not linked", select(2, Profiles.SetChecked(world.bryn, "custom", world.heal, true)))
    test.assertTrue(Profiles.SetChecked(world.bryn, "custom", world.tank, true))
    test.assertTrue(Profiles.IsChecked(world.bryn, "custom", world.tank))
    test.assertFalse(Profiles.IsChecked(world.aria, "custom", world.tank), "each character has its own")
    test.assertTrue(Profiles.SetChecked(world.bryn, "custom", world.tank, false))
    test.assertFalse(Profiles.IsChecked(world.bryn, "custom", world.tank))
end)

test.test("a newly linked or created list starts unchecked in every profile", function()
    local world = newWorld()
    local questing = Profiles.Create(world.aria, "Questing")
    local raid = world.library:CreateList("Raid", "aria")
    world.library:Link("bryn", world.heal)
    test.assertFalse(Profiles.IsChecked(world.aria, "custom", raid))
    test.assertFalse(Profiles.IsChecked(world.aria, questing, raid))
    test.assertFalse(Profiles.IsChecked(world.bryn, "custom", world.heal))
end)

test.test("unlinking a list takes it out of every profile of that character only", function()
    local world = newWorld()
    local questing = Profiles.Create(world.aria, "Questing")
    Profiles.SetChecked(world.aria, "custom", world.tank, true)
    Profiles.SetChecked(world.aria, questing, world.tank, true)
    Profiles.SetChecked(world.bryn, "custom", world.tank, true)

    world.library:Unlink("aria", world.tank)

    test.assertEqual(nil, Profiles.Get(world.aria, "custom").lists[world.tank])
    test.assertEqual(nil, Profiles.Get(world.aria, questing).lists[world.tank])
    test.assertTrue(Profiles.IsChecked(world.bryn, "custom", world.tank))
    world.library:Link("aria", world.tank)
    test.assertFalse(Profiles.IsChecked(world.aria, questing, world.tank), "linking again starts unchecked")
end)

test.test("deleting a list takes it out of every character's profiles", function()
    local world = newWorld()
    Profiles.SetChecked(world.aria, "custom", world.tank, true)
    Profiles.SetChecked(world.bryn, "custom", world.tank, true)
    world.library:DeleteList(world.tank)
    test.assertEqual(nil, Profiles.Get(world.aria, "custom").lists[world.tank])
    test.assertEqual(nil, Profiles.Get(world.bryn, "custom").lists[world.tank])
end)

-- Aria's lists in Professions (cat4), its Blacksmithing subcategory, and Role.
local function groupWorld()
    local world = newWorld()
    local library = world.library
    local smithing = library:AddSubcategory("cat4", "Blacksmithing")
    world.mining = library:CreateList("Mining", "aria", "cat4")
    world.forge = library:CreateList("Forge Work", "aria", smithing)
    world.smithing = smithing
    library:SetCategory(world.tank, "cat1")
    library:CreateList("Unlinked", "bryn", "cat4")
    return world
end

test.test("a heading checks every list under it, its subcategories' included", function()
    local world = groupWorld()
    local ids = world.library:GroupListIds("aria", "cat4")
    test.assertEqual(2, #ids, "Mining and Forge Work; not Bryn's list")

    test.assertTrue(Profiles.SetGroupChecked(world.aria, "custom", ids, true))
    test.assertTrue(Profiles.IsChecked(world.aria, "custom", world.mining))
    test.assertTrue(Profiles.IsChecked(world.aria, "custom", world.forge))
    test.assertFalse(Profiles.IsChecked(world.aria, "custom", world.tank), "other categories untouched")
    test.assertEqual("on", Profiles.GroupState(world.aria, "custom", ids))

    Profiles.SetGroupChecked(world.aria, "custom", ids, false)
    test.assertEqual("off", Profiles.GroupState(world.aria, "custom", ids))
end)

test.test("a subcategory's heading covers only its own lists", function()
    local world = groupWorld()
    local sub = world.library:GroupListIds("aria", world.smithing)
    test.assertEqual(1, #sub)
    Profiles.SetGroupChecked(world.aria, "custom", sub, true)
    test.assertFalse(Profiles.IsChecked(world.aria, "custom", world.mining))
    test.assertEqual("on", Profiles.GroupState(world.aria, "custom", sub))
end)

test.test("some lists on is mixed; checking a mixed heading turns all on, and one toggle updates it", function()
    local world = groupWorld()
    local ids = world.library:GroupListIds("aria", "cat4")
    Profiles.SetChecked(world.aria, "custom", world.forge, true)
    test.assertEqual("mixed", Profiles.GroupState(world.aria, "custom", ids))

    Profiles.SetGroupChecked(world.aria, "custom", ids, true)
    test.assertEqual("on", Profiles.GroupState(world.aria, "custom", ids))
    Profiles.SetChecked(world.aria, "custom", world.mining, false)
    test.assertEqual("mixed", Profiles.GroupState(world.aria, "custom", ids))
end)

test.test("an empty category is off, and checking it changes nothing", function()
    local world = groupWorld()
    local ids = world.library:GroupListIds("aria", "cat2")
    test.assertEqual(0, #ids)
    test.assertEqual("off", Profiles.GroupState(world.aria, "custom", ids))
    test.assertTrue(Profiles.SetGroupChecked(world.aria, "custom", ids, true))
    test.assertEqual("off", Profiles.GroupState(world.aria, "custom", ids))
    test.assertEqual("unknown profile", select(2, Profiles.SetGroupChecked(world.aria, "nope", ids, true)))
end)

test.test("Uncategorized is a group too", function()
    local world = groupWorld()
    local ids = world.library:GroupListIds("aria", "uncategorized")
    test.assertEqual(1, #ids, "Heal has no category")
    test.assertEqual(world.heal, ids[1])
end)
