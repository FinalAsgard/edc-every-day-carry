local test = require("tests.test_helper")

local addon = test.newAddon("Core/SettingsModel.lua")
local SettingsModel = addon.SettingsModel

local DEFAULTS = {
    buttonInRestedAreas = true,
    openWhenShort = true,
    bagOutlines = true,
    cornerMarkers = true,
    soundOnAutoOpen = false,
    minimapShown = true,
    locked = false,
    windowScale = 1,
}

test.test("settings start at the PRD's defaults", function()
    local settings = {}
    local model = SettingsModel.Create(settings)

    local key, value
    for key, value in pairs(DEFAULTS) do
        test.assertEqual(value, model:Get(key), key)
    end
    test.assertEqual(nil, model:Get("windowPosition"), "the position starts unset")
    test.assertEqual("table", type(settings.minimapIcon))
end)

test.test("saved settings are kept", function()
    local model = SettingsModel.Create({ openWhenShort = false, windowScale = 1.25, windowPosition = { x = 10, y = 20 } })

    test.assertFalse(model:Get("openWhenShort"))
    test.assertEqual(1.25, model:Get("windowScale"))
    test.assertEqual(10, model:Get("windowPosition").x)
end)

test.test("invalid saved settings are reset to their defaults", function()
    local model = SettingsModel.Create({
        openWhenShort = "yes",
        windowScale = "big",
        windowPosition = { x = "left" },
        minimapIcon = 4,
        locked = 0,
    })

    test.assertTrue(model:Get("openWhenShort"))
    test.assertEqual(1, model:Get("windowScale"))
    test.assertEqual(nil, model:Get("windowPosition"))
    test.assertEqual("table", type(model:Get("minimapIcon")))
    test.assertFalse(model:Get("locked"))
end)

test.test("a saved scale out of range is clamped", function()
    test.assertEqual(1.5, SettingsModel.Create({ windowScale = 9 }):Get("windowScale"))
    test.assertEqual(0.7, SettingsModel.Create({ windowScale = 0.1 }):Get("windowScale"))
end)

test.test("setting the scale clamps and rounds to hundredths", function()
    local model = SettingsModel.Create({})

    test.assertTrue(model:Set("windowScale", 1.123))
    test.assertEqual(1.12, model:Get("windowScale"))
    model:Set("windowScale", 3)
    test.assertEqual(1.5, model:Get("windowScale"))
    model:Set("windowScale", -1)
    test.assertEqual(0.7, model:Get("windowScale"))
end)

test.test("setting an invalid value is refused and changes nothing", function()
    local model = SettingsModel.Create({})

    local ok, reason = model:Set("bagOutlines", "off")
    test.assertEqual(nil, ok)
    test.assertContains(reason, "true or false")
    test.assertTrue(model:Get("bagOutlines"))

    ok, reason = model:Set("windowScale", 0 / 0)
    test.assertEqual(nil, ok)
    test.assertEqual(1, model:Get("windowScale"))

    ok, reason = model:Set("noSuchSetting", true)
    test.assertEqual(nil, ok)
    test.assertContains(reason, "unknown setting")
end)

test.test("the window position can be set and cleared", function()
    local model = SettingsModel.Create({})

    test.assertTrue(model:Set("windowPosition", { x = 100, y = 200, extra = true }))
    test.assertEqual(100, model:Get("windowPosition").x)
    test.assertEqual(nil, model:Get("windowPosition").extra)
    test.assertTrue(model:Set("windowPosition", nil))
    test.assertEqual(nil, model:Get("windowPosition"))
    test.assertEqual(nil, (model:Set("windowPosition", { x = 1 })))
end)

test.test("listeners hear each change, and a failing one doesn't stop the rest", function()
    local model = SettingsModel.Create({})
    local heard = {}
    model:OnChange(function()
        error("broken listener")
    end)
    model:OnChange(function(key, value)
        table.insert(heard, key .. "=" .. tostring(value))
    end)

    model:Set("locked", true)
    model:Set("locked", "nope")

    test.assertEqual("locked=true", table.concat(heard, ","))
end)

test.test("the settings page lists each section's settings in order", function()
    local sections = SettingsModel.Sections()
    local names = {}
    local index, entry
    for index = 1, #sections do
        local keys = {}
        for entry = 1, #sections[index].entries do
            table.insert(keys, sections[index].entries[entry].key)
        end
        table.insert(names, sections[index].label .. ": " .. table.concat(keys, ","))
    end

    test.assertEqual(
        "Kit check: buttonInRestedAreas,openWhenShort,soundOnAutoOpen,quotes,errands | Bags: bagOutlines,cornerMarkers | " ..
            "Window: minimapShown,locked",
        table.concat(names, " | ")
    )
end)

test.test("Quote when moving out is stored per character, on by default; the rest stay shared", function()
    local shared, main, alt = {}, {}, {}
    local onMain = SettingsModel.Create(shared, main)
    local onAlt = SettingsModel.Create(shared, alt)
    test.assertEqual(true, onMain:Get("quotes"))
    onMain:Set("quotes", false)
    test.assertEqual(false, main.quotes)
    test.assertEqual(nil, shared.quotes, "not in the account-wide settings")
    test.assertEqual(true, onAlt:Get("quotes"), "the alt keeps its own")
    onMain:Set("locked", true)
    test.assertEqual(true, SettingsModel.Create(shared, {}):Get("locked"), "account-wide settings are shared")
end)
