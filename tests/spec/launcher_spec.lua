local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon(
    "Core/Persistence.lua",
    "Core/SettingsModel.lua",
    "Core/WindowModel.lua",
    "Core/Requirement.lua",
    "Core/ListEditing.lua",
    "Core/EditableList.lua",
    "Core/CarrySummary.lua",
    "Core/Library.lua",
    "Core/ActiveRequirements.lua",
    "Core/CarryState.lua",
    "Core/LauncherState.lua",
    "Adapters/Theme.lua",
    "Adapters/EdcWindow.lua",
    "Adapters/LauncherButton.lua",
    "Adapters/Probes.lua"
)

local function carry(itemID, count)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = false, anyRank = false }
end

-- The window and the launcher over one character; `world.rest.resting`
-- is what IsResting answers.
local function newWorld(options)
    options = options or {}
    local rest = { resting = options.resting == true }
    local environment = FakeFrames.install({
        IsResting = function()
            return rest.resting
        end,
    })
    environment.UIParent.GetCenter = function()
        return 800, 450
    end
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.aria.baseList = options.base or {}
    local settings = addon.SettingsModel.Create(options.saved or {})
    local state = addon.CarryState.Create({
        base = database.characters.aria.baseList,
        library = addon.Library.Create(database),
        characterKey = "aria",
    })
    local window = addon.EdcWindow.Create({
        environment = environment,
        settings = settings,
        model = addon.WindowModel.Create(),
    })
    local launcher = addon.LauncherButton.Create({
        environment = environment,
        settings = settings,
        state = state,
        window = window,
    })
    launcher:Start()
    return { environment = environment, rest = rest, settings = settings, state = state, window = window,
        launcher = launcher, button = launcher.button }
end

local function click(widget)
    widget.scripts.OnClick(widget, "LeftButton")
end

-- Runs the window's grow/fold animation for `seconds`.
local function animate(world, seconds)
    world.window.animator.scripts.OnUpdate(world.window.animator, seconds)
end

-- Rest changes, as the game reports them.
local function setResting(world, resting)
    world.rest.resting = resting
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "PLAYER_UPDATE_RESTING")
end

test.test("the button shows at login in a rested area, and on walking in; it hides on leaving", function()
    local world = newWorld({ resting = true })
    test.assertTrue(world.button:IsShown(), "at login or reload while resting")

    setResting(world, false)
    test.assertFalse(world.button:IsShown())
    setResting(world, true)
    test.assertTrue(world.button:IsShown(), "walking in or hearthing")
    test.assertEqual("PLAYER_UPDATE_RESTING", world.launcher.events[1].event)
end)

test.test("it listens for rest changes and loading screens", function()
    local world = newWorld()
    local registered = world.launcher.eventFrame.events or {}
    test.assertTrue(registered.PLAYER_UPDATE_RESTING)
    test.assertTrue(registered.PLAYER_ENTERING_WORLD)
end)

test.test("clicking it opens the Kit check on its spot; the icon folds it back", function()
    local world = newWorld({ resting = true })

    click(world.button)
    animate(world, 1)

    test.assertTrue(world.window:IsShown())
    test.assertFalse(world.window.model:IsExpanded(), "always the compact Kit check")
    test.assertFalse(world.button:IsShown(), "never both shown once it's open")
    local spot = world.window:IconSpot()
    local point = world.button.points[1]
    test.assertEqual(spot.x, point[4])
    test.assertEqual(spot.y, point[5])

    click(world.window.icon)
    animate(world, 1)
    test.assertFalse(world.window:IsShown())
    test.assertTrue(world.button:IsShown(), "back into the button")
end)

test.test("outside a rested area the icon just closes the window", function()
    local world = newWorld({ resting = false })
    world.window:Toggle()

    click(world.window.icon)

    test.assertFalse(world.window:IsShown())
    test.assertFalse(world.button:IsShown())
end)

test.test("✕ puts the button away until the next rested area", function()
    local world = newWorld({ resting = true })
    click(world.button)

    click(world.window.closeButton)

    test.assertFalse(world.window:IsShown())
    test.assertFalse(world.button:IsShown())
    setResting(world, true)
    test.assertFalse(world.button:IsShown(), "still the same rested area")
    setResting(world, false)
    setResting(world, true)
    test.assertTrue(world.button:IsShown(), "the next rest entry brings it back")
end)

test.test("leaving rest with the window open keeps the window; folding then just closes it", function()
    local world = newWorld({ resting = true })
    click(world.button)
    setResting(world, false)

    test.assertTrue(world.window:IsShown())
    click(world.window.icon)
    test.assertFalse(world.button:IsShown())
end)

test.test("dragging the button moves the window, the spot is saved, and lock stops it", function()
    local world = newWorld({ resting = true })
    world.button.GetCenter = function()
        return 300, 200
    end
    world.button.scripts.OnDragStart(world.button)
    world.button.scripts.OnDragStop(world.button)

    local spot = world.settings:Get("windowPosition")
    test.assertEqual(300, spot.x)
    test.assertEqual(200, spot.y)
    test.assertEqual(300, world.window:IconSpot().x, "the window follows")

    world.settings:Set("locked", true)
    world.button.GetCenter = function()
        return 10, 10
    end
    world.button.scripts.OnDragStart(world.button)
    world.button.scripts.OnDragStop(world.button)
    test.assertEqual(300, world.settings:Get("windowPosition").x, "locked: no move")
end)

test.test("it sits on the saved spot at the window's scale", function()
    local world = newWorld({ resting = true, saved = { windowPosition = { x = 400, y = 300 }, windowScale = 1.25 } })
    local point = world.button.points[1]
    test.assertEqual(400 / 1.25, point[4])
    test.assertEqual(300 / 1.25, point[5])
    test.assertEqual(1.25, world.button:GetScale())
end)

test.test("it glows while something is short and folded, and updates when bags change", function()
    local world = newWorld({ resting = true, base = { carry(100, 2) } })
    test.assertTrue(world.button.glow:IsShown(), "short: glowing")

    world.state:SetCounts({ [100] = 2 })
    test.assertFalse(world.button.glow:IsShown(), "squared away: no glow")

    world.state:SetCounts({ [100] = 5 })
    test.assertTrue(world.button.glow:IsShown(), "over a limit: glowing")
end)

test.test("the tooltip shows the counts, or Squared away", function()
    local world = newWorld({ resting = true, base = { carry(100, 2), carry(200, 1) } })
    local shown = {}
    world.environment.GameTooltip = {
        SetOwner = function() end,
        SetText = function(_, text)
            shown = { text }
        end,
        AddLine = function(_, text)
            table.insert(shown, text)
        end,
        Show = function() end,
        Hide = function() end,
    }
    world.state:SetCounts({ [200] = 3 })

    world.button.scripts.OnEnter(world.button)
    test.assertEqual("EDC – Kit check", shown[1])
    test.assertEqual("1 short · 1 to leave behind", shown[2])

    world.state:SetCounts({ [100] = 2, [200] = 1 })
    test.assertEqual("Squared away", shown[2], "an open tooltip follows the bags")
end)

test.test("the Button in rested areas setting hides and shows it; /edc still works", function()
    local world = newWorld({ resting = true })
    world.settings:Set("buttonInRestedAreas", false)
    test.assertFalse(world.button:IsShown())
    test.assertTrue(world.window:Toggle(), "/edc opens the window")
    click(world.window.icon)
    test.assertFalse(world.button:IsShown(), "folding with the setting off just closes")
    world.settings:Set("buttonInRestedAreas", true)
    test.assertTrue(world.button:IsShown())
end)

test.test("/edc probe rest reports the button's state and the last rest events", function()
    local world = newWorld({ resting = true })
    addon.launcher = world.launcher
    setResting(world, false)

    local lines = table.concat(addon.Probes.Rest(world.environment), "\n")

    test.assertContains(lines, "Launcher: hidden")
    test.assertContains(lines, "resting false")
    test.assertContains(lines, "Last rest events: PLAYER_UPDATE_RESTING (not resting), start (resting)")
    addon.launcher = nil
end)

test.test("the window grows from the icon's spot at its real scale, easing into place", function()
    local world = newWorld({ resting = true, saved = { windowPosition = { x = 400, y = 300 } } })
    local EdcWindow = addon.EdcWindow

    click(world.button)
    local frame = world.window.frame
    test.assertEqual(EdcWindow.ANIMATION_FROM, frame:GetScale(), "starts small")
    test.assertEqual(0, frame.alpha)
    local function iconSpot()
        local point = frame.points[1]
        return addon.WindowModel.IconPosition(point[4], point[5], frame:GetScale())
    end
    test.assertTrue(math.abs(iconSpot().x - 400) < 1e-9, "the icon stays on the spot")

    animate(world, EdcWindow.GROW_SECONDS / 2)
    local halfway = frame:GetScale()
    test.assertTrue(halfway > 0.5 + EdcWindow.ANIMATION_FROM / 2, "eased out: past halfway at half time")
    test.assertEqual(1, frame.alpha, "solid early")
    test.assertTrue(math.abs(iconSpot().y - 300) < 1e-9, "still on the spot")
    test.assertTrue(world.button:IsShown(), "the button stays while it grows")

    animate(world, EdcWindow.GROW_SECONDS)
    test.assertEqual(1, frame:GetScale(), "its own scale, no snap")
    test.assertFalse(world.button:IsShown(), "then the button goes")
    test.assertEqual(nil, world.window.animating)
end)

test.test("folding shrinks the window into the button, fading at the end, then hides it", function()
    local world = newWorld({ resting = true })
    click(world.button)
    animate(world, 1)
    local frame = world.window.frame

    click(world.window.icon)
    test.assertTrue(world.button:IsShown(), "the button is back first")
    animate(world, addon.EdcWindow.FOLD_SECONDS / 2)
    test.assertTrue(frame:GetScale() > 0.5, "eased in: still large at half time")
    test.assertTrue(frame.alpha > 0.8, "barely fading yet")
    test.assertTrue(world.window:IsShown())
    animate(world, 1)
    test.assertFalse(world.window:IsShown())
    test.assertEqual(1, frame:GetScale(), "reset for next time")
    test.assertEqual(1, frame.alpha)
end)

test.test("closing mid-grow resets the window", function()
    local world = newWorld({ resting = true })
    click(world.button)
    animate(world, 0.05)
    world.window:Toggle()
    test.assertEqual(nil, world.window.animating)
    test.assertEqual(1, world.window.frame:GetScale())
end)

-- Runs the button's frame updates for `seconds`.
local function advance(world, seconds)
    world.button.scripts.OnUpdate(world.button, seconds)
end

test.test("the button fades in on entering rest and fades out on leaving", function()
    local world = newWorld({ resting = false })
    setResting(world, true)
    test.assertTrue(world.button:IsShown())
    test.assertEqual(0, world.button.alpha, "starts clear")
    advance(world, addon.LauncherButton.FADE_SECONDS / 2)
    test.assertEqual(0.5, world.button.alpha)
    advance(world, 1)
    test.assertEqual(1, world.button.alpha)

    setResting(world, false)
    test.assertTrue(world.button:IsShown(), "still fading out")
    advance(world, addon.LauncherButton.FADE_SECONDS / 2)
    test.assertEqual(0.5, world.button.alpha)
    advance(world, 1)
    test.assertFalse(world.button:IsShown(), "hidden once clear")
end)

test.test("the button stays until the window has grown into place; folding brings it back first", function()
    local world = newWorld({ resting = true })
    advance(world, 1)
    test.assertEqual("DIALOG", world.button.strata, "above the window")
    local finish
    world.window.Animate = function(_, grow, done)
        finish = { grow = grow, done = done }
    end

    click(world.button)
    test.assertTrue(finish.grow)
    test.assertTrue(world.window:IsShown())
    test.assertTrue(world.button:IsShown(), "still there while the window grows")
    advance(world, 1)
    test.assertEqual(1, world.button.alpha, "fully, not fading")
    finish.done()
    test.assertFalse(world.button:IsShown(), "gone once the window is in place")

    click(world.window.icon)
    test.assertFalse(finish.grow)
    test.assertTrue(world.button:IsShown(), "back first")
    test.assertEqual(1, world.button.alpha, "fully, at once")
    test.assertTrue(world.window:IsShown(), "then the window folds away")
    finish.done()
    test.assertFalse(world.window:IsShown())
    test.assertTrue(world.button:IsShown())
end)

test.test("the glow is the soft halo texture, sized around the button", function()
    local world = newWorld({ resting = true })
    test.assertEqual(addon.Theme.TEXTURES.glow, world.button.glow.texture)
    test.assertEqual(addon.LauncherButton.GLOW_SIZE, world.button.glow.width)
end)
