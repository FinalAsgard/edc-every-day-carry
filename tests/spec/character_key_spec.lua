local test = require("tests.test_helper")

local addon = test.newAddon("Core/CharacterKey.lua")
local CharacterKey = addon.CharacterKey

local FOREVER = { twoPartNames = true }
local RETAIL = { twoPartNames = false }

local CASES = {
    {
        name = "a Forever two-part name",
        rules = FOREVER,
        input = { "Aria Stormwind" },
        key = "aria stormwind",
        display = "Aria Stormwind",
    },
    {
        name = "a Forever name with stray spacing",
        rules = FOREVER,
        input = { "  Aria   Stormwind " },
        key = "aria stormwind",
        display = "Aria Stormwind",
    },
    {
        name = "a Forever name ignores any realm",
        rules = FOREVER,
        input = { "Aria Stormwind", "Somewhere" },
        key = "aria stormwind",
        display = "Aria Stormwind",
    },
    {
        name = "a Forever name in another case",
        rules = FOREVER,
        input = { "ARIA stormWIND" },
        key = "aria stormwind",
        display = "ARIA stormWIND",
    },
    {
        name = "a Retail name and realm",
        rules = RETAIL,
        input = { "Thrall", "Area 52" },
        key = "thrall-area52",
        display = "Thrall-Area52",
    },
    {
        name = "a Retail name with accented letters",
        rules = RETAIL,
        input = { "Ëlrón", "Argent Dawn" },
        key = "ëlrón-argentdawn",
        display = "Ëlrón-ArgentDawn",
    },
    {
        name = "a Retail name with stray spaces",
        rules = RETAIL,
        input = { " Thr all ", "Area52" },
        key = "thrall-area52",
        display = "Thrall-Area52",
    },
}

local index
for index = 1, #CASES do
    local case = CASES[index]
    test.test("character key for " .. case.name, function()
        local key, display = CharacterKey.Build(case.rules, case.input[1], case.input[2])
        test.assertEqual(case.key, key)
        test.assertEqual(case.display, display)
    end)
end

test.test("the same Retail name on two realms gives two keys", function()
    local first = CharacterKey.Build(RETAIL, "Thrall", "Area 52")
    local second = CharacterKey.Build(RETAIL, "Thrall", "Stormrage")
    test.assertTrue(first ~= second, "keys differ")
end)

test.test("character key refuses unusable names", function()
    test.assertEqual(nil, CharacterKey.Build(FOREVER, nil))
    test.assertEqual(nil, CharacterKey.Build(FOREVER, "   "))
    test.assertEqual(nil, CharacterKey.Build(RETAIL, "Thrall", nil))
    test.assertEqual(nil, CharacterKey.Build(RETAIL, "Thrall", " "))
    test.assertEqual(nil, CharacterKey.Build(RETAIL, "", "Area 52"))
    test.assertEqual(nil, CharacterKey.Build(RETAIL, 42, "Area 52"))
end)
