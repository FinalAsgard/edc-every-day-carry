local test = require("tests.test_helper")

local addon = test.newAddon("Core/WindowModel.lua")
local WindowModel = addon.WindowModel

test.test("the window starts compact on the Kit check", function()
    local model = WindowModel.Create()
    test.assertFalse(model:IsExpanded())
    test.assertEqual("EDC – Kit check", model:Title())
end)

test.test("the edit toggle switches views in place", function()
    local model = WindowModel.Create()
    model:ToggleView()
    test.assertTrue(model:IsExpanded())
    test.assertEqual("EDC – Loadouts", model:Title())
    model:ToggleView()
    test.assertFalse(model:IsExpanded())
end)

test.test("showing a page expands the window on it", function()
    local model = WindowModel.Create()

    test.assertTrue(model:ShowPage("settings"))
    test.assertTrue(model:IsExpanded())
    test.assertEqual("EDC – Settings", model:Title())
    test.assertTrue(model:ShowPage("library"))
    test.assertEqual("EDC – Loadouts", model:Title())
    test.assertFalse(model:ShowPage("nowhere"))
    test.assertEqual("library", model.page)
end)

test.test("the side panel lists its pages with Field Manual and Settings at the bottom", function()
    local labels = {}
    local index
    for index = 1, #WindowModel.PAGES do
        table.insert(labels, WindowModel.PAGES[index].label)
    end
    test.assertEqual("Base loadout,Mission profiles,My lists,Library,Manage storage,Field Manual,Settings", table.concat(labels, ","))
    test.assertTrue(WindowModel.PAGES[6].bottom)
    test.assertTrue(WindowModel.PAGES[7].bottom)
    test.assertEqual("Settings", WindowModel.PAGES[7].label, "the Field Manual sits directly above Settings (#173)")
end)

test.test("the Dev build's titles carry its own short name", function()
    local dev = test.newAddonNamed("EveryDayCarryDev", "Core/WindowModel.lua")
    test.assertEqual("EDC Dev – Kit check", dev.WindowModel.Create():Title())
end)

test.test("the saved spot is the icon's, at any scale", function()
    local scales = { 0.7, 1, 1.5 }
    local index
    for index = 1, #scales do
        local scale = scales[index]
        local left, top = WindowModel.FrameOffset({ x = 300, y = 500 }, scale)
        local position = WindowModel.IconPosition(left, top, scale)
        test.assertTrue(math.abs(position.x - 300) < 1e-9, "x at scale " .. scale)
        test.assertTrue(math.abs(position.y - 500) < 1e-9, "y at scale " .. scale)
    end
    test.assertEqual(nil, WindowModel.FrameOffset(nil, 1))
end)

test.test("a saved spot too far out for the scale gives no offset", function()
    test.assertEqual(nil, WindowModel.FrameOffset({ x = 1.7e308, y = 500 }, 0.7))
    test.assertEqual(nil, WindowModel.FrameOffset({ x = 300, y = 500 }, 0))
end)

test.test("the frame sits up and to the left of the icon", function()
    local left, top = WindowModel.FrameOffset({ x = 300, y = 500 }, 1)
    test.assertEqual(300 - WindowModel.ICON_X, left)
    test.assertEqual(500 + WindowModel.ICON_Y, top)
end)

test.test("the corner's scale comes from the cursor's distance to the icon", function()
    local spot = { x = 100, y = 500 }
    -- 380 x 300 frame: the corner is 350 across and 270 down from the icon.
    test.assertEqual(1, WindowModel.ScaleForCorner(spot, 450, 230, 380, 300))
    test.assertEqual(2, WindowModel.ScaleForCorner(spot, 800, 230, 380, 300), "the farther direction wins")
    test.assertEqual(2, WindowModel.ScaleForCorner(spot, 450, -40, 380, 300))
end)
