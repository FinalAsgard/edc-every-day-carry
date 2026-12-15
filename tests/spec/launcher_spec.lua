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

    test.assertTrue(world.window:IsShown())
    test.assertFalse(world.window.model:IsExpanded(), "always the compact Kit check")
    test.assertFalse(world.button:IsShown(), "never both shown")
    local spot = world.window:IconSpot()
    local point = world.button.points[1]
    test.assertEqual(spot.x, point[4])
    test.assertEqual(spot.y, point[5])

    click(world.window.icon)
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

test.test("the window grows out of the button and only hides once the fold animation ends", function()
    local world = newWorld({ resting = true })
    click(world.button)
    local played, scripts = {}, {}
    -- An animation that records each setter's arguments in `calls`.
    local function animation()
        local calls = {}
        return setmetatable({ calls = calls }, { __index = function(_, key)
            return function(_, a, b)
                calls[key] = { a, b }
            end
        end })
    end
    local group = {
        CreateAnimation = function()
            return animation()
        end,
        SetScript = function(_, name, handler)
            scripts[name] = handler
        end,
        Stop = function() end,
        Play = function(self)
            table.insert(played, self.scale.calls.SetScaleTo[1])
        end,
    }
    world.window.frame.CreateAnimationGroup = function()
        return group
    end

    click(world.window.icon)

    test.assertEqual(addon.EdcWindow.ANIMATION_FROM, played[1], "folds down toward the button")
    test.assertEqual("TOPLEFT", group.scale.calls.SetOrigin[1], "anchored at the icon")
    test.assertEqual("IN", group.scale.calls.SetSmoothing[1], "folding eases in")
    test.assertEqual(addon.EdcWindow.FOLD_SECONDS - addon.EdcWindow.FADE_SECONDS,
        group.alpha.calls.SetStartDelay[1], "it fades only at the end of folding")
    test.assertTrue(world.window:IsShown(), "still shown while folding")
    scripts.OnFinished()
    test.assertFalse(world.window:IsShown())
    test.assertTrue(world.button:IsShown())

    click(world.button)
    test.assertEqual(1, played[2], "grows back to full size")
    test.assertEqual("OUT", group.scale.calls.SetSmoothing[1], "growing eases out, settling into place")
    test.assertEqual(addon.EdcWindow.GROW_SECONDS, group.scale.calls.SetDuration[1])
    test.assertEqual(0, group.alpha.calls.SetStartDelay[1], "solid early when opening")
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
