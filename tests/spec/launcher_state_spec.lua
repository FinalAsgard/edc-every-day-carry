local test = require("tests.test_helper")

local addon = test.newAddon("Core/LauncherState.lua")
local LauncherState = addon.LauncherState

local function facts(overrides)
    local value = { enabled = true, resting = true, windowOpen = false, short = 0, over = 0 }
    local key, setting
    for key, setting in pairs(overrides or {}) do
        value[key] = setting
    end
    return value
end

test.test("the button shows in a rested area while the window is folded", function()
    test.assertTrue(LauncherState.Evaluate(facts()).shown)
    test.assertFalse(LauncherState.Evaluate(facts({ resting = false })).shown, "not outside rest")
    test.assertFalse(LauncherState.Evaluate(facts({ windowOpen = true })).shown, "never with the window")
    test.assertFalse(LauncherState.Evaluate(facts({ excluded = true })).shown, "not in an excluded place")
    test.assertFalse(LauncherState.Evaluate(facts({ enabled = false })).shown, "not with the setting off")
end)

test.test("it glows only while something is short or over and the button shows", function()
    test.assertFalse(LauncherState.Evaluate(facts()).glow, "nothing wrong, no glow")
    test.assertTrue(LauncherState.Evaluate(facts({ short = 2 })).glow)
    test.assertTrue(LauncherState.Evaluate(facts({ over = 1 })).glow)
    test.assertFalse(LauncherState.Evaluate(facts({ short = 2, windowOpen = true })).glow, "not while open")
    test.assertFalse(LauncherState.Evaluate(facts({ short = 2, resting = false })).glow)
end)

test.test("Supply work at the open bank or mailbox glows the button even when the kit is squared away", function()
    test.assertTrue(LauncherState.Evaluate(facts({ supplyJob = true })).glow)
    test.assertFalse(LauncherState.Evaluate(facts({ supplyJob = false })).glow)
    test.assertFalse(LauncherState.Evaluate(facts({ supplyJob = nil })).glow)
    test.assertFalse(LauncherState.Evaluate(facts({ supplyJob = true, windowOpen = true })).glow, "not while open")
    test.assertFalse(LauncherState.Evaluate(facts({ supplyJob = true, resting = false })).glow, "not unshown")
    test.assertFalse(LauncherState.Evaluate(facts({ supplyJob = true, excluded = true })).glow)
    test.assertEqual("Squared away", LauncherState.Evaluate(facts({ supplyJob = true })).lines[2],
        "the counts are the kit's only")
end)

test.test("the tooltip names the add-on, then the counts or Squared away", function()
    local lines = LauncherState.Evaluate(facts({ short = 2, over = 1 })).lines
    test.assertEqual("EDC – Kit check", lines[1])
    test.assertEqual("2 short · 1 to leave behind", lines[2])
    test.assertEqual("3 short", LauncherState.CountsText(3, 0))
    test.assertEqual("1 to leave behind", LauncherState.CountsText(0, 1))
    test.assertEqual("Squared away", LauncherState.Evaluate(facts()).lines[2])
end)

test.test("the tooltip's title names the selected profile when there is one", function()
    local LauncherState = addon.LauncherState
    test.assertEqual("EDC – Kit check · Questing", LauncherState.Evaluate({ profile = "Questing" }).lines[1])
    test.assertEqual("EDC – Kit check", LauncherState.Evaluate({}).lines[1])
end)
