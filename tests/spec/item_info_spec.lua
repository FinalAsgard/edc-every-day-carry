local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon("Adapters/ItemInfo.lua")
local ItemInfo = addon.ItemInfo

test.test("a cached item gives its name and icon", function()
    local info = ItemInfo.Create(FakeFrames.install({
        C_Item = {
            GetItemInfo = function()
                return "Conjured Water", nil, 1, 5, 1, "Consumable", "Food & Drink", 20, "", 132794
            end,
        },
    }))

    local name, icon, loaded = info:Get(5350)

    test.assertEqual("Conjured Water", name)
    test.assertEqual(132794, icon)
    test.assertTrue(loaded)
end)

test.test("an item not loaded yet shows a placeholder, asks once, and announces its arrival", function()
    local requested = {}
    local environment = FakeFrames.install({
        C_Item = {
            GetItemInfo = function()
                return nil
            end,
            GetItemIconByID = function()
                return 134400
            end,
            RequestLoadItemDataByID = function(itemID)
                table.insert(requested, itemID)
            end,
        },
    })
    local info = ItemInfo.Create(environment)
    local arrived = {}
    info:OnLoaded(function(itemID)
        table.insert(arrived, itemID)
    end)

    local name, icon, loaded = info:Get(1234)
    info:Get(1234)

    test.assertEqual("Item #1234", name)
    test.assertEqual(134400, icon, "the icon is often known before the name")
    test.assertFalse(loaded)
    test.assertEqual("1234", table.concat(requested, ","))
    test.assertTrue(info.frame.events.GET_ITEM_INFO_RECEIVED)

    info.frame.scripts.OnEvent(info.frame, "GET_ITEM_INFO_RECEIVED", 9999, true)
    info.frame.scripts.OnEvent(info.frame, "GET_ITEM_INFO_RECEIVED", 1234, true)
    test.assertEqual("1234", table.concat(arrived, ","))
end)

test.test("without any item API the placeholder icon is the question mark", function()
    local _, icon = ItemInfo.Create(FakeFrames.install({})):Get(42)
    test.assertEqual(ItemInfo.PLACEHOLDER_ICON, icon)
end)

test.test("item IDs come out of links", function()
    test.assertEqual(2136, ItemInfo.IDFromLink("|cffffffff|Hitem:2136::::::::60:::::|h[Conjured Purified Water]|h|r"))
    test.assertEqual(2136, ItemInfo.IDFromLink("item:2136:0"))
    test.assertEqual(nil, ItemInfo.IDFromLink("|Hspell:133|h[Fireball]|h"))
    test.assertEqual(nil, ItemInfo.IDFromLink(nil))
end)
