local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon("Adapters/BagScanner.lua")
local BagScanner = addon.BagScanner

-- C_Container over `bags` (bag -> slot -> { itemID, stackCount, isLocked }).
local function modern(bags, extra)
    local environment = FakeFrames.install(extra or {})
    environment.NUM_BAG_SLOTS = 4
    environment.Enum = { BagIndex = { ReagentBag = 5 } }
    environment.C_Container = {
        GetContainerNumSlots = function(bag)
            return bags[bag] ~= nil and (bags[bag].size or 16) or 0
        end,
        GetContainerItemInfo = function(bag, slot)
            return bags[bag] and bags[bag][slot]
        end,
    }
    return environment
end

local function stack(itemID, count, locked)
    return { itemID = itemID, stackCount = count, isLocked = locked or false }
end

test.test("counts the backpack, the bags and the reagent bag", function()
    local scanner = BagScanner.Create(modern({
        [0] = { [1] = stack(100, 20), [3] = stack(200, 5) },
        [2] = { [16] = stack(100, 6) },
        [5] = { size = 32, [1] = stack(300, 12) },
    }))

    local counts, slots = scanner:Scan()

    test.assertEqual(26, counts[100])
    test.assertEqual(5, counts[200])
    test.assertEqual(12, counts[300])
    test.assertEqual(4, #slots)
    test.assertEqual("0:1:100:20", slots[1].bag .. ":" .. slots[1].slot .. ":" .. slots[1].itemID .. ":" .. slots[1].count)
end)

test.test("bags 0 to 4 and the reagent bag, never the bank", function()
    local asked = {}
    local environment = modern({})
    environment.C_Container.GetContainerNumSlots = function(bag)
        table.insert(asked, bag)
        return 0
    end

    BagScanner.Create(environment):Scan()

    test.assertEqual("0,1,2,3,4,5", table.concat(asked, ","))
end)

test.test("without Enum.BagIndex the reagent bag follows the bag slots when the client has one", function()
    local environment = modern({})
    environment.Enum = nil
    test.assertEqual("0,1,2,3,4", table.concat(BagScanner.Create(environment):Bags(), ","))
    environment.NUM_REAGENTBAG_SLOTS = 1
    test.assertEqual("0,1,2,3,4,5", table.concat(BagScanner.Create(environment):Bags(), ","))
end)

test.test("locked items still count and empty slots don't", function()
    local counts = BagScanner.Create(modern({ [0] = { [2] = stack(100, 3, true), [4] = {} } })):Scan()

    test.assertEqual(3, counts[100])
    test.assertEqual(nil, next(counts, next(counts)))
end)

test.test("a failing slot read is skipped, not fatal", function()
    local environment = modern({ [0] = { [1] = stack(100, 2) } })
    local read = environment.C_Container.GetContainerItemInfo
    environment.C_Container.GetContainerItemInfo = function(bag, slot)
        if slot == 2 then
            error("boom")
        end
        return read(bag, slot)
    end

    test.assertEqual(2, BagScanner.Create(environment):Scan()[100])
end)

test.test("falls back to the legacy container globals", function()
    local environment = FakeFrames.install({
        GetContainerNumSlots = function(bag)
            return bag == 0 and 4 or 0
        end,
        GetContainerItemInfo = function(bag, slot)
            if slot == 2 then
                return 134400, 7, false, 1, false, false, "[Roasted Quail]", false, false, 8952
            end
        end,
    })

    test.assertEqual(7, BagScanner.Create(environment):Scan()[8952])
end)

test.test("no container API counts nothing", function()
    test.assertEqual(nil, next((BagScanner.Create(FakeFrames.install({})):Scan())))
end)

test.test("start scans now and rescans once after a burst of bag updates", function()
    local bags = { [0] = { [1] = stack(100, 1) } }
    local timers = {}
    local environment = modern(bags, {
        C_Timer = {
            After = function(_, callback)
                table.insert(timers, callback)
            end,
        },
    })
    local scanner = BagScanner.Create(environment)
    local seen = {}
    scanner:OnChange(function(counts)
        table.insert(seen, counts[100] or 0)
    end)

    scanner:Start()
    test.assertEqual("1", table.concat(seen, ","))
    test.assertTrue(scanner.frame.events.BAG_UPDATE_DELAYED)

    bags[0][1] = stack(100, 9)
    scanner.frame.scripts.OnEvent(scanner.frame, "BAG_UPDATE_DELAYED")
    scanner.frame.scripts.OnEvent(scanner.frame, "BAG_UPDATE_DELAYED")
    test.assertEqual(1, #timers, "one rescan for the burst")
    timers[1]()
    test.assertEqual("1,9", table.concat(seen, ","))
end)

test.test("worn gear counts as carried, once each; ammo and bag slots don't", function()
    local worn = { [0] = 900, [7] = 400, [16] = 6256, [20] = 4500 }
    local scanner = BagScanner.Create(modern({ [0] = { [1] = stack(6256, 1), [2] = stack(900, 200) } }, {
        GetInventoryItemID = function(unit, slot)
            if unit == "player" then
                return worn[slot]
            end
        end,
    }))

    local counts, slots = scanner:Scan()

    test.assertEqual(2, counts[6256], "the pole in hand and the spare in the bag")
    test.assertEqual(1, counts[400])
    test.assertEqual(200, counts[900], "ammo is counted once, in the bags")
    test.assertEqual(nil, counts[4500], "slot 20 is a bag on Forever")
    local equipped = 0
    local index
    for index = 1, #slots do
        if slots[index].bag == BagScanner.EQUIPPED then
            equipped = equipped + 1
        end
    end
    test.assertEqual(2, equipped)
end)

test.test("Retail's profession slots count when the client names them", function()
    local worn = { [28] = 180136 }
    local scanner = BagScanner.Create(modern({}, {
        INVSLOT_FISHINGTOOL = 28,
        GetInventoryItemID = function(_, slot)
            return worn[slot]
        end,
    }))
    test.assertEqual(1, scanner:Scan()[180136])
end)

test.test("changing equipment rescans", function()
    local scanner = BagScanner.Create(modern({}))
    scanner:Start()
    test.assertTrue(scanner.frame.events.PLAYER_EQUIPMENT_CHANGED ~= nil)
end)
