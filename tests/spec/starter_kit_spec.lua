local test = require("tests.test_helper")

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Requirement.lua",
    "Core/Library.lua", "Core/ActiveRequirements.lua", "Core/StarterKit.lua", "Data/StarterKit_Forever.lua",
    "Data/StarterKit_Retail.lua")
local StarterKit, Profiles, Ignores = addon.StarterKit, addon.Profiles, addon.Ignores

local function carry(itemID, count, ignore)
    return { itemID = itemID, mode = "carry", count = count, ignore = ignore }
end

local function never(itemID)
    return { itemID = itemID, mode = "limit", count = 0 }
end

-- A small kit with every part.
local KIT = {
    universal = { carry(6948, 1, true), never(4470) },
    character = { carry(117, 5), carry(1251, 10, true) },
    lists = {
        { key = "junkCloth", name = "Cloth", category = "Junk", linkAll = true, items = { never(2589) } },
        { key = "cooking", name = "Cooking", category = "Professions", linkAll = true, items = { carry(2589, 1) } },
        { key = "mining", name = "Mining", category = "Professions", items = { carry(2901, 1) } },
        { key = "forge", name = "Forge Work", category = "Professions", subcategory = "Blacksmithing",
            items = { carry(5956, 1) } },
    },
    profiles = {
        { name = "Questing", lists = { "junkCloth" } },
        { name = "Crafting", lists = { "cooking" } },
    },
    selected = "Questing",
}

local function newDatabase()
    local database = addon.Persistence.NewDatabase()
    return database
end

local function addCharacter(database, key)
    database.characters[key] = addon.Persistence.NewCharacter(key)
    return database.characters[key]
end

local function names(character)
    local found = {}
    local index
    for index = 1, #character.profiles do
        found[index] = character.profiles[index].name
    end
    return table.concat(found, ",")
end

test.test("each client has its own kit", function()
    test.assertTrue(StarterKit.ForClient("forever") ~= nil)
    test.assertTrue(StarterKit.ForClient("retail") ~= nil)
    test.assertTrue(StarterKit.ForClient("forever") ~= StarterKit.ForClient("retail"))
    test.assertEqual(nil, StarterKit.ForClient("classic"))
end)

test.test("every kit's rows are well formed, and its profiles name lists it has", function()
    local clients = { "forever", "retail" }
    local index
    for index = 1, #clients do
        local kit = StarterKit.ForClient(clients[index])
        local rows = {}
        local function collect(list)
            local rowIndex
            for rowIndex = 1, #list do
                table.insert(rows, list[rowIndex])
            end
        end
        collect(kit.universal)
        collect(kit.character)
        local keys = {}
        local listIndex
        for listIndex = 1, #kit.lists do
            collect(kit.lists[listIndex].items)
            test.assertEqual(nil, keys[kit.lists[listIndex].key], "starter keys are unique")
            if kit.lists[listIndex].category == "Professions" then
                test.assertTrue(kit.lists[listIndex].subcategory ~= nil, "each profession has its own subcategory")
            end
            keys[kit.lists[listIndex].key] = true
        end
        local rowIndex
        for rowIndex = 1, #rows do
            local row = rows[rowIndex]
            test.assertTrue(type(row.itemID) == "number" and row.itemID > 0 and row.itemID == math.floor(row.itemID),
                clients[index] .. " item IDs are positive whole numbers")
            test.assertTrue(row.mode == "carry" or row.mode == "limit")
            test.assertTrue(not row.ignore or row.mode == "carry", "only Carry rows start ignored")
        end
        local profileIndex
        for profileIndex = 1, #kit.profiles do
            local lists = kit.profiles[profileIndex].lists
            local keyIndex
            for keyIndex = 1, #lists do
                test.assertTrue(keys[lists[keyIndex]], "profiles find their lists by starter key")
            end
        end
    end
end)

test.test("a brand-new character gets the whole kit and starts on Questing", function()
    local database = newDatabase()
    local aria = addCharacter(database, "aria")

    test.assertTrue(StarterKit.Apply(database, "aria", KIT, true))

    test.assertEqual(2, #database.universalList)
    test.assertEqual(0, database.universalList[2].count, "Never rows come along")
    test.assertEqual(2, #aria.characterList)
    test.assertEqual("Custom,Questing,Crafting", names(aria))
    test.assertEqual("Questing", Profiles.Selected(aria).name)
    local cloth = StarterKit.ListId(database, "junkCloth")
    local mining = StarterKit.ListId(database, "mining")
    test.assertTrue(aria.linkedLists[cloth], "Junk lists are linked")
    test.assertEqual(nil, aria.linkedLists[mining], "profession samples wait in the Library")
    test.assertTrue(database.lists[mining] ~= nil)
    test.assertTrue(Profiles.IsChecked(aria, Profiles.Get(aria, "profile1").id, cloth), "Questing checks Junk")
    test.assertEqual(nil, aria.notes, "no Universal note for a new character")
end)

test.test("starter Carry rows start ignored (unlocked) on the lists the kit gives; the rest don't", function()
    local database = newDatabase()
    local aria = addCharacter(database, "aria")
    StarterKit.Apply(database, "aria", KIT, true)
    local cooking = StarterKit.ListId(database, "cooking")

    test.assertTrue(Ignores.IsIgnored(aria, Ignores.UNIVERSAL, 6948))
    test.assertFalse(Ignores.IsIgnored(aria, Ignores.UNIVERSAL, 4470), "Never rows stay live")
    test.assertTrue(Ignores.IsIgnored(aria, Ignores.CHARACTER, 1251))
    test.assertFalse(Ignores.IsIgnored(aria, Ignores.CHARACTER, 117), "food and drink show right away")
    test.assertFalse(Ignores.IsIgnored(aria, cooking, 2589), "rows without `ignore` aren't")
    local ignored = Ignores.Ignored(aria)
    test.assertFalse(ignored[1].locked)

    Ignores.OnCarriedCounts(aria, { [6948] = 1 })
    test.assertFalse(Ignores.IsIgnored(aria, Ignores.UNIVERSAL, 6948), "picked up: it counts")
end)

test.test("categories and subcategories are found or made", function()
    local database = newDatabase()
    addCharacter(database, "aria")
    StarterKit.Apply(database, "aria", KIT, true)
    local library = addon.Library.Create(database)

    local forge = database.lists[StarterKit.ListId(database, "forge")]
    test.assertEqual("Professions › Blacksmithing", library:CategoryLabel(forge.categoryId))
    test.assertEqual("cat4", database.lists[StarterKit.ListId(database, "mining")].categoryId,
        "the default Professions is reused")
    local junk = database.lists[StarterKit.ListId(database, "junkCloth")].categoryId
    test.assertEqual("Junk", library:Category(junk).name)
end)

test.test("an existing character keeps its list and Custom, gets the examples, and a Universal note", function()
    local database = newDatabase()
    local bryn = addCharacter(database, "bryn")
    table.insert(bryn.characterList, { itemID = 42, mode = "carry", count = 1 })
    local library = addon.Library.Create(database)
    local raid = library:CreateList("Raid", "bryn")
    Profiles.SetChecked(bryn, "custom", raid, true)
    table.insert(database.universalList, { itemID = 6948, mode = "carry", count = 2 })

    StarterKit.Apply(database, "bryn", KIT, false)

    test.assertEqual(1, #bryn.characterList, "its own list is unchanged")
    test.assertEqual(42, bryn.characterList[1].itemID)
    test.assertEqual("custom", Profiles.Selected(bryn).id, "stays on Custom")
    test.assertTrue(Profiles.IsChecked(bryn, "custom", raid), "with its lists as they were")
    test.assertEqual("Custom,Questing,Crafting", names(bryn))
    test.assertEqual(2, #database.universalList, "a row already on Universal isn't added again")
    test.assertEqual(2, database.universalList[1].count)
    test.assertTrue(bryn.linkedLists[StarterKit.ListId(database, "junkCloth")])
    test.assertTrue(bryn.notes.universal)
end)

test.test("Junk lists are linked to every known character; applying twice changes nothing", function()
    local database = newDatabase()
    addCharacter(database, "aria")
    local cora = addCharacter(database, "cora")
    StarterKit.Apply(database, "aria", KIT, true)
    local cloth = StarterKit.ListId(database, "junkCloth")
    test.assertTrue(cora.linkedLists[cloth], "a character that hasn't logged in yet is linked too")

    local listCount, categoryCount = 0, #database.categories
    local _
    for _ in pairs(database.lists) do
        listCount = listCount + 1
    end
    test.assertFalse(StarterKit.Apply(database, "aria", KIT, true), "the character is already set up")
    StarterKit.ApplyAccount(database, KIT)
    local after = 0
    for _ in pairs(database.lists) do
        after = after + 1
    end
    test.assertEqual(listCount, after, "no duplicate lists")
    test.assertEqual(categoryCount, #database.categories, "no duplicate categories")
    test.assertEqual(2, #database.universalList)
    test.assertEqual(3, #database.characters.aria.profiles, "no duplicate profiles")

    StarterKit.Apply(database, "cora", KIT, false)
    test.assertEqual(3, #cora.profiles)
end)

test.test("Reset takes away what the kit set up, so the next Apply starts fresh", function()
    local database = newDatabase()
    local aria = addCharacter(database, "aria")
    local bryn = addCharacter(database, "bryn")
    local library = addon.Library.Create(database)
    local own = library:CreateList("Raid", "aria")
    StarterKit.Apply(database, "aria", KIT, true)
    StarterKit.Apply(database, "bryn", KIT, false)
    local oldCloth = StarterKit.ListId(database, "junkCloth")

    local preview = StarterKit.ResetPreview(database, KIT)
    test.assertEqual("Cloth,Cooking,Forge Work,Mining", table.concat(preview.lists, ","))
    test.assertEqual(4, preview.profiles)

    Ignores.Unignore(aria, Ignores.CHARACTER, 1251)
    StarterKit.Reset(database, KIT)
    test.assertEqual(nil, database.lists[oldCloth])
    test.assertEqual(nil, aria.linkedLists[oldCloth])
    test.assertTrue(database.lists[own] ~= nil, "the player's own lists stay")
    test.assertEqual("Custom", names(aria))
    test.assertEqual("custom", aria.selectedProfile)
    test.assertEqual(nil, aria.starterKit)
    test.assertEqual(nil, bryn.notes.universal)
    test.assertEqual(nil, database.starterKit)
    test.assertEqual(2, #aria.characterList, "the character's own list stays")

    local categories = #database.categories
    test.assertTrue(StarterKit.Apply(database, "aria", KIT, true))
    test.assertEqual(categories, #database.categories, "categories are reused, not doubled")
    test.assertEqual("Custom,Questing,Crafting", names(aria))
    test.assertEqual("Questing", Profiles.Selected(aria).name)
    test.assertEqual(2, #aria.characterList, "not filled twice")
    test.assertTrue(Ignores.IsIgnored(aria, Ignores.CHARACTER, 1251), "kept starter rows start ignored again")
    test.assertTrue(aria.linkedLists[StarterKit.ListId(database, "junkCloth")])
end)

test.test("a deleted starter list isn't made again, and profiles skip it", function()
    local database = newDatabase()
    addCharacter(database, "aria")
    StarterKit.ApplyAccount(database, KIT)
    addon.Library.Create(database):DeleteList(StarterKit.ListId(database, "cooking"))
    local dara = addCharacter(database, "dara")

    StarterKit.Apply(database, "dara", KIT, true)

    test.assertEqual(nil, StarterKit.ListId(database, "cooking"))
    test.assertEqual("Custom,Questing,Crafting", names(dara))
end)

test.test("a list that carries a Junk item, or a tool marked Never elsewhere, beats the Never", function()
    local database = newDatabase()
    local aria = addCharacter(database, "aria")
    StarterKit.Apply(database, "aria", StarterKit.ForClient("forever"), true)
    local library = addon.Library.Create(database)
    local daily = StarterKit.ListId(database, "blacksmithDaily")
    local forge = StarterKit.ListId(database, "blacksmithForge")
    library:Link("aria", daily)
    library:Link("aria", forge)
    local cooking = library:CreateList("Cooking", "aria")
    database.lists[cooking].items = { { itemID = 2677, mode = "carry", count = 5 } }
    local crafting = Profiles.Get(aria, "profile2").id
    Profiles.SetChecked(aria, crafting, daily, true)
    Profiles.SetChecked(aria, crafting, StarterKit.ListId(database, "junkRawFood"), true)
    Profiles.SetChecked(aria, crafting, cooking, true)
    Profiles.Select(aria, crafting)
    local options = { universal = database.universalList, character = aria.characterList, characterName = "Aria",
        library = library, characterKey = "aria", record = aria }

    local requirements = addon.ActiveRequirements.Build(options)
    test.assertEqual(0, requirements[5956].max, "Daily Carry leaves the hammer home")
    test.assertEqual(5, requirements[2677].min, "Cooking's Carry beats Raw Food's Never")
    test.assertEqual("Cooking", requirements[2677].minSource)

    Profiles.SetChecked(aria, crafting, forge, true)
    requirements = addon.ActiveRequirements.Build(options)
    test.assertEqual(1, requirements[5956].min, "Forge Work brings it back")
    test.assertEqual(1, requirements[5956].max)
end)
