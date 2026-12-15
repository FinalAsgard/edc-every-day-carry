local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon("Adapters/Theme.lua")
local Theme = addon.Theme

test.test("the bundled fonts are loaded once, while the add-on loads", function()
    local environment = FakeFrames.install({})
    Theme.preloaded = nil

    local preloaded = Theme.Preload(environment)

    test.assertEqual(Theme.SAMPLE, preloaded.regular.fontString.text)
    test.assertEqual(Theme.SAMPLE, preloaded.semibold.fontString.text)
    test.assertTrue(Theme.Preload(environment) == preloaded, "only once")
    Theme.preloaded = nil
    test.assertEqual(nil, Theme.Preload({}), "no frames, nothing to load")
end)

test.test("refreshing fonts redraws every EDC text, keeping what it says", function()
    local environment = FakeFrames.install({})
    local frame = environment.CreateFrame("Frame")
    local label = Theme.Text(frame, "Lists", "regular", 12, "text")
    local blank = Theme.Text(frame, "", "semibold", 11, "label")
    local drawn = {}
    label.SetText = function(self, text)
        table.insert(drawn, text)
        self.text = text
    end

    Theme.RefreshFonts()

    test.assertEqual(",Lists", table.concat(drawn, ","), "cleared, then drawn again")
    test.assertEqual("Lists", label.text)
    test.assertEqual("", blank.text)
end)

test.test("the fonts probe reports each font and how many texts use them", function()
    local environment = FakeFrames.install({})
    Theme.preloaded = nil

    local lines = table.concat(Theme.FontReport(environment), "\n")

    test.assertContains(lines, "regular: SetFont ok")
    test.assertContains(lines, "semibold: SetFont ok")
    test.assertContains(lines, "EDC font strings:")
    Theme.preloaded = nil
end)
