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

test.test("the window layers like a normal panel: MEDIUM, raised on click and when opened", function()
    local window = newWindow()
    window:Show()
    test.assertEqual("MEDIUM", window.frame.strata, "the bank and bags can cover it")
    test.assertTrue(window.frame.toplevel, "clicking it brings it to the front")
    test.assertEqual(1, window.frame.raised, "opening it brings it to the front")
    window:Show()
    test.assertEqual(1, window.frame.raised, "not again while already open")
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

-- The game's Escape: hides every shown frame named in UISpecialFrames.
local function pressEscape(environment)
    local closed = false
    local index
    for index = 1, #environment.UISpecialFrames do
        local frame = environment[environment.UISpecialFrames[index]]
        if frame ~= nil and frame:IsShown() then
            frame:Hide()
            if frame.scripts.OnHide ~= nil then
                frame.scripts.OnHide(frame)
            end
            closed = true
        end
    end
    return closed
end

test.test("on the Kit check the close button and the icon close the window", function()
    local window, environment = newWindow()
    window:Show()
    click(window.closeButton)
    test.assertFalse(window:IsShown())

    window:Show()
    click(window.icon)
    test.assertFalse(window:IsShown())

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
    test.assertEqual(nil, string.find(shown, "Scale", 1, true), "no scale slider: the corner grip resizes")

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

-- Shows the window with its top-left at (100, 400) in frame units, so the
-- icon sits at ((100 + 30) * scale, (400 - 30) * scale).
local function placed(saved)
    local window, environment, settings = newWindow(saved)
    window:Show()
    window.frame.left, window.frame.top = 100, 400
    return window, environment, settings
end

test.test("dragging the bottom-right corner scales the window around its icon", function()
    local window, environment, settings = placed()
    -- The corner is 350 across and 270 down from the icon (380 x 300 frame).
    environment.GetCursorPosition = function()
        return 130 + 350 * 1.2, 370 - 270 * 1.2
    end

    window.resizeGrip.scripts.OnMouseDown(window.resizeGrip, "LeftButton")
    test.assertEqual(130, settings:Get("windowPosition").x, "the icon's spot is pinned")
    test.assertEqual(370, settings:Get("windowPosition").y)
    window.resizeGrip.scripts.OnUpdate(window.resizeGrip, 0.016)

    test.assertEqual(1.2, settings:Get("windowScale"))
    test.assertEqual(1.2, window.frame.scale)
    local point = window.frame.points[1]
    test.assertEqual(130 / 1.2 - 30, point[4])
    test.assertEqual(370 / 1.2 + 30, point[5])

    window.resizeGrip.scripts.OnMouseUp(window.resizeGrip, "LeftButton")
    test.assertEqual(nil, window.resizeGrip.scripts.OnUpdate)
end)

test.test("the corner grip stays within the scale limits", function()
    local window, environment, settings = placed()
    environment.GetCursorPosition = function()
        return 5000, -5000
    end
    window.resizeGrip.scripts.OnMouseDown(window.resizeGrip, "LeftButton")
    window.resizeGrip.scripts.OnMouseUp(window.resizeGrip, "LeftButton")
    test.assertEqual(1.5, settings:Get("windowScale"))

    environment.GetCursorPosition = function()
        return 0, 1000
    end
    window.resizeGrip.scripts.OnMouseDown(window.resizeGrip, "LeftButton")
    window.resizeGrip.scripts.OnMouseUp(window.resizeGrip, "LeftButton")
    test.assertEqual(0.7, settings:Get("windowScale"))
end)

test.test("a locked window can't be resized, and hiding it ends a resize", function()
    local window, environment, settings = placed({ locked = true })
    environment.GetCursorPosition = function()
        return 130 + 350 * 1.2, 370 - 270 * 1.2
    end
    window.resizeGrip.scripts.OnMouseDown(window.resizeGrip, "LeftButton")
    test.assertEqual(nil, window.resizeGrip.scripts.OnUpdate)
    test.assertEqual(1, settings:Get("windowScale"))

    settings:Set("locked", false)
    window.resizeGrip.scripts.OnMouseDown(window.resizeGrip, "LeftButton")
    window:Hide()
    window.frame.scripts.OnHide(window.frame)
    test.assertEqual(nil, window.resizeGrip.scripts.OnUpdate)
    test.assertFalse(window.resizing)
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

test.test("the crosshair icon steps down: Settings to the Kit check, then folded away", function()
    local window, environment = newWindow()
    window:OpenSettings()
    test.assertTrue(window.expanded:IsVisible())

    click(window.icon)
    test.assertTrue(window:IsShown())
    test.assertFalse(window.expanded:IsVisible())
    test.assertContains(window.title.text, "KIT CHECK")
    test.assertEqual(380, window.frame.width)

    click(window.icon)
    test.assertFalse(window:IsShown())
end)

test.test("opening with the toggle always shows the Kit check", function()
    local window = newWindow()
    window:OpenSettings()
    window:Hide()

    test.assertTrue(window:Toggle())
    test.assertFalse(window.expanded:IsVisible())
    test.assertContains(window.title.text, "KIT CHECK")

    window:ToggleView()
    window:Hide()
    window:Toggle()
    test.assertFalse(window.expanded:IsVisible(), "an expanded editor also reopens compact")
end)

test.test("on the expanded window ✕ goes back to the Kit check, and says so", function()
    local window, environment = newWindow()
    environment.GameTooltip = {
        SetOwner = function() end,
        SetText = function(self, text)
            self.text = text
        end,
        Show = function() end,
        Hide = function() end,
    }
    window:OpenSettings()
    window.closeButton.scripts.OnEnter(window.closeButton)
    test.assertEqual("Back to Kit check", environment.GameTooltip.text)

    click(window.closeButton)
    test.assertTrue(window:IsShown())
    test.assertFalse(window.expanded:IsVisible())
    test.assertContains(window.title.text, "KIT CHECK")
    window.closeButton.scripts.OnEnter(window.closeButton)
    test.assertEqual("Close", environment.GameTooltip.text)

    click(window.closeButton)
    test.assertFalse(window:IsShown())
end)

test.test("the gradient draws above the window's fill", function()
    local window = newWindow()
    window:Show()

    test.assertEqual("BACKGROUND", window.sweep.layer)
    test.assertTrue(window.sweep.sublevel > window.fill.sublevel)
end)

test.test("Escape steps down like ✕: the expanded window to the Kit check, then closed", function()
    local window, environment = newWindow()
    window:OpenSettings()
    test.assertFalse(environment.UISpecialFrames[1] == window.frameName, "the window itself isn't listed")

    test.assertTrue(pressEscape(environment))
    test.assertTrue(window:IsShown())
    test.assertFalse(window.expanded:IsVisible())
    test.assertContains(window.title.text, "KIT CHECK")

    test.assertTrue(pressEscape(environment))
    test.assertFalse(window:IsShown())
    test.assertFalse(pressEscape(environment), "with the window closed, Escape falls through to the game")
end)

test.test("hiding the stand-in only with its parent (Alt-Z) isn't an Escape", function()
    local window = newWindow()
    window:OpenSettings()

    window.escape.scripts.OnHide(window.escape)

    test.assertTrue(window.expanded:IsVisible())
end)

test.test("closing the window any other way takes the Escape stand-in with it", function()
    local window = newWindow()
    window:Show()
    test.assertTrue(window.escape:IsShown())

    click(window.closeButton)
    test.assertFalse(window.escape:IsShown())
    window:Toggle()
    test.assertTrue(window.escape:IsShown())
end)
