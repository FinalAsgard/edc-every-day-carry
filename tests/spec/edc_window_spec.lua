local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local function newWindow(saved)
    local addon = test.newAddon(
        "Core/SettingsModel.lua",
        "Core/WindowModel.lua",
        "Adapters/Theme.lua",
        "Adapters/EdcWindow.lua"
    )
    local environment = FakeFrames.install({})
    local settings = addon.SettingsModel.Create(saved or {})
    local window = addon.EdcWindow.Create({
        environment = environment,
        settings = settings,
        model = addon.WindowModel.Create(),
        version = "1.2.3",
        subtitle = function()
            return "Aria Stormwind"
        end,
    })
    return window, environment, settings, addon
end

local function click(widget, mouseButton)
    widget.scripts.OnClick(widget, mouseButton or "LeftButton")
end

local function texts(window, environment)
    return table.concat(FakeFrames.visibleTexts(environment, window.frame), "\n")
end

test.test("the window toggles open and closed", function()
    local window = newWindow()

    test.assertFalse(window:IsShown())
    test.assertTrue(window:Toggle())
    test.assertTrue(window:IsShown())
    test.assertFalse(window:Toggle())
    test.assertFalse(window:IsShown())
end)

test.test("the window opens compact, titled for the Kit check, with the character", function()
    local window, environment = newWindow()
    window:Show()

    test.assertContains(window.title.text, "EDC")
    test.assertContains(window.title.text, "KIT CHECK")
    test.assertEqual("Aria Stormwind", window.subtitle.text)
    test.assertEqual(380, window.frame.width)
    test.assertContains(texts(window, environment), "Nothing to check yet")
    test.assertFalse(window.expanded:IsVisible())
end)

test.test("the edit button switches between compact and expanded in place", function()
    local window, environment = newWindow()
    window:Show()
    local pointsBefore = window.frame.points[1]

    click(window.editButton)

    test.assertEqual(900, window.frame.width)
    test.assertContains(window.title.text, "LOADOUTS")
    test.assertTrue(window.expanded:IsVisible())
    test.assertFalse(window.compactHost:IsVisible())
    test.assertTrue(window.editButton.isPressed)
    test.assertEqual(pointsBefore, window.frame.points[1], "the frame keeps its anchor")
    local shown = texts(window, environment)
    test.assertContains(shown, "Base loadout")
    test.assertContains(shown, "My lists")
    test.assertContains(shown, "Library")
    test.assertContains(shown, "Settings")
    test.assertContains(shown, "EDC v1.2.3")

    click(window.editButton)
    test.assertEqual(380, window.frame.width)
    test.assertFalse(window.editButton.isPressed)
end)

test.test("the close button, the icon and Escape all close the window", function()
    local window, environment = newWindow()
    window:Show()
    click(window.closeButton)
    test.assertFalse(window:IsShown())

    window:Show()
    click(window.icon)
    test.assertFalse(window:IsShown())

    test.assertEqual(window.frameName, environment.UISpecialFrames[1])
    test.assertEqual(window.frame, environment[window.frameName])
end)

test.test("the gear opens the Settings page, which edits the settings", function()
    local window, environment, settings = newWindow()
    window:Show()

    click(window.settingsButton)

    test.assertContains(window.title.text, "SETTINGS")
    test.assertTrue(window.pages.settings:IsVisible())
    test.assertFalse(window.pages.base:IsVisible())
    local shown = texts(window, environment)
    test.assertContains(shown, "Button in rested areas")
    test.assertContains(shown, "Minimap button")
    test.assertContains(shown, "100%")

    click(window.switches.bagOutlines)
    test.assertFalse(settings:Get("bagOutlines"))
    test.assertFalse(window.switches.bagOutlines.on)
    click(window.switches.bagOutlines)
    test.assertTrue(settings:Get("bagOutlines"))
end)

test.test("the side panel switches pages", function()
    local window = newWindow()
    window:OpenSettings()

    click(window.navButtons.library)

    test.assertTrue(window.pages.library:IsVisible())
    test.assertFalse(window.pages.settings:IsVisible())
    test.assertTrue(window.navButtons.library.fill.shown)
    test.assertFalse(window.navButtons.settings.fill.shown)
end)

test.test("the scale slider sets the scale and the window keeps its icon's spot", function()
    local window, _, settings = newWindow({ windowPosition = { x = 300, y = 500 } })
    window:OpenSettings()

    window.scaleSlider.scripts.OnValueChanged(window.scaleSlider, 125, true)

    test.assertEqual(1.25, settings:Get("windowScale"))
    test.assertEqual(1.25, window.frame.scale)
    test.assertEqual("125%", window.scaleSlider.readout.text)
    local point = window.frame.points[1]
    test.assertEqual("TOPLEFT", point[1])
    test.assertEqual("BOTTOMLEFT", point[3])
    test.assertEqual(300 / 1.25 - 30, point[4])
    test.assertEqual(500 / 1.25 + 30, point[5])
end)

test.test("dragging saves the icon's spot", function()
    local window, _, settings = newWindow({ windowScale = 1.5 })
    window:Show()

    window.frame.scripts.OnDragStart(window.frame)
    test.assertTrue(window.frame.moving)
    window.frame.left, window.frame.top = 100, 400
    window.frame.scripts.OnDragStop(window.frame)

    local position = settings:Get("windowPosition")
    test.assertEqual((100 + 30) * 1.5, position.x)
    test.assertEqual((400 - 30) * 1.5, position.y)
    test.assertFalse(window.frame.moving)
end)

test.test("closing the window mid-drag ends the drag and saves the spot", function()
    local window, _, settings = newWindow()
    window:Show()

    window.frame.scripts.OnDragStart(window.frame)
    window.frame.left, window.frame.top = 200, 600
    window.frame.scripts.OnHide(window.frame)

    test.assertFalse(window.frame.moving)
    test.assertEqual(230, settings:Get("windowPosition").x)
    test.assertEqual(570, settings:Get("windowPosition").y)
end)

test.test("a locked window can't be dragged", function()
    local window, _, settings = newWindow({ locked = true })
    window:Show()

    window.frame.scripts.OnDragStart(window.frame)
    test.assertEqual(nil, window.frame.moving)
    window.frame.scripts.OnDragStop(window.frame)
    test.assertEqual(nil, settings:Get("windowPosition"))
end)

test.test("the saved position and scale are applied when the window is built", function()
    local window = newWindow({ windowScale = 0.8, windowPosition = { x = 160, y = 320 } })
    window:Show()

    test.assertEqual(0.8, window.frame.scale)
    local point = window.frame.points[1]
    test.assertEqual(160 / 0.8 - 30, point[4])
    test.assertEqual(320 / 0.8 + 30, point[5])
end)

test.test("the header icon is the round 40px crosshair button", function()
    local window = newWindow()
    window:Show()

    test.assertEqual(40, window.icon.width)
    test.assertEqual(40, window.icon.height)
    local point = window.icon.points[1]
    test.assertEqual("CENTER", point[1])
    test.assertEqual("TOPLEFT", point[3])
    test.assertEqual(30, point[4])
    test.assertEqual(-30, point[5])
end)

test.test("a client without frames can't open the window, without errors", function()
    local window, environment = newWindow()
    environment.CreateFrame = nil

    test.assertFalse(window:Show())
    test.assertFalse(window:IsShown())
end)
