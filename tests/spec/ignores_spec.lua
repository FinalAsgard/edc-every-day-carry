local test = require("tests.test_helper")

local addon = test.newAddon("Core/Ignores.lua")
local Ignores = addon.Ignores

local function entry(itemID, count)
    return { itemID = itemID, mode = "carry", count = count or 1, allowExtras = false, anyRank = false }
end

test.test("ignore and unignore an item on one list", function()
    local aria = {}
    test.assertTrue(Ignores.Ignore(aria, "list1", 100, 0))
    test.assertTrue(Ignores.IsIgnored(aria, "list1", 100))
    test.assertFalse(Ignores.IsIgnored(aria, "list2", 100), "only on that list")
    test.assertFalse(Ignores.IsIgnored(aria, "list1", 200))
    Ignores.Unignore(aria, "list1", 100)
    test.assertFalse(Ignores.IsIgnored(aria, "list1", 100))
    test.assertEqual(0, #Ignores.Ignored(aria))
end)

test.test("every list can have ignores, the character's own included, but there must be a list", function()
    local aria = {}
    test.assertTrue(Ignores.Ignore(aria, Ignores.CHARACTER, 100, 0))
    test.assertTrue(Ignores.IsIgnored(aria, Ignores.CHARACTER, 100))
    test.assertEqual("no list", select(2, Ignores.Ignore(aria, nil, 100, 0)))
    test.assertEqual(1, #Ignores.Ignored(aria))
end)

test.test("an ignore set while carried is locked; one set while not carried isn't", function()
    local aria = {}
    Ignores.Ignore(aria, "universal", 100, 0)
    Ignores.Ignore(aria, "universal", 200, 3)
    local ignored = Ignores.Ignored(aria)
    test.assertEqual(2, #ignored)
    test.assertEqual(100, ignored[1].itemID)
    test.assertFalse(ignored[1].locked)
    test.assertTrue(ignored[2].locked)
end)

test.test("picking the item up clears an unlocked ignore; a locked one stays", function()
    local aria = {}
    Ignores.Ignore(aria, "universal", 100, 0)
    Ignores.Ignore(aria, "list1", 200, 2)

    local cleared = Ignores.OnCarriedCounts(aria, { [300] = 1 })
    test.assertEqual(0, #cleared, "nothing ignored was picked up")
    cleared = Ignores.OnCarriedCounts(aria, { [100] = 1, [200] = 2 })

    test.assertEqual(1, #cleared)
    test.assertEqual(100, cleared[1].itemID)
    test.assertFalse(Ignores.IsIgnored(aria, "universal", 100))
    test.assertTrue(Ignores.IsIgnored(aria, "list1", 200))
end)

test.test("Filter leaves out only that list's ignored items", function()
    local aria = {}
    Ignores.Ignore(aria, "list1", 100, 0)
    local entries = { entry(100), entry(200) }

    local kept = Ignores.Filter(entries, aria, "list1")
    test.assertEqual(1, #kept)
    test.assertEqual(200, kept[1].itemID)
    test.assertEqual(2, #entries, "the list itself is untouched")
    test.assertEqual(entries, Ignores.Filter(entries, aria, "list2"), "another list keeps everything")
    test.assertEqual(entries, Ignores.Filter(entries, nil, "list1"), "no character, no ignores")
end)
