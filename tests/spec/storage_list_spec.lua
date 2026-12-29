local test = require("tests.test_helper")

local addon = test.newAddon("Core/StorageList.lua", "Core/OutlineAllocation.lua")
local StorageList = addon.StorageList

test.test("adding an item to storage keeps 1 by default and refuses duplicates and bad IDs", function()
    local storage = {}
    test.assertTrue(StorageList.Add(storage, 100))
    test.assertEqual(1, storage[100])
    local ok, reason = StorageList.Add(storage, 100)
    test.assertEqual(nil, ok)
    test.assertEqual("duplicate", reason)
    test.assertEqual("unknown id", select(2, StorageList.Add(storage, 0)))
    test.assertEqual("unknown id", select(2, StorageList.Add(storage, 1.5)))
end)

test.test("the keep amount is set from numbers or typed text and stays at least 1", function()
    local storage = { [100] = 1 }
    test.assertEqual(20, StorageList.SetKeep(storage, 100, "20"))
    test.assertEqual(20, storage[100])
    test.assertEqual(1, StorageList.SetKeep(storage, 100, 0))
    test.assertEqual(3, StorageList.SetKeep(storage, 100, 3.7))
    test.assertEqual("not a number", select(2, StorageList.SetKeep(storage, 100, "abc")))
    test.assertEqual(3, storage[100], "unchanged")
    test.assertEqual("not stored", select(2, StorageList.SetKeep(storage, 200, 5)))
end)

test.test("removing takes an item off the storage list", function()
    local storage = { [100] = 4 }
    test.assertTrue(StorageList.Remove(storage, 100))
    test.assertEqual(nil, storage[100])
    test.assertEqual("not stored", select(2, StorageList.Remove(storage, 100)))
end)

test.test("repair keeps usable entries and drops the rest, with no conversion needed", function()
    local repaired = StorageList.Repair({ [100] = 20, [200] = 0, [300] = "x", [-4] = 3, [5.5] = 2, name = 4 })
    test.assertEqual(20, repaired[100])
    test.assertEqual(1, repaired[200], "a keep below 1 becomes 1")
    test.assertEqual(nil, repaired[300])
    test.assertEqual(nil, repaired[-4])
    test.assertEqual(nil, repaired[5.5])
    test.assertEqual(nil, repaired.name)
    test.assertEqual(0, #StorageList.Entries(StorageList.Repair(nil)))
end)

test.test("entries come back by name, then item ID", function()
    local names = { [1] = "Silk", [2] = "Linen", [3] = "linen" }
    local entries = StorageList.Entries({ [1] = 5, [2] = 6, [3] = 7 }, function(itemID)
        return names[itemID]
    end)
    test.assertEqual(2, entries[1].itemID)
    test.assertEqual(3, entries[2].itemID)
    test.assertEqual(1, entries[3].itemID)
    test.assertEqual(5, entries[3].keep)
end)

local function summaryOf(...)
    local rows = {}
    for _, row in ipairs({ ... }) do
        table.insert(rows, { itemID = row[1], extra = row[2], name = "n" .. row[1] })
    end
    return { leaveBehind = rows, stillNeed = {}, allSet = false }
end

test.test("split: surplus tops up a low bank first, the rest stays to leave", function()
    local summary = StorageList.Split(summaryOf({ 100, 10 }), { [100] = 20 }, function()
        return 14
    end)
    test.assertEqual(6, summary.storing[1].extra, "20 kept - 14 banked")
    test.assertEqual(4, summary.leaveBehind[1].extra)
end)

test.test("split: a full bank takes nothing, and a small surplus all goes to the bank", function()
    local full = StorageList.Split(summaryOf({ 100, 10 }), { [100] = 20 }, function()
        return 25
    end)
    test.assertEqual(0, #full.storing)
    test.assertEqual(10, full.leaveBehind[1].extra)
    local small = StorageList.Split(summaryOf({ 100, 3 }), { [100] = 20 }, function()
        return 5
    end)
    test.assertEqual(3, small.storing[1].extra)
    test.assertEqual(0, #small.leaveBehind, "nothing left to leave")
end)

test.test("split: a bank never seen has no storage effects", function()
    local summary = StorageList.Split(summaryOf({ 100, 10 }), { [100] = 20 }, function()
        return nil
    end)
    test.assertEqual(0, #summary.storing)
    test.assertEqual(10, summary.leaveBehind[1].extra)
end)

test.test("split: a stored item on no carry list is stashed up to keep, the excess gets its disposition", function()
    local function split(bank, have)
        return StorageList.Split({ leaveBehind = {}, stillNeed = {}, allSet = true }, { [500] = 10 }, function()
            return bank
        end, {
            tracked = function()
                return false
            end,
            have = function()
                return have
            end,
            nameOf = function()
                return "Moonroot"
            end,
        })
    end
    local summary = split(4, 20)
    test.assertEqual(6, summary.storing[1].extra, "10 kept - 4 banked")
    test.assertEqual(14, summary.leaveBehind[1].extra, "the excess goes by disposition")
    summary = split(4, 5)
    test.assertEqual(5, summary.storing[1].extra)
    test.assertEqual(0, #summary.leaveBehind)
    summary = split(nil, 20)
    test.assertEqual(0, #summary.storing, "bank never seen: no storage effects")
    test.assertEqual(0, #summary.leaveBehind)
    test.assertFalse(split(12, 0).allSet == false, "nothing carried, nothing to do")
end)

test.test("bank stacks: gold while the bank holds fewer than keep, red on the overage, plain when just right", function()
    local function slots(...)
        local list = {}
        for index, count in ipairs({ ... }) do
            table.insert(list, { bag = -1, slot = index, itemID = 100, count = count })
        end
        return list
    end
    local OutlineAllocation = addon.OutlineAllocation
    local low = OutlineAllocation.AllocateBank({ [100] = 20 }, {}, slots(5, 10))
    test.assertEqual("gold", low["-1:1"])
    test.assertEqual("gold", low["-1:2"])
    local over = OutlineAllocation.AllocateBank({ [100] = 20 }, {}, slots(20, 5, 10))
    test.assertEqual(nil, over["-1:1"], "the biggest stack covers the keep amount")
    test.assertEqual("red", over["-1:2"])
    test.assertEqual("red", over["-1:3"])
    local drawn = OutlineAllocation.AllocateBank({ [100] = 20 }, { [100] = 10 }, slots(20, 5, 10))
    test.assertEqual("red", drawn["-1:2"], "keep 20 + 10 the Kit draws still leaves the 5 over")
    test.assertEqual(nil, drawn["-1:3"])
    test.assertEqual(nil, OutlineAllocation.AllocateBank({}, {}, slots(5))["-1:1"], "untracked stacks get nothing")
end)

test.test("an explicit Bank makes the keep amount a minimum: no red stacks, no overage", function()
    local slots = {
        { bag = -1, slot = 1, itemID = 100, count = 20 },
        { bag = -1, slot = 2, itemID = 100, count = 5 },
    }
    local OutlineAllocation = addon.OutlineAllocation
    test.assertEqual("red", OutlineAllocation.AllocateBank({ [100] = 20 }, {}, slots)["-1:2"])
    local floor = OutlineAllocation.AllocateBank({ [100] = 20 }, {}, slots, { [100] = true })
    test.assertEqual(nil, floor["-1:1"])
    test.assertEqual(nil, floor["-1:2"])
    local low = OutlineAllocation.AllocateBank({ [100] = 30 }, {}, slots, { [100] = true })
    test.assertEqual("gold", low["-1:1"], "still gold while under the minimum")
    local function bankCount()
        return 25
    end
    test.assertEqual(1, #addon.StorageList.Overage({ stillNeed = {} }, { [100] = 20 }, bankCount))
    test.assertEqual(0, #addon.StorageList.Overage({ stillNeed = {} }, { [100] = 20 }, bankCount, nil, nil,
        function()
            return true
        end))
end)

test.test("bank overage is what the bank holds over keep after what the Kit draws", function()
    local summary = { stillNeed = { { itemID = 100, need = 10, have = 4 } } }
    local bank = { [100] = 30, [200] = 12 }
    local overage, draws = StorageList.Overage(summary, { [100] = 20, [200] = 12, [300] = 5 }, function(itemID)
        return bank[itemID]
    end)
    test.assertEqual(6, draws[100], "the Kit draws its shortfall of 6")
    test.assertEqual(1, #overage)
    test.assertEqual(4, overage[1].extra, "30 - 6 drawn - 20 kept")
    test.assertEqual(0, #StorageList.Overage(summary, { [100] = 20 }, function() end), "bank never seen")
end)

test.test("storage needs: keep less the bank as last seen and the bag surplus on its way, never before the bank is seen", function()
    local summary = { storing = { { itemID = 100, extra = 4 } } }
    local bank = { [100] = 6, [200] = 3, [300] = 9 }
    local needs = StorageList.Needs(summary, { [100] = 20, [200] = 3, [300] = 8, [400] = 5 }, function(itemID)
        return bank[itemID]
    end)
    test.assertEqual(1, #needs, "full banks and a bank never seen (400) have no need")
    test.assertEqual(10, needs[1].need, "20 - 6 banked - 4 stashing")
    test.assertEqual(0, #StorageList.Needs(summary, { [100] = 20 }, function() end))
end)

test.test("split: a tracked item's bag stock above its minimum tops up the bank, even with no surplus", function()
    local summary = StorageList.Split({ leaveBehind = {}, stillNeed = {}, allSet = true }, { [100] = 20 }, function()
        return 0
    end, {
        tracked = function()
            return true
        end,
        have = function()
            return 25
        end,
        spare = function()
            return 20
        end,
        nameOf = function()
            return "Silk"
        end,
    })
    test.assertEqual(20, summary.storing[1].extra)
    test.assertEqual(0, #summary.leaveBehind)
    test.assertEqual(0, #StorageList.Needs(summary, { [100] = 20 }, function()
        return 0
    end))
end)

test.test("overage: only what would be over the carry maximum once in the bags is taken out", function()
    local summary = { stillNeed = {} }
    local function overage(have, max)
        return StorageList.Overage(summary, { [100] = 20 }, function()
            return 30
        end, nil, function()
            return have, max
        end)
    end
    test.assertEqual(0, #overage(5, math.huge), "extras allowed: nothing would send it on")
    test.assertEqual(4, overage(4, 10)[1].extra, "4 carried + 10 taken is 4 over a Limit of 10")
    test.assertEqual(10, overage(12, 10)[1].extra, "already over: all of it")
    test.assertEqual(10, overage(nil, nil)[1].extra, "on no carry list: all of it")
end)

test.test("storage needs count what the Kit itself takes from the bank, as overage does", function()
    local summary = { stillNeed = { { itemID = 100, need = 10, have = 4 } }, storing = {} }
    local needs = StorageList.Needs(summary, { [100] = 20 }, function()
        return 20
    end)
    test.assertEqual(1, #needs)
    test.assertEqual(6, needs[1].need, "the Kit takes 6 of the 20 banked")
    test.assertEqual(14, needs[1].bank, "the bank as it will stand")
end)

test.test("split: surplus earmarked for a craft is not stashed", function()
    local summary = StorageList.Split(summaryOf({ 100, 10 }), { [100] = 20 }, function()
        return 14
    end, {
        tracked = function()
            return true
        end,
        earmarked = function(itemID)
            return itemID == 100
        end,
    })
    test.assertEqual(0, #summary.storing, "nothing stashed to the keep amount")
    test.assertEqual(10, summary.leaveBehind[1].extra, "all of it stays for the craft")
end)

test.test("TownAction keeps vendor, AH, known Craft (self) and mailed shortfalls only", function()
    local StorageList = addon.StorageList
    test.assertTrue(StorageList.TownAction({}, "vendor", false))
    test.assertTrue(StorageList.TownAction({}, "ah", false))
    test.assertTrue(StorageList.TownAction({}, "craft", true))
    test.assertFalse(StorageList.TownAction({}, "craft", false))
    test.assertFalse(StorageList.TownAction({}, "gather", false))
    test.assertFalse(StorageList.TownAction({}, "from", false))
    test.assertFalse(StorageList.TownAction({}, "craftedOn", false))
    test.assertFalse(StorageList.TownAction({}, nil, false))
    test.assertTrue(StorageList.TownAction({ inMail = { count = 1 } }, nil, false), "stock in the mail")
end)

test.test("Status and Rows give the Storage tab's states", function()
    local StorageList = addon.StorageList
    test.assertEqual("short", StorageList.Status(10, 4))
    test.assertEqual("full", StorageList.Status(10, 10))
    test.assertEqual("over", StorageList.Status(10, 12))
    test.assertEqual(nil, StorageList.Status(10, nil))
    local rows = StorageList.Rows({ { itemID = 1, keep = 10 }, { itemID = 2, keep = 3 } },
        function(itemID) return itemID == 1 and 4 or nil end,
        function() return nil end, function(itemID) return "Item " .. itemID end)
    test.assertEqual("short", rows[1].state)
    test.assertTrue(rows[1].noSource)
    test.assertEqual(nil, rows[2].state, "bank unseen")
    test.assertFalse(rows[2].noSource)
end)
