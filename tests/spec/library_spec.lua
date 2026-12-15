local test = require("tests.test_helper")

local addon = test.newAddon("Core/Persistence.lua", "Core/Library.lua")

local function newLibrary(keys)
    local database = addon.Persistence.NewDatabase()
    local index
    for index = 1, #(keys or { "aria" }) do
        local key = (keys or { "aria" })[index]
        database.characters[key] = addon.Persistence.NewCharacter(key)
    end
    return addon.Library.Create(database), database
end

test.test("create makes an empty list in its category and links the creator", function()
    local library, database = newLibrary({ "aria", "bryn" })

    local id = library:CreateList("  Healing a dungeon ", "aria", "Role")

    test.assertEqual("string", type(id))
    local list = database.lists[id]
    test.assertEqual("Healing a dungeon", list.name, "the name is trimmed")
    test.assertEqual("Role", list.category)
    test.assertEqual(0, #list.items)
    test.assertTrue(library:IsLinked("aria", id))
    test.assertFalse(library:IsLinked("bryn", id), "other characters aren't linked")
    test.assertFalse(library:IsActive("aria", id), "a new list starts off")
end)

test.test("list ids are stable and never names", function()
    local library, database = newLibrary()

    local first = library:CreateList("Raid", "aria", "Raid")
    local second = library:CreateList("Raid", "aria", "Raid")

    test.assertTrue(first ~= second, "two lists may share a name")
    test.assertTrue(first ~= "Raid" and second ~= "Raid")
    database.lists[first].name = "Molten Core"
    test.assertTrue(library:IsLinked("aria", first), "renaming keeps the id")
end)

test.test("create refuses an empty name or an unknown character", function()
    local library, database = newLibrary()

    test.assertEqual("empty name", select(2, library:CreateList("   ", "aria", "Role")))
    test.assertEqual("empty name", select(2, library:CreateList(nil, "aria", "Role")))
    test.assertEqual("unknown character", select(2, library:CreateList("Fishing", "nobody", "Other")))
    test.assertEqual(nil, next(database.lists))
end)

test.test("a list in no known category is Uncategorized", function()
    local library, database = newLibrary()

    local id = library:CreateList("Odds and ends", "aria", "Not a category")

    test.assertEqual(nil, database.lists[id].category)
    test.assertEqual("Uncategorized", library:CategoryOf(database.lists[id]))
end)

test.test("link is a link, not a copy, and linking twice changes nothing", function()
    local library, database = newLibrary({ "aria", "bryn" })
    local id = library:CreateList("Molten Core", "aria", "Raid")

    test.assertTrue(library:Link("bryn", id))
    test.assertTrue(library:Link("bryn", id))

    test.assertTrue(library:IsLinked("bryn", id))
    test.assertEqual(1, #library:Linked("bryn"))
    test.assertEqual(library:Linked("aria")[1].list, library:Linked("bryn")[1].list, "both see the same list")
    table.insert(database.lists[id].items, { itemID = 100, mode = "carry", count = 5 })
    test.assertEqual(1, #library:Linked("bryn")[1].list.items)
end)

test.test("link refuses an unknown list or character", function()
    local library = newLibrary()
    local id = library:CreateList("Molten Core", "aria", "Raid")

    test.assertEqual("unknown list", select(2, library:Link("aria", "list99")))
    test.assertEqual("unknown character", select(2, library:Link("nobody", id)))
end)

test.test("setActive needs a link, and each character has its own state", function()
    local library = newLibrary({ "aria", "bryn" })
    local id = library:CreateList("Molten Core", "aria", "Raid")

    test.assertEqual("not linked", select(2, library:SetActive("bryn", id, true)))
    test.assertTrue(library:SetActive("aria", id, true))
    library:Link("bryn", id)

    test.assertTrue(library:IsActive("aria", id))
    test.assertFalse(library:IsActive("bryn", id), "switching on for one character leaves the other off")
    test.assertTrue(library:SetActive("aria", id, false))
    test.assertFalse(library:IsActive("aria", id))
end)

test.test("the active state is saved with the character and stays until switched off", function()
    local library, database = newLibrary()
    local id = library:CreateList("Healer", "aria", "Role")
    library:SetActive("aria", id, true)

    local reloaded = addon.Library.Create(addon.Persistence.Repair(database))

    test.assertTrue(reloaded:IsActive("aria", id))
    test.assertEqual(id, reloaded:Active("aria")[1].id)
end)

test.test("linked lists sort by name, and Active holds only the ones on", function()
    local library = newLibrary()
    local tank = library:CreateList("tank", "aria", "Role")
    local healer = library:CreateList("Healer", "aria", "Role")
    library:CreateList("Fishing", "aria", "Professions")
    library:SetActive("aria", tank, true)
    library:SetActive("aria", healer, true)

    local linked = library:Linked("aria")
    test.assertEqual("Fishing,Healer,tank", linked[1].list.name .. "," .. linked[2].list.name .. "," .. linked[3].list.name)
    local active = library:Active("aria")
    test.assertEqual(2, #active)
    test.assertEqual("Healer", active[1].list.name)
end)

test.test("groups follow the category order, skip empty ones, and put Uncategorized last", function()
    local library, database = newLibrary()
    library:CreateList("Molten Core", "aria", "Raid")
    local healer = library:CreateList("Healer", "aria", "Role")
    library:CreateList("Odds", "aria", nil)
    library:CreateList("Fishing", "aria", "Professions")
    library:SetActive("aria", healer, true)
    database.lists[library:CreateList("Gone", "aria", "Other")].category = "Deleted category"

    local groups = library:Groups("aria")

    local names = {}
    local index
    for index = 1, #groups do
        table.insert(names, groups[index].name)
    end
    test.assertEqual("Role,Raid,Professions,Uncategorized", table.concat(names, ","))
    test.assertEqual("Healer", groups[1].lists[1].list.name)
    test.assertTrue(groups[1].lists[1].active)
    test.assertFalse(groups[2].lists[1].active)
    test.assertEqual(2, #groups[4].lists, "an unknown category counts as Uncategorized")
end)

test.test("persistence keeps a list's category name and drops a damaged one", function()
    local database = addon.Persistence.NewDatabase()
    database.lists = {
        list1 = { name = "Healer", category = "Role", items = {} },
        list2 = { name = "Odd", category = 7, items = {} },
        list3 = { name = "Blank", category = "", items = {} },
    }

    addon.Persistence.Repair(database)

    test.assertEqual("Role", database.lists.list1.category)
    test.assertEqual(nil, database.lists.list2.category)
    test.assertEqual(nil, database.lists.list3.category)
end)
