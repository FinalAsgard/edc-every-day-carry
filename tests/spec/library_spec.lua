local test = require("tests.test_helper")

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Library.lua")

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

    local id = library:CreateList("  Healing a dungeon ", "aria", "cat1")

    test.assertEqual("string", type(id))
    local list = database.lists[id]
    test.assertEqual("Healing a dungeon", list.name, "the name is trimmed")
    test.assertEqual("cat1", list.categoryId)
    test.assertEqual(0, #list.items)
    test.assertTrue(library:IsLinked("aria", id))
    test.assertFalse(library:IsLinked("bryn", id), "other characters aren't linked")
    test.assertFalse(library:IsActive("aria", id), "a new list starts off")
end)

test.test("list ids are stable and never names", function()
    local library, database = newLibrary()

    local first = library:CreateList("Raid", "aria", "cat3")
    local second = library:CreateList("Raid", "aria", "cat3")

    test.assertTrue(first ~= second, "two lists may share a name")
    test.assertTrue(first ~= "Raid" and second ~= "Raid")
    database.lists[first].name = "Molten Core"
    test.assertTrue(library:IsLinked("aria", first), "renaming keeps the id")
end)

test.test("create refuses an empty name or an unknown character", function()
    local library, database = newLibrary()

    test.assertEqual("empty name", select(2, library:CreateList("   ", "aria", "cat1")))
    test.assertEqual("empty name", select(2, library:CreateList(nil, "aria", "cat1")))
    test.assertEqual("unknown character", select(2, library:CreateList("Fishing", "nobody", "cat5")))
    test.assertEqual(nil, next(database.lists))
end)

test.test("a list in no known category is Uncategorized", function()
    local library, database = newLibrary()

    local id = library:CreateList("Odds and ends", "aria", "Not a category")

    test.assertEqual(nil, database.lists[id].categoryId)
    test.assertEqual("Uncategorized", select(2, library:CategoryOf(database.lists[id])))
    test.assertEqual(addon.Library.UNCATEGORIZED_ID, (library:CategoryOf(database.lists[id])))
end)

test.test("link is a link, not a copy, and linking twice changes nothing", function()
    local library, database = newLibrary({ "aria", "bryn" })
    local id = library:CreateList("Molten Core", "aria", "cat3")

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
    local id = library:CreateList("Molten Core", "aria", "cat3")

    test.assertEqual("unknown list", select(2, library:Link("aria", "list99")))
    test.assertEqual("unknown character", select(2, library:Link("nobody", id)))
end)

test.test("checking a list needs a link, and each character has its own profiles", function()
    local library = newLibrary({ "aria", "bryn" })
    local id = library:CreateList("Molten Core", "aria", "cat3")

    test.assertEqual("not linked", select(2, addon.Profiles.SetChecked(library:Character("bryn"), "custom", id, true)))
    test.assertTrue(addon.Profiles.SetChecked(library:Character("aria"), "custom", id, true))
    library:Link("bryn", id)

    test.assertTrue(library:IsActive("aria", id))
    test.assertFalse(library:IsActive("bryn", id), "switching on for one character leaves the other off")
    test.assertTrue(addon.Profiles.SetChecked(library:Character("aria"), "custom", id, false))
    test.assertFalse(library:IsActive("aria", id))
end)

test.test("a checked list is saved with the character and stays on until unchecked", function()
    local library, database = newLibrary()
    local id = library:CreateList("Healer", "aria", "cat1")
    addon.Profiles.SetChecked(library:Character("aria"), "custom", id, true)

    local reloaded = addon.Library.Create(addon.Persistence.Repair(database))

    test.assertTrue(reloaded:IsActive("aria", id))
    test.assertEqual(id, reloaded:Active("aria")[1].id)
end)

test.test("linked lists sort by name, and Active holds only the ones on", function()
    local library = newLibrary()
    local tank = library:CreateList("tank", "aria", "cat1")
    local healer = library:CreateList("Healer", "aria", "cat1")
    library:CreateList("Fishing", "aria", "cat4")
    addon.Profiles.SetChecked(library:Character("aria"), "custom", tank, true)
    addon.Profiles.SetChecked(library:Character("aria"), "custom", healer, true)

    local linked = library:Linked("aria")
    test.assertEqual("Fishing,Healer,tank", linked[1].list.name .. "," .. linked[2].list.name .. "," .. linked[3].list.name)
    local active = library:Active("aria")
    test.assertEqual(2, #active)
    test.assertEqual("Healer", active[1].list.name)
end)

test.test("groups follow the category order, skip empty ones, and put Uncategorized last", function()
    local library, database = newLibrary()
    library:CreateList("Molten Core", "aria", "cat3")
    local healer = library:CreateList("Healer", "aria", "cat1")
    library:CreateList("Odds", "aria", nil)
    library:CreateList("Fishing", "aria", "cat4")
    addon.Profiles.SetChecked(library:Character("aria"), "custom", healer, true)
    database.lists[library:CreateList("Gone", "aria", "cat5")].categoryId = "cat99"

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

test.test("persistence keeps a list's category id and drops a damaged one", function()
    local database = addon.Persistence.NewDatabase()
    database.lists = {
        list1 = { name = "Healer", categoryId = "cat1", items = {} },
        list2 = { name = "Odd", categoryId = 7, items = {} },
        list3 = { name = "Blank", categoryId = "", items = {} },
    }

    addon.Persistence.Repair(database)

    test.assertEqual("cat1", database.lists.list1.categoryId)
    test.assertEqual(nil, database.lists.list2.categoryId)
    test.assertEqual(nil, database.lists.list3.categoryId)
end)

test.test("renaming a category renames it for every list, which keep its id", function()
    local library, database = newLibrary()
    local healer = library:CreateList("Healer", "aria", "cat1")
    local tank = library:CreateList("Tank", "aria", "cat1")

    database.categories[1].name = "Roles"

    test.assertEqual("Roles", select(2, library:CategoryOf(database.lists[healer])))
    test.assertEqual("Roles", select(2, library:CategoryOf(database.lists[tank])))
    test.assertEqual("Roles", library:Groups("aria")[1].name)
    test.assertEqual("cat1", library:Groups("aria")[1].id)
end)

test.test("usedBy names every character that links a list, by name", function()
    local library, database = newLibrary({ "aria", "bryn", "cole" })
    database.characters.aria.displayName = "Torvald Ashgrove"
    database.characters.bryn.displayName = "Brin Hollowmere"
    local id = library:CreateList("Molten Core", "aria", "cat3")
    library:Link("bryn", id)
    library:Link("bryn", id)

    test.assertEqual("Brin Hollowmere,Torvald Ashgrove", table.concat(library:UsedBy(id), ","))
    local unused = library:CreateList("Fishing", "aria", "cat4")
    database.characters.aria.linkedLists[unused] = nil
    test.assertEqual(0, #library:UsedBy(unused), "a list nobody links is kept, used by no one")
    test.assertTrue(database.lists[unused] ~= nil)
end)

test.test("All lists every library list by name, filtered by category", function()
    local library, database = newLibrary({ "aria", "bryn" })
    library:CreateList("Molten Core", "aria", "cat3")
    library:CreateList("blackrock Depths", "bryn", "cat2")
    library:CreateList("Ahn'Qiraj", "bryn", "cat3")
    library:CreateList("Odds", "aria", nil)

    local all = library:All()
    test.assertEqual(4, #all)
    test.assertEqual("Ahn'Qiraj,blackrock Depths,Molten Core,Odds",
        all[1].list.name .. "," .. all[2].list.name .. "," .. all[3].list.name .. "," .. all[4].list.name)
    test.assertEqual(2, #library:All("cat3"))
    test.assertEqual("Odds", library:All(addon.Library.UNCATEGORIZED_ID)[1].list.name)
    local function filterNames()
        local names = {}
        local index
        for index, filter in ipairs(library:Filters()) do
            names[index] = filter.name
        end
        return table.concat(names, ",")
    end
    test.assertEqual("Role,Dungeon,Raid,Professions,Other,Uncategorized", filterNames())
    test.assertEqual("cat1", library:Filters()[1].id)
    database.lists[all[4].id].categoryId = "cat5"
    test.assertEqual("Role,Dungeon,Raid,Professions,Other", filterNames(),
        "Uncategorized is a filter only while a list is in it")
end)

test.test("two lists may share a name and are told apart by their users", function()
    local library, database = newLibrary({ "aria", "bryn" })
    database.characters.aria.displayName = "Aria"
    database.characters.bryn.displayName = "Bryn"
    local first = library:CreateList("Raid night", "aria", "cat3")
    local second = library:CreateList("Raid night", "bryn", "cat3")

    test.assertTrue(first ~= second)
    test.assertEqual("Aria", table.concat(library:UsedBy(first), ","))
    test.assertEqual("Bryn", table.concat(library:UsedBy(second), ","))
end)

test.test("make a copy copies items, counts and flags only, never sources or dispositions", function()
    local library, database = newLibrary({ "aria", "bryn" })
    local original = library:CreateList("Molten Core", "bryn", "cat3")
    table.insert(database.lists[original].items, { itemID = 100, mode = "carry", count = 5, allowExtras = true,
        anyRank = true, source = "craft", sourceCharacter = "bryn", action = "mail", actionCharacter = "aria",
        note = "stray" })
    database.characters.bryn.sources = { [100] = { kind = "ah" } }

    local copy = library:CopyList(original, "aria")
    local row = database.lists[copy].items[1]
    test.assertEqual(100, row.itemID)
    test.assertEqual("carry", row.mode)
    test.assertEqual(5, row.count)
    test.assertTrue(row.allowExtras)
    test.assertTrue(row.anyRank)
    test.assertEqual(nil, row.source)
    test.assertEqual(nil, row.action)
    test.assertEqual(nil, row.note, "nothing else is copied")
    test.assertEqual(nil, database.characters.aria.sources[100], "Aria's sources are untouched")
    test.assertEqual("ah", database.characters.bryn.sources[100].kind)
    row.count = 9
    test.assertEqual(5, database.lists[original].items[1].count, "the copy is its own")
end)

test.test("usedBy can leave out one character, to name the others sharing a list", function()
    local library, database = newLibrary({ "aria", "bryn" })
    database.characters.bryn.displayName = "Brin Hollowmere"
    local id = library:CreateList("Molten Core", "aria", "cat3")
    library:Link("bryn", id)

    test.assertEqual("Brin Hollowmere", table.concat(library:UsedBy(id, "aria"), ","))
    test.assertEqual("aria", table.concat(library:UsedBy(id, "bryn"), ","), "only Aria besides Bryn")
end)

test.test("make a copy: same name, category and items, linked here only, never shared", function()
    local library, database = newLibrary({ "aria", "bryn" })
    local original = library:CreateList("Molten Core", "bryn", "cat3")
    table.insert(database.lists[original].items, { itemID = 100, mode = "carry", count = 5, allowExtras = true })

    local copy = library:CopyList(original, "aria")

    test.assertTrue(copy ~= original)
    local list = database.lists[copy]
    test.assertEqual("Molten Core", list.name)
    test.assertEqual("cat3", list.categoryId)
    test.assertEqual(5, list.items[1].count)
    test.assertTrue(list.items[1].allowExtras)
    test.assertTrue(library:IsLinked("aria", copy))
    test.assertFalse(library:IsLinked("aria", original), "the original isn't linked")
    test.assertFalse(library:IsLinked("bryn", copy))
    list.items[1].count = 9
    test.assertEqual(5, database.lists[original].items[1].count, "editing the copy leaves the original alone")
    test.assertEqual("Molten Core (copy)", database.lists[library:CopyList(original, "aria")].name,
        "a second copy gets a different name here")
    test.assertEqual("unknown list", select(2, library:CopyList("list99", "aria")))
    test.assertEqual("unknown character", select(2, library:CopyList(original, "nobody")))
end)

test.test("unlink stops one character using a list, clears its state, and leaves others alone", function()
    local library, database = newLibrary({ "aria", "bryn" })
    local id = library:CreateList("Molten Core", "aria", "cat3")
    library:Link("bryn", id)
    addon.Profiles.SetChecked(library:Character("aria"), "custom", id, true)
    addon.Profiles.SetChecked(library:Character("bryn"), "custom", id, true)

    test.assertTrue(library:Unlink("aria", id))

    test.assertFalse(library:IsLinked("aria", id))
    test.assertEqual(nil, database.characters.aria.profiles[1].lists[id])
    test.assertTrue(library:IsActive("bryn", id), "the other character keeps it, on")
    test.assertEqual("not linked", select(2, library:Unlink("aria", id)))
    library:Unlink("bryn", id)
    test.assertTrue(database.lists[id] ~= nil, "a list nobody uses is kept")
end)

test.test("delete removes a list everywhere and returns who used it", function()
    local library, database = newLibrary({ "aria", "bryn" })
    database.characters.aria.displayName = "Aria"
    database.characters.bryn.displayName = "Bryn"
    local id = library:CreateList("Molten Core", "aria", "cat3")
    library:Link("bryn", id)
    addon.Profiles.SetChecked(library:Character("bryn"), "custom", id, true)

    local users = library:DeleteList(id)

    test.assertEqual("Aria,Bryn", table.concat(users, ","))
    test.assertEqual(nil, database.lists[id])
    test.assertEqual(nil, database.characters.aria.linkedLists[id])
    test.assertEqual(nil, database.characters.bryn.linkedLists[id])
    test.assertEqual(nil, database.characters.bryn.profiles[1].lists[id])
    test.assertEqual("unknown list", select(2, library:DeleteList(id)))
end)

test.test("rename keeps the id and shows the new name on every character", function()
    local library, database = newLibrary({ "aria", "bryn" })
    local id = library:CreateList("Molten Core", "aria", "cat3")
    library:Link("bryn", id)

    test.assertTrue(library:RenameList(id, "  MC farm  "))

    test.assertEqual("MC farm", database.lists[id].name)
    test.assertEqual("MC farm", library:Linked("bryn")[1].list.name)
    test.assertEqual(id, library:Linked("bryn")[1].id)
    test.assertEqual("empty name", select(2, library:RenameList(id, "   ")))
    test.assertEqual("MC farm", database.lists[id].name)
    test.assertEqual("unknown list", select(2, library:RenameList("list99", "X")))
end)

test.test("change category applies everywhere; Uncategorized clears it", function()
    local library, database = newLibrary({ "aria", "bryn" })
    local id = library:CreateList("Molten Core", "aria", "cat3")
    library:Link("bryn", id)

    test.assertTrue(library:SetCategory(id, "cat2"))
    test.assertEqual("Dungeon", library:Groups("bryn")[1].name)
    test.assertTrue(library:SetCategory(id, addon.Library.UNCATEGORIZED_ID))
    test.assertEqual(nil, database.lists[id].categoryId)
    test.assertEqual("unknown category", select(2, library:SetCategory(id, "cat99")))
    test.assertEqual("unknown list", select(2, library:SetCategory("list99", "cat1")))
end)

test.test("a list nobody uses is kept, shown as not used, and can be used again", function()
    local library, database = newLibrary({ "aria" })
    local id = library:CreateList("Molten Core", "aria", "cat3")
    library:Unlink("aria", id)

    test.assertEqual(0, #library:UsedBy(id))
    test.assertEqual("Molten Core", library:All()[1].list.name)
    test.assertTrue(library:Link("aria", id))
    test.assertTrue(library:IsLinked("aria", id))
end)

test.test("forget character removes its data and its used-by entries, never the current one", function()
    local library, database = newLibrary({ "aria", "bryn" })
    database.characters.aria.displayName = "Aria"
    database.characters.bryn.displayName = "Bryn"
    local id = library:CreateList("Molten Core", "aria", "cat3")
    library:Link("bryn", id)

    database.characters.aria.requests = { bryn = { [5] = { count = 2, kind = "from", storage = 0, at = 1 } } }
    test.assertEqual("Aria,Bryn", table.concat(library:UsedBy(id), ","))
    test.assertEqual("current character", select(2, library:ForgetCharacter("aria", "aria")))
    test.assertTrue(library:ForgetCharacter("bryn", "aria"))

    test.assertEqual(nil, database.characters.bryn)
    test.assertEqual(nil, database.characters.aria.requests.bryn, "requests naming it go too")
    test.assertEqual("Aria", table.concat(library:UsedBy(id), ","))
    test.assertTrue(database.lists[id] ~= nil, "its lists stay")
    test.assertEqual("unknown character", select(2, library:ForgetCharacter("bryn", "aria")))
    test.assertEqual(1, #library:Characters())
end)

local function categoryNames(library)
    local names = {}
    local index
    for index = 1, #library:Categories() do
        names[index] = library:Categories()[index].name
    end
    return table.concat(names, ",")
end

test.test("a fresh install has the five default categories, in order", function()
    local library = newLibrary()
    test.assertEqual("Role,Dungeon,Raid,Professions,Other", categoryNames(library))
end)

test.test("add puts a category at the end; names are unique ignoring case and end spaces", function()
    local library = newLibrary()

    local id = library:AddCategory("  PvP  ")

    test.assertEqual("Role,Dungeon,Raid,Professions,Other,PvP", categoryNames(library))
    test.assertEqual("PvP", library:Category(id).name)
    test.assertEqual("taken", select(2, library:AddCategory("pvp ")))
    test.assertEqual("taken", select(2, library:AddCategory(" RAID")))
    test.assertEqual("taken", select(2, library:AddCategory("uncategorized")), "Uncategorized is reserved")
    test.assertEqual("empty name", select(2, library:AddCategory("   ")))
    test.assertEqual("too long", select(2, library:AddCategory(string.rep("x", 25))))
    test.assertEqual(6, #library:Categories())
end)

test.test("rename keeps the id, so every list shows the new name; a clash is refused", function()
    local library, database = newLibrary({ "aria", "bryn" })
    local id = library:CreateList("Molten Core", "aria", "cat3")
    library:Link("bryn", id)

    test.assertTrue(library:RenameCategory("cat3", "Raids"))

    test.assertEqual("Raids", library:Groups("bryn")[1].name)
    test.assertEqual("cat3", database.lists[id].categoryId)
    test.assertTrue(library:RenameCategory("cat3", "RAIDS"), "its own name in another case is fine")
    test.assertEqual("taken", select(2, library:RenameCategory("cat3", "dungeon")))
    test.assertEqual("unknown category", select(2, library:RenameCategory("cat99", "X")))
end)

test.test("delete moves a category's lists to Uncategorized, last, on every character", function()
    local library, database = newLibrary({ "aria", "bryn" })
    local raid = library:CreateList("Molten Core", "aria", "cat3")
    library:CreateList("Healer", "aria", "cat1")
    library:Link("bryn", raid)

    test.assertEqual(1, library:CategoryCount("cat3"))
    test.assertEqual(1, library:DeleteCategory("cat3"))

    test.assertEqual("Role,Dungeon,Professions,Other", categoryNames(library))
    test.assertEqual(nil, database.lists[raid].categoryId)
    local groups = library:Groups("aria")
    test.assertEqual("Uncategorized", groups[#groups].name, "Uncategorized comes last")
    test.assertEqual("Uncategorized", library:Groups("bryn")[1].name)
    local filters = library:Filters()
    test.assertEqual("Uncategorized", filters[#filters].name)
    test.assertEqual(0, library:DeleteCategory("cat2"), "an empty one moves nothing")
    test.assertEqual("unknown category", select(2, library:DeleteCategory("cat3")))
end)

test.test("Uncategorized shows only while it holds lists", function()
    local library = newLibrary()
    local id = library:CreateList("Odds", "aria", "cat5")
    library:DeleteCategory("cat5")
    local filters = library:Filters()
    test.assertEqual("Uncategorized", filters[#filters].name)

    library:SetCategory(id, "cat1")

    filters = library:Filters()
    test.assertTrue(filters[#filters].name ~= "Uncategorized")
    test.assertEqual("Role", library:Groups("aria")[1].name)
    test.assertEqual(1, #library:Groups("aria"))
end)

test.test("the Universal list lives apart from the library: never listed, linked or deleted", function()
    local library, database = newLibrary({ "aria" })
    table.insert(database.universalList, { itemID = 5, mode = "carry", count = 1, allowExtras = false, anyRank = false })

    test.assertEqual(0, #library:All(), "the library browser doesn't show it")
    test.assertEqual(0, #library:Groups("aria"), "My lists doesn't show it")
    test.assertEqual(nil, library:Get("universalList"))
    test.assertEqual(nil, (library:Link("aria", "universalList")))
    test.assertEqual(nil, (library:DeleteList("universalList")))
    test.assertEqual(1, #database.universalList)
end)

-- "id>parent:name" (or "id:name" at the top) for the tree order.
local function treeText(library)
    local parts = {}
    local ordered = library:CategoryTree()
    local index
    for index = 1, #ordered do
        parts[index] = string.rep("-", ordered[index].depth) .. ordered[index].label
    end
    return table.concat(parts, ",")
end

test.test("subcategories sit one level under a category, in tree order", function()
    local library = newLibrary()
    local smithing = library:AddSubcategory("cat4", "Blacksmithing")
    local mining = library:AddSubcategory("cat4", " Mining ")
    library:AddSubcategory("cat1", "Healer")

    test.assertEqual("cat4", library:Category(smithing).parentId)
    test.assertEqual("Mining", library:Category(mining).name)
    test.assertEqual("Role,-Role › Healer,Dungeon,Raid,Professions,-Professions › Blacksmithing,"
        .. "-Professions › Mining,Other", treeText(library))
    test.assertEqual("Professions › Blacksmithing", library:CategoryLabel(smithing))
end)

test.test("a subcategory can't have subcategories, and needs a real parent", function()
    local library = newLibrary()
    local smithing = library:AddSubcategory("cat4", "Blacksmithing")

    test.assertEqual("too deep", select(2, library:AddSubcategory(smithing, "Weapons")))
    test.assertEqual("unknown category", select(2, library:AddSubcategory("nope", "Weapons")))
end)

test.test("subcategory names are unique within their parent only", function()
    local library = newLibrary()
    local gear = library:AddSubcategory("cat4", "Gear")

    test.assertEqual("taken", select(2, library:AddSubcategory("cat4", "gear ")))
    test.assertTrue(library:AddSubcategory("cat3", "Gear") ~= nil, "another parent may use it")
    test.assertTrue(library:AddSubcategory("cat4", "Raid") ~= nil, "a top-level name is fine under a parent")
    test.assertTrue(library:AddSubcategory("cat4", "Uncategorized") ~= nil)
    test.assertTrue(library:AddCategory("Gear") ~= nil, "and a sub's name is fine at the top")
    local other = library:AddSubcategory("cat4", "Tools")
    test.assertEqual("taken", select(2, library:RenameCategory(other, "GEAR")))
    test.assertTrue(library:RenameCategory(gear, "Kit"))
    test.assertEqual("Professions › Kit", library:CategoryLabel(gear))
end)

test.test("deleting a subcategory moves its lists up to the parent", function()
    local library, database = newLibrary()
    local smithing = library:AddSubcategory("cat4", "Blacksmithing")
    local id = library:CreateList("Forge Work", "aria", smithing)

    test.assertEqual(1, library:CategoryCount("cat4"), "a category counts its subcategories' lists")
    test.assertEqual(1, library:DeleteCategory(smithing))
    test.assertEqual("cat4", database.lists[id].categoryId)
    test.assertEqual(nil, library:Category(smithing))
end)

test.test("deleting a top-level category takes its subcategories, and all their lists go to Uncategorized", function()
    local library, database = newLibrary()
    local smithing = library:AddSubcategory("cat4", "Blacksmithing")
    local own = library:CreateList("Daily Carry", "aria", "cat4")
    local sub = library:CreateList("Forge Work", "aria", smithing)
    local other = library:CreateList("Molten Core", "aria", "cat3")

    test.assertEqual(2, library:DeleteCategory("cat4"))
    test.assertEqual(nil, database.lists[own].categoryId)
    test.assertEqual(nil, database.lists[sub].categoryId)
    test.assertEqual("cat3", database.lists[other].categoryId)
    test.assertEqual(nil, library:Category(smithing))
    test.assertEqual("Role,Dungeon,Raid,Other", treeText(library))
end)

test.test("Tree gives category › subcategory › lists, with Uncategorized last", function()
    local library = newLibrary({ "aria", "bryn" })
    local smithing = library:AddSubcategory("cat4", "Blacksmithing")
    library:CreateList("Forge Work", "aria", smithing)
    library:CreateList("Anvil", "aria", smithing)
    library:CreateList("Daily Carry", "aria", "cat4")
    library:CreateList("Loose", "aria", nil)
    library:CreateList("Bryn's", "bryn", "cat1")

    local tree = library:Tree("aria")
    test.assertEqual(6, #tree, "every category, then Uncategorized")
    test.assertEqual("Professions", tree[4].name)
    test.assertEqual("Daily Carry", tree[4].lists[1].list.name)
    test.assertEqual("Blacksmithing", tree[4].children[1].name)
    test.assertEqual("Professions › Blacksmithing", tree[4].children[1].label)
    test.assertEqual("Anvil", tree[4].children[1].lists[1].list.name, "lists by name")
    test.assertEqual("Forge Work", tree[4].children[1].lists[2].list.name)
    test.assertEqual(0, #tree[1].lists, "Bryn's list isn't Aria's")
    test.assertEqual("Uncategorized", tree[6].name)

    test.assertEqual(1, #library:Tree()[1].lists, "without a character, every list")
end)

test.test("Groups show a category, then its subcategories, leaving out empty ones", function()
    local library = newLibrary()
    local smithing = library:AddSubcategory("cat4", "Blacksmithing")
    library:AddSubcategory("cat4", "Mining")
    library:CreateList("Forge Work", "aria", smithing)

    local groups = library:Groups("aria")
    test.assertEqual(2, #groups)
    test.assertEqual("Professions", groups[1].name)
    test.assertEqual(0, groups[1].depth)
    test.assertEqual(0, #groups[1].lists, "the parent heads its subcategory even with no lists of its own")
    test.assertEqual("Blacksmithing", groups[2].name)
    test.assertEqual(1, groups[2].depth)
    test.assertEqual("Forge Work", groups[2].lists[1].list.name)
end)

test.test("filtering the library by a category includes its subcategories' lists", function()
    local library = newLibrary()
    local smithing = library:AddSubcategory("cat4", "Blacksmithing")
    library:CreateList("Forge Work", "aria", smithing)
    library:CreateList("Daily Carry", "aria", "cat4")

    test.assertEqual(2, #library:All("cat4"))
    test.assertEqual(1, #library:All(smithing))
    local filters = library:Filters()
    test.assertEqual("Professions › Blacksmithing", filters[5].label)
    test.assertEqual(1, filters[5].depth)
    test.assertEqual("Professions › Blacksmithing", select(2, library:CategoryOf(library:All(smithing)[1].list)))
end)

test.test("deleting a list drops every character's ignores on it, so a reused id starts clean", function()
    local library, database = newLibrary({ "aria", "bryn" })
    local id = library:CreateList("Raid", "aria", "cat3")
    library:Link("bryn", id)
    addon.Ignores.Ignore(database.characters.aria, id, 100, 1)
    addon.Ignores.Ignore(database.characters.bryn, id, 200, 0)
    addon.Ignores.Ignore(database.characters.aria, "universal", 300, 0)

    library:DeleteList(id)

    test.assertEqual(nil, database.characters.aria.ignores[id])
    test.assertEqual(nil, database.characters.bryn.ignores[id])
    test.assertTrue(addon.Ignores.IsIgnored(database.characters.aria, "universal", 300), "others stay")
    local again = library:CreateList("Fishing", "aria", "cat4")
    test.assertEqual(id, again, "the id is reused")
    test.assertFalse(addon.Ignores.IsIgnored(database.characters.aria, again, 100))
end)

test.test("unlinking keeps the character's ignores on the list", function()
    local library, database = newLibrary()
    local id = library:CreateList("Raid", "aria", "cat3")
    addon.Ignores.Ignore(database.characters.aria, id, 100, 1)
    library:Unlink("aria", id)
    test.assertTrue(addon.Ignores.IsIgnored(database.characters.aria, id, 100))
end)
