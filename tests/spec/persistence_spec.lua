local test = require("tests.test_helper")

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua")
local Persistence = addon.Persistence

local function newClient(database)
    local client = { database = database, stores = 0 }
    function client:GetAccountDatabase()
        return self.database
    end
    function client:SetAccountDatabase(value)
        self.stores = self.stores + 1
        self.database = value
        return true
    end
    return client
end

local function initialize(database)
    local client = newClient(database)
    local store = Persistence.Create(client)
    local ready, reason = store:Initialize()
    return store, client, ready, reason
end

-- "id=name,..." for a database's categories.
local function categoryText(database)
    local parts = {}
    local index
    for index = 1, #database.categories do
        local category = database.categories[index]
        parts[index] = tostring(category.id) .. "=" .. tostring(category.name)
    end
    return table.concat(parts, ",")
end

local function assertDefaultShape(database)
    test.assertEqual(Persistence.SCHEMA_VERSION, database.schemaVersion)
    test.assertEqual("table", type(database.settings))
    test.assertEqual("table", type(database.lists))
    test.assertEqual("table", type(database.characters))
    test.assertEqual("table", type(database.exclusions))
    test.assertEqual("cat1=Role,cat2=Dungeon,cat3=Raid,cat4=Professions,cat5=Other", categoryText(database))
end

test.test("a fresh install creates the full default shape", function()
    local store, client, ready = initialize(nil)

    test.assertTrue(ready)
    test.assertEqual(1, client.stores)
    test.assertEqual(client.database, store:GetDatabase())
    assertDefaultShape(client.database)
end)

test.test("the default categories are a copy, not the shared defaults", function()
    local _, client = initialize(nil)
    table.insert(client.database.categories, { id = "cat6", name = "Mine" })
    client.database.categories[1].name = "Roles"
    test.assertEqual(5, #Persistence.DEFAULT_CATEGORIES)
    test.assertEqual("Role", Persistence.NewDatabase().categories[1].name)
end)

test.test("saved data that isn't a table is reset", function()
    local _, client, ready = initialize("garbage")

    test.assertTrue(ready)
    assertDefaultShape(client.database)
end)

test.test("valid saved data is kept as it is", function()
    local database = Persistence.NewDatabase()
    database.settings.windowScale = 1.2
    database.lists.healing = { name = "Healing", items = {
        { itemID = 5, mode = "carry", count = 20, allowExtras = true, anyRank = false },
    } }
    database.categories = { { id = "cat7", name = "Mine" } }
    database.futureField = "kept"

    local store, client, ready = initialize(database)

    test.assertTrue(ready)
    test.assertEqual(0, client.stores)
    test.assertEqual(database, store:GetDatabase())
    test.assertEqual(1.2, database.settings.windowScale)
    test.assertEqual("Healing", database.lists.healing.name)
    test.assertEqual(20, database.lists.healing.items[1].count)
    test.assertTrue(database.lists.healing.items[1].allowExtras)
    test.assertEqual("cat7=Mine", categoryText(database))
    test.assertEqual("kept", database.futureField)
end)

test.test("missing top-level fields are filled in one by one", function()
    local database = { lists = { kept = { name = "Kept", items = {} } } }

    local _, _, ready = initialize(database)

    test.assertTrue(ready)
    assertDefaultShape(database)
    test.assertEqual("Kept", database.lists.kept.name)
end)

test.test("top-level fields of the wrong type are reset", function()
    local database = {
        schemaVersion = "one",
        settings = 4,
        lists = "nope",
        characters = true,
        exclusions = "x",
        categories = 7,
    }

    local _, _, ready = initialize(database)

    test.assertTrue(ready)
    assertDefaultShape(database)
end)

test.test("damaged lists are repaired or dropped", function()
    local database = Persistence.NewDatabase()
    database.lists = {
        good = { name = "Good", items = {} },
        unnamed = { name = 12, items = "bad" },
        broken = "not a list",
        [3] = { name = "Numeric id" },
    }

    initialize(database)

    test.assertEqual("Good", database.lists.good.name)
    test.assertEqual("Untitled list", database.lists.unnamed.name)
    test.assertEqual(0, #database.lists.unnamed.items)
    test.assertEqual(nil, database.lists.broken)
    test.assertEqual(nil, database.lists[3])
end)

test.test("damaged item entries are repaired field by field", function()
    local items = Persistence.RepairItems({
        { itemID = 1, mode = "carry", count = 5, allowExtras = false, anyRank = true },
        { itemID = 2, mode = "hoard", count = -3, allowExtras = "yes" },
        { itemID = 3, mode = "limit", count = 2.7 },
        { itemID = 4, count = "lots" },
        { itemID = 0 },
        { itemID = "5" },
        "garbage",
        { itemID = 6, count = math.huge },
    })

    test.assertEqual(5, #items)
    test.assertEqual(1, items[1].itemID)
    test.assertTrue(items[1].anyRank)
    test.assertEqual(5, items[1].count)

    test.assertEqual(2, items[2].itemID)
    test.assertEqual("carry", items[2].mode)
    test.assertEqual(0, items[2].count)
    test.assertFalse(items[2].allowExtras)
    test.assertFalse(items[2].anyRank)

    test.assertEqual("limit", items[3].mode)
    test.assertEqual(2, items[3].count)

    test.assertEqual(4, items[4].itemID)
    test.assertEqual(1, items[4].count)

    test.assertEqual(6, items[5].itemID)
    test.assertEqual(1, items[5].count)
end)

test.test("rows keep what and how many only; route fields left on them go", function()
    local items = Persistence.RepairItems({
        { itemID = 1, mode = "carry", count = 5, allowExtras = false, anyRank = false },
        { itemID = 2, mode = "carry", count = 1, source = "craft", sourceCharacter = "thrall",
            sourceCharacterName = "Thrall", action = "mail", actionCharacter = "aria", actionCharacterName = "Aria" },
    })

    test.assertEqual(5, items[1].count)
    local field
    for _, field in ipairs(addon.CharacterRoutes.ROW_FIELDS) do
        test.assertEqual(nil, items[2][field], field)
    end
    test.assertEqual(2, items[2].itemID)
end)

test.test("every character has a bags snapshot table; a damaged one is reset", function()
    test.assertEqual("table", type(Persistence.NewCharacter("Aria").bags))
    local database = Persistence.NewDatabase()
    database.characters.aria = { displayName = "Aria", bags = "lots" }
    database.characters.bryn = { displayName = "Bryn", bags = { seenAt = 5, counts = { [1] = 2 } } }
    Persistence.Repair(database)
    test.assertEqual("table", type(database.characters.aria.bags))
    test.assertEqual(5, database.characters.bryn.bags.seenAt, "a good snapshot is kept")
end)

test.test("requests and incoming are repaired on load, and new characters start empty", function()
    local fresh = Persistence.NewCharacter("Aria")
    test.assertEqual(nil, next(fresh.requests))
    test.assertEqual(0, #fresh.incoming)
    local database = Persistence.NewDatabase()
    database.characters.aria = { displayName = "Aria", requests = "lots", incoming = 4 }
    database.characters.bryn = { displayName = "Bryn",
        requests = { aria = { [5] = { count = 3, kind = "from", at = 9 }, [6] = { count = -1, kind = "from", at = 9 } } },
        incoming = { { itemID = 5, count = 3, from = "aria", sentAt = 9 }, { itemID = 5, count = 0 } } }
    Persistence.Repair(database)
    test.assertEqual(nil, next(database.characters.aria.requests))
    test.assertEqual(0, #database.characters.aria.incoming)
    test.assertEqual(3, database.characters.bryn.requests.aria[5].count)
    test.assertEqual(0, database.characters.bryn.requests.aria[5].storage, "a missing storage part reads 0")
    test.assertEqual(nil, database.characters.bryn.requests.aria[6])
    test.assertEqual(1, #database.characters.bryn.incoming)
end)

test.test("every character has a saved recipe cache; damaged entries are repaired and it survives a rekey", function()
    test.assertEqual("table", type(Persistence.NewCharacter("Aria").recipes))
    local good = { recipeID = 11, minYield = 1, reagents = { { itemIDs = { 700 }, count = 2 } } }
    local database = Persistence.NewDatabase()
    database.characters.aria = { displayName = "Aria", recipes = "lots" }
    database.characters.bryn = { displayName = "Bryn", recipes = { ["185"] = { name = "Cooking", scannedAt = 9,
        recipes = { [500] = good, [501] = { recipeID = 12, minYield = 0, reagents = {} } } } } }
    Persistence.Repair(database)
    test.assertEqual("table", type(database.characters.aria.recipes))
    test.assertEqual(2, database.characters.bryn.recipes["185"].recipes[500].reagents[1].count, "good recipes are kept")
    test.assertEqual(nil, database.characters.bryn.recipes["185"].recipes[501], "bad ones are dropped")
    local store = Persistence.Create(newClient(database))
    test.assertTrue(store:Initialize())
    test.assertTrue(store:RekeyCharacter("bryn", "bryn box"))
    test.assertEqual(9, database.characters["bryn box"].recipes["185"].scannedAt, "the cache moves with the record")
end)

test.test("version 3 data gets an empty recipe cache per character", function()
    local database = Persistence.NewDatabase()
    database.schemaVersion = 3
    database.characters.aria = { displayName = "Aria" }
    local _, client = initialize(database)
    test.assertEqual("table", type(client.database.characters.aria.recipes))
    test.assertEqual(nil, next(client.database.characters.aria.recipes))
end)

test.test("item lists with holes keep their order", function()
    local items = Persistence.RepairItems({ [1] = { itemID = 10 }, [3] = { itemID = 30 }, [2] = "bad" })

    test.assertEqual(2, #items)
    test.assertEqual(10, items[1].itemID)
    test.assertEqual(30, items[2].itemID)
end)

test.test("damaged characters are repaired or dropped", function()
    local database = Persistence.NewDatabase()
    database.characters = {
        ["aria stormwind"] = {
            displayName = "Aria Stormwind",
            class = "MAGE",
            characterList = { { itemID = 7, count = 3 }, "junk" },
            linkedLists = { healing = true, bad = "yes", [4] = true },
            activeLists = "none",
            bank = 5,
            storage = { [100] = 20, [200] = "x" },
            lastSeen = 100,
        },
        ["thrall-area52"] = { displayName = 9, class = {}, lastSeen = "today" },
        broken = "not a character",
    }

    initialize(database)

    local aria = database.characters["aria stormwind"]
    test.assertEqual("Aria Stormwind", aria.displayName)
    test.assertEqual("MAGE", aria.class)
    test.assertEqual(1, #aria.characterList)
    test.assertEqual(7, aria.characterList[1].itemID)
    test.assertTrue(aria.linkedLists.healing)
    test.assertEqual(nil, aria.linkedLists.bad)
    test.assertEqual(nil, aria.linkedLists[4])
    test.assertEqual(nil, aria.activeLists, "the old on/off set goes")
    test.assertEqual("custom", aria.profiles[1].id, "a damaged character still gets Custom")
    test.assertEqual("custom", aria.selectedProfile)
    test.assertEqual("table", type(aria.bank))
    test.assertEqual(20, aria.storage[100])
    test.assertEqual(nil, aria.storage[200])
    test.assertEqual(100, aria.lastSeen)

    local thrall = database.characters["thrall-area52"]
    test.assertEqual("thrall-area52", thrall.displayName)
    test.assertEqual(nil, thrall.class)
    test.assertEqual(nil, thrall.lastSeen)
    test.assertEqual(0, #thrall.characterList)

    test.assertEqual(nil, database.characters.broken)
end)

test.test("damaged categories keep the usable ones in order, with distinct ids and names", function()
    local database = Persistence.NewDatabase()
    database.categories = {
        { id = "cat3", name = "Raid" },
        5,
        { id = "cat4", name = "" },
        { id = "cat9", name = "Raid" },
        { id = "cat3", name = "Fishing" },
        { name = "Herbs" },
        "Mining",
    }

    initialize(database)

    test.assertEqual("cat3=Raid,cat1=Fishing,cat2=Herbs,cat4=Mining", categoryText(database),
        "a duplicate or missing id gets a fresh one")
end)

test.test("categories after a hole are kept", function()
    local database = Persistence.NewDatabase()
    database.categories = { [1] = { id = "cat1", name = "Raid" }, [3] = { id = "cat2", name = "Fishing" } }

    initialize(database)

    test.assertEqual("cat1=Raid,cat2=Fishing", categoryText(database))
end)

test.test("version 1 data gets category ids, and lists move from names to ids", function()
    local database = {
        schemaVersion = 1,
        categories = { "Role", "Raid", "Raid", "Fishing" },
        lists = {
            list1 = { name = "Healer", category = "Role", items = {} },
            list2 = { name = "Molten Core", category = "Raid", items = {} },
            list3 = { name = "Odds", category = "Gone", items = {} },
            list4 = { name = "Plain", items = {} },
        },
    }

    local _, _, ready = initialize(database)

    test.assertTrue(ready)
    test.assertEqual(Persistence.SCHEMA_VERSION, database.schemaVersion)
    test.assertEqual("cat1=Role,cat2=Raid,cat3=Fishing", categoryText(database))
    test.assertEqual("cat1", database.lists.list1.categoryId)
    test.assertEqual("cat2", database.lists.list2.categoryId)
    test.assertEqual(nil, database.lists.list3.categoryId, "a name that was no category is Uncategorized")
    test.assertEqual(nil, database.lists.list4.categoryId)
    test.assertEqual(nil, database.lists.list1.category, "the old name field is gone")
end)

test.test("version 1 data with the default categories gets the default ids", function()
    local database = { schemaVersion = 1, categories = { "Role", "Dungeon", "Raid", "Professions", "Other" } }

    initialize(database)

    test.assertEqual("cat1=Role,cat2=Dungeon,cat3=Raid,cat4=Professions,cat5=Other", categoryText(database))
end)

test.test("a player's empty category list stays empty", function()
    local database = Persistence.NewDatabase()
    database.categories = {}

    initialize(database)

    test.assertEqual(0, #database.categories)
end)

test.test("saved data from a newer version is left unchanged", function()
    local database = { schemaVersion = Persistence.SCHEMA_VERSION + 1, lists = "future" }

    local store, client, ready, reason = initialize(database)

    test.assertFalse(ready)
    test.assertContains(reason, "newer version")
    test.assertEqual("future", database.lists)
    test.assertEqual(nil, store:GetDatabase())
    test.assertEqual(0, client.stores)
end)

test.test("migrations run in order from the saved version", function()
    local ran = {}
    local migrations = {
        [2] = function(database)
            table.insert(ran, 2)
            database.two = database.schemaVersion
        end,
        [3] = function()
            table.insert(ran, 3)
        end,
        [4] = function()
            table.insert(ran, 4)
        end,
    }

    local fromOne = { schemaVersion = 1 }
    test.assertTrue(Persistence.Migrate(fromOne, migrations, 4))
    test.assertEqual("2,3,4", table.concat(ran, ","))
    test.assertEqual(4, fromOne.schemaVersion)
    test.assertEqual(1, fromOne.two, "migration 2 sees the version before it")

    ran = {}
    local fromThree = { schemaVersion = 3 }
    test.assertTrue(Persistence.Migrate(fromThree, migrations, 4))
    test.assertEqual("4", table.concat(ran, ","))

    ran = {}
    local current = { schemaVersion = 4 }
    test.assertTrue(Persistence.Migrate(current, migrations, 4))
    test.assertEqual("", table.concat(ran, ","))
end)

test.test("data without a usable version migrates from the first version", function()
    local ran = {}
    local migrations = {
        [2] = function()
            table.insert(ran, 2)
        end,
    }
    local database = { schemaVersion = "garbage" }

    test.assertTrue(Persistence.Migrate(database, migrations, 2))
    test.assertEqual("2", table.concat(ran, ","))
    test.assertEqual(2, database.schemaVersion)
end)

test.test("a failing migration stops at the last good version", function()
    local migrations = {
        [2] = function() end,
        [3] = function()
            error("boom")
        end,
    }
    local database = { schemaVersion = 1 }

    local ok, reason = Persistence.Migrate(database, migrations, 3)

    test.assertFalse(ok)
    test.assertContains(reason, "version 3")
    test.assertEqual(2, database.schemaVersion)
end)

test.test("logging in creates a character record with empty lists", function()
    local store = initialize(nil)

    local character = store:RecordCharacter("aria stormwind", "Aria Stormwind", "MAGE", 1000)

    test.assertEqual(character, store:GetDatabase().characters["aria stormwind"])
    test.assertEqual("Aria Stormwind", character.displayName)
    test.assertEqual("MAGE", character.class)
    test.assertEqual(1000, character.lastSeen)
    test.assertEqual(0, #character.characterList)
    test.assertEqual(nil, next(character.linkedLists))
    test.assertEqual(1, #character.profiles, "Custom only")
    test.assertEqual("Custom", character.profiles[1].name)
    test.assertEqual("custom", character.selectedProfile)
    test.assertEqual(nil, next(character.profiles[1].lists))
end)

test.test("logging in again updates the record and keeps its lists", function()
    local store = initialize(nil)
    local character = store:RecordCharacter("aria stormwind", "Aria Stormwind", "MAGE", 1000)
    table.insert(character.characterList, { itemID = 1, mode = "carry", count = 1 })
    character.profiles[1].lists.healing = true

    store:RecordCharacter("aria stormwind", "Aria Stormwind", nil, 2000)

    test.assertEqual(2000, character.lastSeen)
    test.assertEqual("MAGE", character.class, "an unknown class keeps the saved one")
    test.assertEqual(1, #character.characterList)
    test.assertTrue(character.profiles[1].lists.healing)
end)

test.test("version 2 data: each base list becomes the character list, unchanged, and Universal is added", function()
    local aria = { { itemID = 7, mode = "carry", count = 3, allowExtras = true, anyRank = false },
        { itemID = 9, mode = "limit", count = 0, allowExtras = false, anyRank = false } }
    local database = {
        schemaVersion = 2,
        categories = { { id = "cat1", name = "Role" } },
        characters = {
            aria = { displayName = "Aria", baseList = aria, linkedLists = {}, activeLists = {} },
            bryn = { displayName = "Bryn", baseList = {} },
        },
    }

    local _, _, ready = initialize(database)

    test.assertTrue(ready)
    test.assertEqual(Persistence.SCHEMA_VERSION, database.schemaVersion)
    local moved = database.characters.aria.characterList
    test.assertEqual(2, #moved)
    test.assertEqual(7, moved[1].itemID)
    test.assertEqual(3, moved[1].count)
    test.assertTrue(moved[1].allowExtras)
    test.assertEqual("limit", moved[2].mode)
    test.assertEqual(nil, database.characters.aria.baseList)
    test.assertEqual(0, #database.characters.bryn.characterList)
    test.assertEqual("table", type(database.universalList))
    test.assertEqual(0, #database.universalList, "Universal starts empty")
end)

test.test("version 2 data: the lists switched on become Custom, selected, so nothing changes", function()
    local database = {
        schemaVersion = 2,
        lists = {
            tank = { name = "Tank", items = {} },
            heal = { name = "Heal", items = {} },
        },
        characters = {
            aria = { displayName = "Aria", baseList = {}, linkedLists = { tank = true, heal = true },
                activeLists = { tank = true } },
        },
    }

    local _, _, ready = initialize(database)

    test.assertTrue(ready)
    local aria = database.characters.aria
    test.assertEqual(nil, aria.activeLists)
    test.assertEqual(1, #aria.profiles)
    test.assertEqual("custom", aria.profiles[1].id)
    test.assertEqual("Custom", aria.profiles[1].name)
    test.assertEqual("custom", aria.selectedProfile)
    test.assertTrue(aria.profiles[1].lists.tank)
    test.assertEqual(nil, aria.profiles[1].lists.heal, "a list that was off stays off")
end)

test.test("damaged profiles are repaired: Custom always there, selection and checks kept sane", function()
    local database = Persistence.NewDatabase()
    database.lists = { tank = { name = "Tank", items = {} }, heal = { name = "Heal", items = {} } }
    database.characters = {
        aria = {
            displayName = "Aria",
            linkedLists = { tank = true, heal = true },
            profiles = {
                { id = "profile1", name = "Questing", lists = { tank = true, gone = true, heal = "yes" } },
                { id = "profile1", name = "Again", lists = {} },
                { id = "profile2", name = "questing", lists = {} },
                { id = "profile3", name = "", lists = {} },
                "junk",
                { id = "profile4", name = "Raid", lists = "none" },
            },
            selectedProfile = "profile9",
        },
        bryn = {
            displayName = "Bryn",
            linkedLists = {},
            profiles = { { id = "custom", name = "Renamed", lists = { tank = true } } },
            selectedProfile = "custom",
        },
    }

    initialize(database)

    local aria = database.characters.aria
    test.assertEqual(3, #aria.profiles, "Custom, Questing, Raid")
    test.assertEqual("custom", aria.profiles[1].id, "a missing Custom comes back first")
    test.assertEqual("Questing", aria.profiles[2].name)
    test.assertEqual("Raid", aria.profiles[3].name)
    test.assertTrue(aria.profiles[2].lists.tank)
    test.assertEqual(nil, aria.profiles[2].lists.gone, "a deleted list is dropped")
    test.assertEqual(nil, aria.profiles[2].lists.heal, "a damaged check is dropped")
    test.assertEqual("table", type(aria.profiles[3].lists))
    test.assertEqual("custom", aria.selectedProfile, "a missing selection falls back to Custom")

    local bryn = database.characters.bryn
    test.assertEqual("Custom", bryn.profiles[1].name, "Custom keeps its name")
    test.assertEqual(nil, bryn.profiles[1].lists.tank, "a list Bryn doesn't link is dropped")
end)

test.test("damaged ignores are repaired, and ignores for lists that are gone are dropped", function()
    local database = Persistence.NewDatabase()
    database.lists = { tank = { name = "Tank", items = {} } }
    database.characters = {
        aria = {
            displayName = "Aria",
            linkedLists = { tank = true },
            ignores = {
                universal = { [100] = { locked = true }, [200] = "yes", bad = { locked = true } },
                tank = { [300] = { locked = false } },
                recipes = { [600] = { locked = true } },
                gone = { [400] = { locked = false } },
                [5] = { [500] = {} },
            },
        },
        bryn = { displayName = "Bryn", ignores = "none" },
    }

    initialize(database)

    local ignores = database.characters.aria.ignores
    test.assertTrue(ignores.universal[100].locked)
    test.assertFalse(ignores.universal[200].locked, "a damaged ignore becomes unlocked")
    test.assertEqual(nil, ignores.universal.bad)
    test.assertFalse(ignores.tank[300].locked)
    test.assertTrue(ignores.recipes[600].locked, "ignored derived reagents are kept")
    test.assertEqual(nil, ignores.gone, "a deleted list's ignores go")
    test.assertEqual(nil, ignores[5])
    test.assertEqual("table", type(database.characters.bryn.ignores))
end)

test.test("the starter kit's saved state is repaired", function()
    local database = Persistence.NewDatabase()
    database.starterKit = { applied = true, lists = "bad" }
    database.characters = { aria = { displayName = "Aria", starterKit = "yes", notes = 5 } }
    initialize(database)
    test.assertEqual("table", type(database.starterKit.lists))
    test.assertEqual(nil, database.characters.aria.starterKit)
    test.assertEqual(nil, database.characters.aria.notes)

    database.starterKit = "broken"
    initialize(database)
    test.assertEqual(nil, database.starterKit, "set up again from scratch")
end)

test.test("running the version 3 migration again changes nothing", function()
    local database = {
        schemaVersion = 2,
        characters = { aria = { displayName = "Aria", baseList = { { itemID = 7, mode = "carry", count = 3 } } } },
    }
    initialize(database)
    table.insert(database.universalList, { itemID = 5, mode = "carry", count = 1 })
    local universal = database.universalList

    Persistence.MIGRATIONS[3](database)

    test.assertEqual(universal, database.universalList, "Universal is added once")
    test.assertEqual(1, #database.universalList)
    test.assertEqual(1, #database.characters.aria.characterList)
    test.assertEqual(7, database.characters.aria.characterList[1].itemID)
end)

test.test("a damaged Universal list is repaired, and a missing one is made", function()
    local database = Persistence.NewDatabase()
    database.universalList = { { itemID = 5, count = 2 }, "junk", [4] = { itemID = 6, mode = "limit", count = 0 } }

    initialize(database)

    test.assertEqual(2, #database.universalList)
    test.assertEqual(5, database.universalList[1].itemID)
    test.assertEqual("carry", database.universalList[1].mode)
    test.assertEqual(6, database.universalList[2].itemID)

    database.universalList = "broken"
    initialize(database)
    test.assertEqual("table", type(database.universalList))
    test.assertEqual(0, #database.universalList)
end)

test.test("subcategories keep their parent; bad parents move up to the top level", function()
    local database = Persistence.NewDatabase()
    database.categories = {
        { id = "cat1", name = "Professions" },
        { id = "cat2", name = "Blacksmithing", parentId = "cat1" },
        { id = "cat3", name = "Weapons", parentId = "cat2" },
        { id = "cat4", name = "Lost", parentId = "gone" },
        { id = "cat5", name = "Self", parentId = "cat5" },
        { id = "cat6", name = "Odd", parentId = 7 },
        { id = "cat7", name = "Mining", parentId = "cat1" },
        { id = "cat8", name = "Mining", parentId = "cat1" },
        { id = "cat9", name = "Mining" },
        { id = "cat10", name = "Professions", parentId = "gone" },
    }

    initialize(database)

    local parts = {}
    local index
    for index = 1, #database.categories do
        local category = database.categories[index]
        parts[index] = category.id .. (category.parentId and (">" .. category.parentId) or "")
    end
    test.assertEqual("cat1,cat2>cat1,cat3,cat4,cat5,cat6,cat7>cat1,cat9", table.concat(parts, ","),
        "one level only, parents that exist, names unique within a parent")
end)

test.test("repair keeps the real Custom profile when another profile took its name", function()
    local database = Persistence.NewDatabase()
    database.lists = { list1 = { name = "Raid", items = {} } }
    database.characters = { aria = { displayName = "Aria", linkedLists = { list1 = true },
        profiles = {
            { id = "profile1", name = "Custom", lists = {} },
            { id = "custom", name = "Custom", lists = { list1 = true } },
        },
        selectedProfile = "custom" } }
    initialize(database)
    local aria = database.characters.aria
    test.assertEqual(1, #aria.profiles)
    test.assertEqual("custom", aria.profiles[1].id)
    test.assertTrue(aria.profiles[1].lists.list1, "its checks are kept")
    test.assertEqual("custom", aria.selectedProfile)
end)

test.test("lists in a category repair dropped go to Uncategorized", function()
    local database = Persistence.NewDatabase()
    database.categories = {
        { id = "cat1", name = "Raid" },
        { id = "cat2", name = "Raid", parentId = "gone" },
    }
    database.lists = {
        list1 = { name = "Molten Core", categoryId = "cat2", items = {} },
        list2 = { name = "Onyxia", categoryId = "cat1", items = {} },
    }
    initialize(database)
    test.assertEqual("cat1=Raid", categoryText(database))
    test.assertEqual(nil, database.lists.list1.categoryId, "not left pointing at a dropped id")
    test.assertEqual("cat1", database.lists.list2.categoryId)
end)
