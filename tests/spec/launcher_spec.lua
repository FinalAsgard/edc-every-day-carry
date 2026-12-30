local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon(
    "Core/Profiles.lua",
    "Core/Ignores.lua",
    "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua",
    "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua",
    "Core/SettingsModel.lua",
    "Core/WindowModel.lua",
    "Core/Requirement.lua",
    "Core/ListEditing.lua",
    "Core/EditableList.lua",
    "Core/CarrySummary.lua",
    "Core/Library.lua",
    "Core/ActiveRequirements.lua",
    "Core/CarryState.lua",
    "Core/SupplyPlan.lua",
    "Core/SupplyGroups.lua",
    "Core/LauncherState.lua",
    "Core/AutoOpenPolicy.lua",
    "Core/PlaceJobs.lua",
    "Core/Exclusions.lua",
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
    local timers = {}
    local environment = FakeFrames.install({
        IsResting = function()
            return rest.resting
        end,
        -- The buffs on the player, by spell ID.
        C_UnitAuras = {
            GetPlayerAuraBySpellID = function(spellId)
                return rest.auras ~= nil and rest.auras[spellId] or nil
            end,
        },
        -- Timers wait until a spec runs them.
        C_Timer = {
            After = function(_, callback)
                table.insert(timers, callback)
            end,
        },
        InCombatLockdown = function()
            return rest.combat == true
        end,
        IsInInstance = function()
            return rest.instance == true
        end,
        GetRealZoneText = function()
            return rest.zone or "Stormwind City"
        end,
        GetSubZoneText = function()
            return rest.subzone or "Trade District"
        end,
        PlaySound = function(sound)
            rest.sounds = (rest.sounds or 0) + 1
        end,
        SendMailNameEditBox = options.mailBox,
    })
    environment.UIParent.GetCenter = function()
        return 800, 450
    end
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.aria.characterList = options.base or {}
    local settings = addon.SettingsModel.Create(options.saved or {})
    local state = addon.CarryState.Create({
        base = database.characters.aria.characterList,
        library = addon.Library.Create(database),
        characterKey = "aria",
    })
    local window = addon.EdcWindow.Create({
        environment = environment,
        settings = settings,
        model = addon.WindowModel.Create(),
    })
    local clock = { now = 5000 }
    local exclusions = addon.Exclusions.Create({})
    local launcher = addon.LauncherButton.Create({
        environment = environment,
        settings = settings,
        state = state,
        window = window,
        exclusions = exclusions,
        supplyJob = options.supplyJob,
        now = function()
            return clock.now
        end,
    })
    launcher:Start()
    return { environment = environment, rest = rest, settings = settings, state = state, window = window,
        launcher = launcher, button = launcher.button, timers = timers, clock = clock,
        exclusions = exclusions }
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

test.test("resting in a sleeping bag doesn't count: no button, no auto-open, until back in town", function()
    local world = newWorld({ resting = true })
    test.assertTrue(world.button:IsShown())
    local camp = addon.LauncherButton.CAMP_AURAS[1]

    -- Lying down in the bag: the game reports the buff, maybe before rest.
    world.rest.auras = { [camp] = { name = "Resting" } }
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "UNIT_AURA", "player")
    test.assertFalse(world.launcher.resting)
    test.assertContains(table.concat(world.launcher:ProbeLines(), "\n"), "camping true")
    setResting(world, true)
    test.assertFalse(world.launcher.resting, "still camping")

    -- Another unit's buffs, or one that changes nothing, are ignored.
    local events = #world.launcher.events
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "UNIT_AURA", "target")
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "UNIT_AURA", "player")
    test.assertEqual(events, #world.launcher.events)

    -- Getting up in a town (the bag's buff goes) counts again.
    world.rest.auras = nil
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "UNIT_AURA", "player")
    test.assertTrue(world.launcher.resting)
end)

test.test("the sleeping bag shows by buff index on clients without GetPlayerAuraBySpellID", function()
    local world = newWorld({ resting = true })
    local camp = addon.LauncherButton.CAMP_AURAS[1]
    world.environment.C_UnitAuras = {
        GetAuraDataByIndex = function(_, index)
            return ({ { spellId = 2481 }, { spellId = camp } })[index]
        end,
    }
    test.assertTrue(world.launcher:IsCamping())
    world.environment.C_UnitAuras = nil
    world.environment.UnitBuff = function(_, index)
        if index == 1 then
            return "Resting", 133662, 0, nil, 0, 0, "player", false, false, camp
        end
    end
    test.assertTrue(world.launcher:IsCamping())
    world.environment.UnitBuff = nil
    test.assertFalse(world.launcher:IsCamping(), "without an aura API, never camping")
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

test.test("✕ closes the window and the button stays in a rested area", function()
    local world = newWorld({ resting = true })
    click(world.button)

    click(world.window.closeButton)

    test.assertFalse(world.window:IsShown())
    test.assertTrue(world.button:IsShown(), "always there in a rested area")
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

test.test("a short bank never pulses the button or counts as short: the button follows the Kit only (#178)", function()
    local world = newWorld({ resting = true, base = { carry(100, 2) } })
    world.state:SetCounts({ [100] = 2 })
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 10)
    world.state:SetSource(200, "vendor")
    world.state:Character().bank = { seenAt = 1, counts = { [200] = 4 } }
    world.state:Changed()
    test.assertFalse(world.button.glow:IsShown(), "a complete Kit with a short bank: no pulse")
    local short, over = world.launcher:Counts()
    test.assertEqual(0, short)
    test.assertEqual(0, over)
    test.assertEqual("Squared away", addon.LauncherState.CountsText(short, over), "the hover text says so")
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
    test.assertEqual("EDC – Kit check · Custom", shown[1], "the title names the profile")
    test.assertEqual("1 short · 1 to leave behind", shown[2])

    world.state:SetCounts({ [100] = 2, [200] = 1 })
    test.assertEqual("Squared away", shown[2], "an open tooltip follows the bags")

    world.state:SelectProfile(world.state:CreateProfile("Questing"))
    test.assertEqual("EDC – Kit check · Questing", shown[1], "and follows a profile switch")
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
    test.assertEqual("HIGH", world.button.strata, "one step above the window")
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


local function runTimers(world)
    local pending = world.timers
    local index
    for index = 1, #pending do
        local callback = table.remove(pending, 1)
        callback()
    end
end

local function shortWorld(options)
    options = options or {}
    options.base = { carry(100, 2) }
    return newWorld(options)
end

test.test("entering rest while short opens the Kit check by itself, a moment later", function()
    local world = shortWorld()
    setResting(world, true)
    test.assertFalse(world.window:IsShown(), "not at once: the bags are counted first")
    runTimers(world)
    test.assertTrue(world.window:IsShown())
    test.assertFalse(world.window.model:IsExpanded(), "always the compact Kit check")
    test.assertEqual(nil, world.rest.sounds, "no sound unless it's on")
end)

test.test("squared away, it doesn't open; only the button shows", function()
    local world = newWorld()
    setResting(world, true)
    runTimers(world)
    test.assertFalse(world.window:IsShown())
    test.assertTrue(world.button:IsShown())
end)

test.test("with Open when something's short off it never opens by itself; the button glows", function()
    local world = shortWorld({ saved = { openWhenShort = false } })
    setResting(world, true)
    runTimers(world)
    test.assertFalse(world.window:IsShown())
    test.assertTrue(world.button.glow:IsShown())
end)

test.test("in combat it waits, then opens when combat ends if still resting and short", function()
    local world = shortWorld()
    world.rest.combat = true
    setResting(world, true)
    runTimers(world)
    test.assertFalse(world.window:IsShown())
    world.rest.combat = false
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "PLAYER_REGEN_ENABLED")
    test.assertTrue(world.window:IsShown())
end)

test.test("never inside an instance", function()
    local world = shortWorld()
    world.rest.instance = true
    setResting(world, true)
    runTimers(world)
    test.assertFalse(world.window:IsShown())
end)

test.test("after a dismissal it stays shut for 10 minutes, or until 2+ minutes away", function()
    local world = shortWorld()
    setResting(world, true)
    runTimers(world)
    world.window:Hide("close")
    setResting(world, false)
    world.clock.now = world.clock.now + 60
    setResting(world, true)
    runTimers(world)
    test.assertFalse(world.window:IsShown(), "1 minute away: still suppressed")

    setResting(world, false)
    world.clock.now = world.clock.now + 121
    setResting(world, true)
    runTimers(world)
    test.assertTrue(world.window:IsShown(), "over 2 minutes away: it opens again")
end)

test.test("the sound plays only when it opens by itself, and only when enabled", function()
    local world = shortWorld({ saved = { soundOnAutoOpen = true } })
    setResting(world, true)
    runTimers(world)
    test.assertEqual(1, world.rest.sounds)
    world.window:Hide("toggle")
    world.window:Toggle()
    test.assertEqual(1, world.rest.sounds, "not for a manual open")
end)

test.test("in an excluded place: no opening by itself and no button", function()
    local world = shortWorld()
    world.exclusions:Add("Stormwind City", "Trade District")
    setResting(world, true)
    runTimers(world)
    test.assertFalse(world.window:IsShown())
    test.assertFalse(world.button:IsShown())
    test.assertFalse(world.launcher:CanFold(), "nothing to fold into there")

    world.rest.subzone = "Old Town"
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "ZONE_CHANGED")
    test.assertTrue(world.button:IsShown(), "the rest of the zone isn't excluded")
    test.assertTrue(world.button.glow:IsShown())
end)

test.test("/edc probe rest reports the auto-open state", function()
    local world = shortWorld()
    addon.launcher = world.launcher
    world.exclusions:Add("Stormwind City", nil)
    local lines = table.concat(addon.Probes.Rest(world.environment), "\n")
    test.assertContains(lines, "Auto-open: setting true")
    test.assertContains(lines, "excluded true (Stormwind City / Trade District)")
    addon.launcher = nil
end)

test.test("Moving out with no button to fold into shrinks the window away, then hands over", function()
    local world = newWorld({ resting = true })
    world.launcher:Open()
    animate(world, 1)
    local handed = false
    world.window:ShrinkAway(function()
        handed = true
    end)
    test.assertFalse(world.button:IsShown(), "the button doesn't come back while it shrinks")
    animate(world, 1)
    test.assertFalse(world.window:IsShown())
    test.assertTrue(handed, "then the quote card")
end)

test.test("after the quote, the button is still there in a rested area", function()
    local world = newWorld({ resting = true })
    world.launcher:Open()
    animate(world, 1)
    local handed = false
    world.window:Fold(function()
        handed = true
    end)
    animate(world, 1)
    test.assertTrue(handed)
    test.assertFalse(world.window:IsShown())
    test.assertTrue(world.button:IsShown(), "it stays")
end)

test.test("presence follows the button and the window, and tells listeners when it changes", function()
    local world = newWorld({ resting = false })
    local heard = {}
    world.launcher:OnPresenceChange(function(present)
        table.insert(heard, present)
    end)
    test.assertFalse(world.launcher:IsPresent(), "outside rest, window closed")
    setResting(world, true)
    test.assertTrue(world.launcher:IsPresent(), "the button")
    world.launcher:Open()
    animate(world, 1)
    test.assertTrue(world.launcher:IsPresent(), "the window")
    setResting(world, false)
    world.window:Hide("close")
    test.assertFalse(world.launcher:IsPresent())
    test.assertEqual("true,false", table.concat({ tostring(heard[1]), tostring(heard[#heard]) }, ","))
end)

test.test("right-click hides the button until the next rest entry", function()
    local world = newWorld({ resting = true })
    world.button.scripts.OnClick(world.button, "RightButton")
    test.assertFalse(world.button:IsShown())
    test.assertFalse(world.window:IsShown(), "it doesn't open the window")
    test.assertFalse(world.launcher:CanFold(), "nothing to fold into while it's away")
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "ZONE_CHANGED")
    test.assertFalse(world.button:IsShown(), "a new subzone in the same rest doesn't bring it back")
    setResting(world, false)
    setResting(world, true)
    test.assertTrue(world.button:IsShown(), "the next rested area does")
end)

test.test("the tooltip says how to hide it", function()
    local world = newWorld({ resting = true })
    test.assertEqual("Right-click to hide until your next rested area", world.launcher:Evaluate().lines[3])
end)

test.test("after a right-click, opening the window by command brings everything back to normal", function()
    local world = newWorld({ resting = true })
    world.button.scripts.OnClick(world.button, "RightButton")
    world.window:Toggle()
    test.assertTrue(world.launcher:CanFold(), "there's a button to fold into again")
    world.window:StepDown()
    animate(world, 1)
    test.assertFalse(world.window:IsShown())
    test.assertTrue(world.button:IsShown(), "folded back into the button")
end)

test.test("opening a town window with a job opens the folded Kit check, skipping the quiet period", function()
    local world = shortWorld()
    setResting(world, true)
    runTimers(world)
    world.window:Hide("close")
    test.assertFalse(world.window:IsShown())
    test.assertTrue(world.launcher.policy:IsSuppressed(), "the 10-minute quiet period is running")

    test.assertFalse(world.launcher:TryPlaceOpen(false), "no job there: nothing opens")
    test.assertFalse(world.window:IsShown())
    test.assertTrue(world.launcher:TryPlaceOpen(true))
    test.assertTrue(world.window:IsShown(), "opens despite the quiet period")
end)

test.test("a town window never opens the Kit check in combat, unfolded or with the settings off", function()
    local world = shortWorld({ saved = { openWhenShort = false } })
    setResting(world, true)
    runTimers(world)
    test.assertFalse(world.launcher:TryPlaceOpen(true), "Open when something's short is off")

    world.settings:Set("openWhenShort", true)
    world.rest.combat = true
    test.assertFalse(world.launcher:TryPlaceOpen(true), "in combat")
    world.rest.combat = false

    world.settings:Set("buttonInRestedAreas", false)
    test.assertFalse(world.launcher:TryPlaceOpen(true), "no launcher button")
    world.settings:Set("buttonInRestedAreas", true)

    setResting(world, false)
    test.assertFalse(world.launcher:TryPlaceOpen(true), "not folded: the button isn't there")
end)

-- CodeRabbit on PR #126: the open letter's credit decides the Supply glow, so
-- a recipient edit or an attachment change works it out again.
test.test("the Supply glow follows the letter: its attachments and its recipient", function()
    local job = { value = true }
    local hooks = {}
    local box = { HookScript = function(_, name, handler)
        hooks[name] = handler
    end }
    local world = newWorld({ resting = true, mailBox = box, supplyJob = function()
        return job.value
    end })
    test.assertTrue(world.button.glow:IsShown(), "Supply work: glowing")
    test.assertTrue(world.launcher.eventFrame.events.MAIL_SEND_INFO_UPDATE, "listens for attachment changes")

    job.value = false
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "MAIL_SEND_INFO_UPDATE")
    test.assertFalse(world.button.glow:IsShown(), "the attachments cover it: no glow")

    job.value = true
    hooks.OnTextChanged(box)
    test.assertTrue(world.button.glow:IsShown(), "another recipient: the bags are Supply work again")
end)

test.test("storage-only work at the place does not glow the button (#178)", function()
    -- The Supply callback reports no work when only storage work is open.
    local world = newWorld({ resting = true, supplyJob = function()
        return false
    end })
    test.assertFalse(world.button.glow:IsShown(), "storage work alone: no glow")
end)

test.test("the To box is hooked at the mailbox when it wasn't there at the start, and only once", function()
    local world = newWorld({ resting = true })
    local hooked = 0
    world.environment.SendMailNameEditBox = { HookScript = function()
        hooked = hooked + 1
    end }
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "MAIL_SHOW")
    world.launcher.eventFrame.scripts.OnEvent(world.launcher.eventFrame, "MAIL_SHOW")
    test.assertEqual(1, hooked)
end)
