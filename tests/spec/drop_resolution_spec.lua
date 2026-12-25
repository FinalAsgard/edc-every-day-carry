local test = require("tests.test_helper")

local addon = test.newAddon("Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/ListEditing.lua", "Core/DropResolution.lua")
local DropResolution = addon.DropResolution

local function carry(itemID)
    return { itemID = itemID, mode = "carry", count = 1, allowExtras = false, anyRank = false }
end

test.test("a new item dropped on a row asks whether to add or replace", function()
    local entries = { carry(100), carry(200) }

    test.assertEqual("ask", DropResolution.Resolve(entries, 200, 300))
end)

test.test("an item already on the list is a duplicate, with the row to flash", function()
    local entries = { carry(100), carry(200), carry(300) }

    local outcome, index = DropResolution.Resolve(entries, 100, 300)
    test.assertEqual("duplicate", outcome)
    test.assertEqual(3, index)
end)

test.test("dropping a row's own item on it is a duplicate too", function()
    local entries = { carry(100), carry(200) }

    local outcome, index = DropResolution.Resolve(entries, 200, 200)
    test.assertEqual("duplicate", outcome)
    test.assertEqual(2, index)
end)

test.test("a row with no item on the list just adds", function()
    local entries = { carry(100) }

    test.assertEqual("add", DropResolution.Resolve(entries, nil, 300))
    test.assertEqual("add", DropResolution.Resolve(entries, 999, 300), "the row's item is gone")
end)

test.test("resolving changes nothing", function()
    local entries = { carry(100), carry(200) }

    DropResolution.Resolve(entries, 100, 300)
    DropResolution.Resolve(entries, 100, 200)
    test.assertEqual(2, #entries)
    test.assertEqual(100, entries[1].itemID)
    test.assertEqual(200, entries[2].itemID)
end)
