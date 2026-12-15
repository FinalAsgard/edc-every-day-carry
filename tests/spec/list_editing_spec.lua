local test = require("tests.test_helper")

local addon = test.newAddon("Core/ListEditing.lua")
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

test.test("set mode moves a row between Carry and Limit and keeps its count", function()
    local entries = {}
    ListEditing.Add(entries, 100)
    ListEditing.SetCount(entries, 100, 12)
    entries[1].allowExtras = true

    test.assertTrue(ListEditing.SetMode(entries, 100, "limit"))
    test.assertEqual("limit", entries[1].mode)
    test.assertEqual(12, entries[1].count)
    test.assertFalse(entries[1].allowExtras, "extras only belong to Carry rows")

    test.assertTrue(ListEditing.SetMode(entries, 100, "carry"))
    test.assertEqual("carry", entries[1].mode)
    test.assertEqual(12, entries[1].count)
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
