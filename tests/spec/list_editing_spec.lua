local test = require("tests.test_helper")

local addon = test.newAddon("Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/ListEditing.lua")
local ListEditing = addon.ListEditing

test.test("add puts a Carry row with a count of 1 at the end", function()
    local entries = {}

    test.assertTrue(ListEditing.Add(entries, 100))
    local ok, index = ListEditing.Add(entries, 200)

    test.assertTrue(ok)
    test.assertEqual(2, index)
    test.assertEqual(200, entries[2].itemID)
    test.assertEqual("carry", entries[2].mode)
    test.assertEqual(1, entries[2].count)
    test.assertFalse(entries[2].allowExtras)
    test.assertFalse(entries[2].anyRank)
end)

test.test("add refuses a duplicate and names the existing row", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    ListEditing.Add(entries, 200)

    local ok, reason, index = ListEditing.Add(entries, 200)

    test.assertEqual(nil, ok)
    test.assertEqual("duplicate", reason)
    test.assertEqual(2, index)
    test.assertEqual(2, #entries)
end)

test.test("add refuses something that isn't an item ID", function()
    local entries = {}
    test.assertEqual("invalid item", select(2, ListEditing.Add(entries, 0)))
    test.assertEqual("invalid item", select(2, ListEditing.Add(entries, 1.5)))
    test.assertEqual("invalid item", select(2, ListEditing.Add(entries, "100")))
    test.assertEqual(0, #entries)
end)

test.test("remove deletes the row and returns it with its place", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    ListEditing.Add(entries, 200)
    ListEditing.Add(entries, 300)

    local ok, entry, index = ListEditing.Remove(entries, 200)

    test.assertTrue(ok)
    test.assertEqual(200, entry.itemID)
    test.assertEqual(2, index)
    test.assertEqual("100,300", entries[1].itemID .. "," .. entries[2].itemID)
    test.assertEqual("not on the list", select(2, ListEditing.Remove(entries, 200)))
end)

test.test("set count takes whole numbers from 0 to 9999, from numbers or text", function()
    local entries = {}
    ListEditing.Add(entries, 100)

    test.assertTrue(ListEditing.SetCount(entries, 100, 0))
    test.assertEqual(0, entries[1].count)
    test.assertTrue(ListEditing.SetCount(entries, 100, 9999))
    test.assertEqual(9999, entries[1].count)
    test.assertTrue(ListEditing.SetCount(entries, 100, " 20 "))
    test.assertEqual(20, entries[1].count)
end)

test.test("set count refuses anything else and leaves the count alone", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    ListEditing.SetCount(entries, 100, 20)

    local bad = { -1, 10000, 2.5, "", "abc", "1e3", "-3", "12 4", 0 / 0 }
    local index
    for index = 1, #bad do
        local ok, reason = ListEditing.SetCount(entries, 100, bad[index])
        test.assertEqual(nil, ok, "refused " .. tostring(bad[index]))
        test.assertEqual("invalid count", reason)
    end
    test.assertEqual(20, entries[1].count)
    test.assertEqual("not on the list", select(2, ListEditing.SetCount(entries, 999, 5)))
end)

test.test("set mode: moving to Limit starts at Never (0); back to Carry starts at 1", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    ListEditing.SetCount(entries, 100, 12)
    entries[1].allowExtras = true

    test.assertTrue(ListEditing.SetMode(entries, 100, "limit"))
    test.assertEqual("limit", entries[1].mode)
    test.assertEqual(0, entries[1].count)
    test.assertFalse(entries[1].allowExtras, "extras only belong to Carry rows")

    ListEditing.SetCount(entries, 100, 3)
    test.assertTrue(ListEditing.SetMode(entries, 100, "limit"))
    test.assertEqual(3, entries[1].count, "already Limit: the count stays")

    test.assertTrue(ListEditing.SetMode(entries, 100, "carry"))
    test.assertEqual("carry", entries[1].mode)
    test.assertEqual(3, entries[1].count, "a Limit above 0 keeps its count")
    ListEditing.SetMode(entries, 100, "limit")
    ListEditing.SetMode(entries, 100, "carry")
    test.assertEqual(1, entries[1].count, "from Never, Carry starts at 1")
end)

test.test("set mode refuses an unknown mode or item", function()
    local entries = {}
    ListEditing.Add(entries, 100)

    test.assertEqual("invalid mode", select(2, ListEditing.SetMode(entries, 100, "never")))
    test.assertEqual("carry", entries[1].mode)
    test.assertEqual("not on the list", select(2, ListEditing.SetMode(entries, 999, "limit")))
end)

test.test("allow extras is off by default and toggles on a Carry row", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    test.assertFalse(entries[1].allowExtras)

    test.assertTrue(ListEditing.SetAllowExtras(entries, 100, true))
    test.assertTrue(entries[1].allowExtras)
    test.assertTrue(ListEditing.SetAllowExtras(entries, 100, false))
    test.assertFalse(entries[1].allowExtras)
end)

test.test("allow extras is refused on a Limit row, and moving to Limit clears it", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    ListEditing.SetAllowExtras(entries, 100, true)

    ListEditing.SetMode(entries, 100, "limit")
    test.assertFalse(entries[1].allowExtras)
    test.assertEqual("limit rows have no extras", select(2, ListEditing.SetAllowExtras(entries, 100, true)))
    test.assertFalse(entries[1].allowExtras)
    test.assertEqual("not on the list", select(2, ListEditing.SetAllowExtras(entries, 999, true)))
end)

local function rows(entries)
    local out = {}
    local index
    for index = 1, #entries do
        local entry = entries[index]
        table.insert(out, string.format("%d:%s:%d:%s", entry.itemID, entry.mode, entry.count,
            tostring(entry.allowExtras)))
    end
    return table.concat(out, " ")
end

test.test("replace swaps the item in place, keeping mode, count, flags and position", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    ListEditing.Add(entries, 200)
    ListEditing.Add(entries, 300)
    ListEditing.SetCount(entries, 200, 15)
    ListEditing.SetAllowExtras(entries, 200, true)
    entries[2].anyRank = true

    local ok, index = ListEditing.Replace(entries, 200, 250)

    test.assertTrue(ok)
    test.assertEqual(2, index)
    test.assertEqual("100:carry:1:false 250:carry:15:true 300:carry:1:false", rows(entries))
    test.assertTrue(entries[2].anyRank)
end)

test.test("replace refuses a duplicate, the same item, a bad ID or a missing row", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    ListEditing.Add(entries, 200)

    local ok, reason, existing = ListEditing.Replace(entries, 100, 200)
    test.assertEqual(nil, ok)
    test.assertEqual("duplicate", reason)
    test.assertEqual(2, existing)
    test.assertEqual("same item", select(2, ListEditing.Replace(entries, 100, 100)))
    test.assertEqual("invalid item", select(2, ListEditing.Replace(entries, 100, -4)))
    test.assertEqual("not on the list", select(2, ListEditing.Replace(entries, 999, 5)))
    test.assertEqual("100:carry:1:false 200:carry:1:false", rows(entries))
end)

test.test("clear empties the list in place", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    ListEditing.Add(entries, 200)

    test.assertTrue(ListEditing.Clear(entries))
    test.assertEqual(0, #entries)
    test.assertEqual(nil, entries[1])
end)

test.test("a snapshot restores the exact previous list, and stays its own copy", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    ListEditing.Add(entries, 200)
    ListEditing.SetMode(entries, 200, "limit")
    ListEditing.SetCount(entries, 200, 0)
    local before = rows(entries)
    local snapshot = ListEditing.Snapshot(entries)

    ListEditing.Replace(entries, 100, 150)
    entries[1].count = 99
    ListEditing.Remove(entries, 200)
    test.assertEqual("150:carry:99:false", rows(entries))
    test.assertEqual(before, rows(snapshot), "edits don't reach the snapshot")

    local same = entries
    ListEditing.Restore(entries, snapshot)
    test.assertEqual(before, rows(entries))
    test.assertTrue(same == entries, "the saved table stays the same table")
    entries[1].count = 7
    test.assertEqual(1, snapshot[1].count, "restoring copies, so the snapshot can be reused")
end)

test.test("a wheel step on a Carry row adds or takes one, never below 1 or above 9999", function()
    test.assertEqual(21, ListEditing.StepCount(20, 1))
    test.assertEqual(19, ListEditing.StepCount(20, -1))
    test.assertEqual(2, ListEditing.StepCount(1, 1))
    test.assertEqual(1, ListEditing.StepCount(2, -1))
    test.assertEqual(1, ListEditing.StepCount(1, -1), "floors at 1")
    test.assertEqual(0, ListEditing.StepCount(0, -1), "Never stays Never going down")
    test.assertEqual(1, ListEditing.StepCount(0, 1))
    test.assertEqual(9999, ListEditing.StepCount(9999, 1))
    test.assertEqual(6, ListEditing.StepCount("5", 1), "from the text in the box")
end)

test.test("a wheel step on a Limit row goes down to 0 (Never)", function()
    test.assertEqual(1, ListEditing.StepCount(2, -1, "limit"))
    test.assertEqual(0, ListEditing.StepCount(1, -1, "limit"))
    test.assertEqual(0, ListEditing.StepCount(0, -1, "limit"), "and stops there")
    test.assertEqual(1, ListEditing.StepCount(0, 1, "limit"))
    test.assertEqual(0, ListEditing.StepCount(1, -1, "carry") - 1, "Carry still stops at 1")
end)
