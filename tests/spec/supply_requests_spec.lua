local test = require("tests.test_helper")

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua",
    "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua",
    "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Requirement.lua", "Core/ListEditing.lua",
    "Core/EditableList.lua", "Core/CarrySummary.lua", "Core/Library.lua", "Core/ActiveRequirements.lua",
    "Core/CarryState.lua", "Core/SupplyPlan.lua", "Core/BankSnapshot.lua", "Core/CharacterSnapshot.lua")
local SupplyRequests = addon.SupplyRequests

local function resolved(source, key)
    return function(itemID)
        local choice = (source or {})[itemID]
        if choice == nil then
            return {}
        end
        return { source = choice, sourceCharacter = key }
    end
end

local function build(options)
    options.now = options.now or 100
    options.stock = options.stock or function()
        return 0
    end
    return SupplyRequests.Build(options)
end

test.test("a Craft on or From need becomes a request: minimum less bags and bank", function()
    local requests = build({
        requirements = { [10] = { min = 20 }, [11] = { min = 8 } },
        stock = function(itemID)
            return itemID == 10 and 12 or 0
        end,
        routes = function(itemID)
            return itemID == 10 and { source = "from", sourceCharacter = "alfred" }
                or { source = "craftedOn", sourceCharacter = "bram" }
        end,
    })
    test.assertEqual(8, requests.alfred[10].count)
    test.assertEqual("from", requests.alfred[10].kind)
    test.assertEqual(0, requests.alfred[10].storage)
    test.assertEqual(100, requests.alfred[10].at)
    test.assertEqual(8, requests.bram[11].count)
    test.assertEqual("craft", requests.bram[11].kind)
end)

test.test("met needs, other sources and forgotten suppliers are left out", function()
    local requests = build({
        requirements = { [10] = { min = 5 }, [11] = { min = 5 }, [12] = { min = 5 }, [13] = { min = 5 } },
        stock = function(itemID)
            return itemID == 10 and 5 or 0
        end,
        routes = function(itemID)
            if itemID == 11 then
                return { source = "vendor" }
            elseif itemID == 12 then
                return { sourceForgotten = true, sourceCharacter = "gone" }
            elseif itemID == 13 then
                return {}
            end
            return { source = "from", sourceCharacter = "alfred" }
        end,
    })
    test.assertEqual(nil, next(requests))
end)

test.test("a storage need adds its part, and asks alone for an item no list carries", function()
    local requests = build({
        requirements = { [10] = { min = 20 } },
        stock = function(itemID)
            return itemID == 10 and 15 or 0
        end,
        storageNeeds = { { itemID = 10, need = 7 }, { itemID = 30, need = 4 } },
        routes = function()
            return { source = "from", sourceCharacter = "alfred" }
        end,
    })
    test.assertEqual(12, requests.alfred[10].count, "5 for the kit and 7 for the bank")
    test.assertEqual(7, requests.alfred[10].storage)
    test.assertEqual(4, requests.alfred[30].count)
    test.assertEqual(4, requests.alfred[30].storage)
end)

test.test("changing an item's source moves the request to the new supplier", function()
    local options = {
        requirements = { [10] = { min = 5 } },
        routes = resolved({ [10] = "from" }, "alfred"),
    }
    test.assertTrue(build(options).alfred ~= nil)
    options.routes = resolved({ [10] = "from" }, "bram")
    local moved = build(options)
    test.assertEqual(nil, moved.alfred)
    test.assertEqual(5, moved.bram[10].count)
end)

test.test("Same ignores the time, and an unchanged ask keeps its time", function()
    local options = {
        requirements = { [10] = { min = 5 } },
        routes = resolved({ [10] = "from" }, "alfred"),
        now = 100,
    }
    local first = build(options)
    options.now, options.previous = 500, first
    local second = build(options)
    test.assertEqual(100, second.alfred[10].at, "unchanged keeps its time")
    test.assertTrue(SupplyRequests.Same(first, second))
    options.requirements = { [10] = { min = 6 } }
    local third = build(options)
    test.assertEqual(500, third.alfred[10].at, "a changed ask is stamped anew")
    test.assertFalse(SupplyRequests.Same(first, third))
    local fourth = build({ requirements = {}, routes = resolved() })
    test.assertFalse(SupplyRequests.Same(first, fourth), "a dropped item differs")
    test.assertFalse(SupplyRequests.Same(fourth, first), "an added item differs")
    test.assertTrue(SupplyRequests.Same(nil, {}))
end)

test.test("repair keeps whole well-formed requests and drops the rest", function()
    local repaired = SupplyRequests.Repair({
        alfred = {
            [10] = { count = 5, kind = "from", storage = 2, at = 9 },
            [11] = { count = 0, kind = "from", at = 9 },
            [12] = { count = 3, kind = "teleport", at = 9 },
            [13] = { count = 3, kind = "craft", at = "now" },
            [14] = { count = 3, kind = "craft", at = 4 },
            [-1] = { count = 3, kind = "craft", at = 4 },
            [15] = { count = 1.5, kind = "craft", at = 4 },
            [16] = { count = 3, kind = "craft", storage = -1, at = 4 },
        },
        [7] = { [10] = { count = 1, kind = "from", at = 1 } },
        bram = "x",
        empty = { [10] = { count = 0, kind = "from", at = 1 } },
    })
    test.assertEqual(2, repaired.alfred[10].storage)
    test.assertEqual(0, repaired.alfred[14].storage, "a missing storage part reads 0")
    local count = 0
    for _ in pairs(repaired.alfred) do
        count = count + 1
    end
    test.assertEqual(2, count)
    test.assertEqual(nil, repaired[7])
    test.assertEqual(nil, repaired.bram)
    test.assertEqual(nil, repaired.empty)
    test.assertEqual(nil, next(SupplyRequests.Repair("junk")))
    test.assertEqual(nil, next(SupplyRequests.Repair(nil)))
end)

test.test("requests are repaired on load, new characters start empty, rekey and forget follow", function()
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    test.assertEqual(nil, next(database.characters.aria.requests))
    local record = database.characters.aria
    record.requests = { thrall = { [10] = { count = 2, kind = "from", at = 1 } } }
    SupplyRequests.Rekey(record, "thrall", "thrall box")
    test.assertEqual(2, record.requests["thrall box"][10].count)
    test.assertEqual(nil, record.requests.thrall)
    SupplyRequests.Forget(record, "thrall box")
    test.assertEqual(nil, next(record.requests))
end)

-- A world with Aria needing Linen (min 20) From Thrall, with 5 in the bags.
local function requesterWorld()
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.thrall = addon.Persistence.NewCharacter("Thrall")
    local library = addon.Library.Create(database)
    local record = database.characters.aria
    table.insert(record.characterList, { itemID = 100, mode = "carry", count = 20, allowExtras = false,
        anyRank = false })
    addon.Profiles.SetChecked(record, "custom", "character", true)
    local now = 1000
    local state = addon.CarryState.Create({ base = record.characterList, library = library,
        characterKey = "aria", characterName = "Aria", clock = function()
            return now
        end })
    return database, state, function(value)
        now = value
    end
end

test.test("the logged-in character saves its requests when its needs recompute", function()
    local database, aria, setNow = requesterWorld()
    aria:SetCounts({ [100] = 5 })
    test.assertEqual(nil, next(database.characters.aria.requests), "no supplier: no request")
    aria:SetSource(100, "from", "thrall", "Thrall")
    local request = database.characters.aria.requests.thrall[100]
    test.assertEqual(15, request.count)
    test.assertEqual("from", request.kind)
    test.assertEqual(1000, request.at)
    setNow(2000)
    aria:Changed()
    test.assertEqual(1000, database.characters.aria.requests.thrall[100].at, "unchanged ask is not rewritten")
    aria:SetCounts({ [100] = 8 })
    test.assertEqual(12, database.characters.aria.requests.thrall[100].count)
    test.assertEqual(2000, database.characters.aria.requests.thrall[100].at)
    aria:SetCounts({ [100] = 20 })
    test.assertEqual(nil, next(database.characters.aria.requests), "a met need drops off")
    test.assertEqual(nil, next(database.characters.thrall.requests), "never writes another character's requests")
end)

test.test("a request moves with the source, and a state without a clock or bag count saves none", function()
    local database, aria = requesterWorld()
    aria:SetCounts({})
    aria:SetSource(100, "from", "thrall", "Thrall")
    aria:SetSource(100, "craft", "thrall", "Thrall")
    test.assertEqual("craft", database.characters.aria.requests.thrall[100].kind)
    aria:SetSource(100, "vendor")
    test.assertEqual(nil, next(database.characters.aria.requests))
    local record = database.characters.aria
    local quiet = addon.CarryState.Create({ base = record.characterList, library = addon.Library.Create(database),
        characterKey = "aria" })
    quiet:SetSource(100, "from", "thrall", "Thrall")
    quiet:SetCounts({})
    test.assertEqual(nil, next(record.requests), "no clock")
    local early, state = requesterWorld()
    state:SetSource(100, "from", "thrall", "Thrall")
    test.assertEqual(nil, next(early.characters.aria.requests), "bags not counted yet: nothing saved")
end)
