local test = require("tests.test_helper")

local addon = test.newAddon("Core/Persistence.lua")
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

local function assertDefaultShape(database)
    test.assertEqual(Persistence.SCHEMA_VERSION, database.schemaVersion)
    test.assertEqual("table", type(database.settings))
    test.assertEqual("table", type(database.lists))
    test.assertEqual("table", type(database.characters))
    test.assertEqual("table", type(database.exclusions))
    test.assertEqual("Role,Dungeon,Raid,Professions,Other", table.concat(database.categories, ","))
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
    table.insert(client.database.categories, "Mine")
    test.assertEqual(5, #Persistence.DEFAULT_CATEGORIES)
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
    database.categories = { "Mine" }
    database.futureField = "kept"

    local store, client, ready = initialize(database)

    test.assertTrue(ready)
    test.assertEqual(0, client.stores)
    test.assertEqual(database, store:GetDatabase())
    test.assertEqual(1.2, database.settings.windowScale)
    test.assertEqual("Healing", database.lists.healing.name)
    test.assertEqual(20, database.lists.healing.items[1].count)
    test.assertTrue(database.lists.healing.items[1].allowExtras)
    test.assertEqual("Mine", table.concat(database.categories, ","))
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
            baseList = { { itemID = 7, count = 3 }, "junk" },
            linkedLists = { healing = true, bad = "yes", [4] = true },
            activeLists = "none",
            bank = 5,
            lastSeen = 100,
        },
        ["thrall-area52"] = { displayName = 9, class = {}, lastSeen = "today" },
        broken = "not a character",
    }

    initialize(database)

    local aria = database.characters["aria stormwind"]
    test.assertEqual("Aria Stormwind", aria.displayName)
    test.assertEqual("MAGE", aria.class)
    test.assertEqual(1, #aria.baseList)
    test.assertEqual(7, aria.baseList[1].itemID)
    test.assertTrue(aria.linkedLists.healing)
    test.assertEqual(nil, aria.linkedLists.bad)
    test.assertEqual(nil, aria.linkedLists[4])
    test.assertEqual("table", type(aria.activeLists))
    test.assertEqual("table", type(aria.bank))
    test.assertEqual(100, aria.lastSeen)

    local thrall = database.characters["thrall-area52"]
    test.assertEqual("thrall-area52", thrall.displayName)
    test.assertEqual(nil, thrall.class)
    test.assertEqual(nil, thrall.lastSeen)
    test.assertEqual(0, #thrall.baseList)

    test.assertEqual(nil, database.characters.broken)
end)

test.test("damaged categories keep the usable names in order", function()
    local database = Persistence.NewDatabase()
    database.categories = { "Raid", 5, "", "Raid", "Fishing" }

    initialize(database)

    test.assertEqual("Raid,Fishing", table.concat(database.categories, ","))
end)

test.test("categories after a hole are kept", function()
    local database = Persistence.NewDatabase()
    database.categories = { [1] = "Raid", [3] = "Fishing" }

    initialize(database)

    test.assertEqual("Raid,Fishing", table.concat(database.categories, ","))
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
    test.assertEqual(0, #character.baseList)
    test.assertEqual(nil, next(character.linkedLists))
    test.assertEqual(nil, next(character.activeLists))
end)

test.test("logging in again updates the record and keeps its lists", function()
    local store = initialize(nil)
    local character = store:RecordCharacter("aria stormwind", "Aria Stormwind", "MAGE", 1000)
    table.insert(character.baseList, { itemID = 1, mode = "carry", count = 1 })
    character.activeLists.healing = true

    store:RecordCharacter("aria stormwind", "Aria Stormwind", nil, 2000)

    test.assertEqual(2000, character.lastSeen)
    test.assertEqual("MAGE", character.class, "an unknown class keeps the saved one")
    test.assertEqual(1, #character.baseList)
    test.assertTrue(character.activeLists.healing)
end)
