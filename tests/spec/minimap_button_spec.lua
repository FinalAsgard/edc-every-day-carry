local test = require("tests.test_helper")

local function newBroker()
    local broker = { objects = {} }
    function broker:NewDataObject(name, data)
        self.objects[name] = data
        return data
    end
    return broker
end

local function newIcon()
    local icon = { registered = {}, shown = {} }
    function icon:Register(name, launcher, state)
        self.registered[name] = { launcher = launcher, state = state }
        self.shown[name] = not state.hide
    end
    function icon:Show(name)
        self.shown[name] = true
    end
    function icon:Hide(name)
        self.shown[name] = false
    end
    return icon
end

local function start(saved, libraries)
    local addon = test.newAddon("Core/SettingsModel.lua", "Adapters/Theme.lua", "Adapters/MinimapButton.lua")
    local settings = addon.SettingsModel.Create(saved or {})
    local broker, icon = newBroker(), newIcon()
    local registry = libraries or { ["LibDataBroker-1.1"] = broker, ["LibDBIcon-1.0"] = icon }
    local calls = {}
    local button = addon.MinimapButton.Create({
        environment = {
            LibStub = {
                GetLibrary = function(_, major)
                    return registry[major]
                end,
            },
        },
        settings = settings,
        toggle = function()
            table.insert(calls, "toggle")
        end,
        openSettings = function()
            table.insert(calls, "settings")
        end,
    })
    local started = button:Start()
    return started, broker, icon, settings, calls
end

test.test("the minimap button registers with LibDBIcon", function()
    local started, broker, icon = start()

    test.assertTrue(started)
    local launcher = broker.objects.EveryDayCarry
    test.assertEqual("launcher", launcher.type)
    test.assertEqual("EDC – Every Day Carry", launcher.label)
    test.assertTrue(icon.shown.EveryDayCarry)
end)

test.test("left-click toggles the window and right-click opens settings", function()
    local _, broker, _, _, calls = start()
    local launcher = broker.objects.EveryDayCarry

    launcher.OnClick(nil, "LeftButton")
    launcher.OnClick(nil, "RightButton")

    test.assertEqual("toggle,settings", table.concat(calls, ","))
end)

test.test("the Minimap button setting hides and shows it", function()
    local _, _, icon, settings = start()

    settings:Set("minimapShown", false)
    test.assertFalse(icon.shown.EveryDayCarry)
    test.assertTrue(settings:Get("minimapIcon").hide)

    settings:Set("minimapShown", true)
    test.assertTrue(icon.shown.EveryDayCarry)
    test.assertFalse(settings:Get("minimapIcon").hide)
end)

test.test("a hidden minimap button stays hidden after a reload", function()
    local _, _, icon = start({ minimapShown = false, minimapIcon = { minimapPos = 200 } })

    test.assertFalse(icon.shown.EveryDayCarry)
    test.assertEqual(200, icon.registered.EveryDayCarry.state.minimapPos)
end)

test.test("a damaged saved angle is dropped before LibDBIcon sees it", function()
    local _, _, icon = start({ minimapIcon = { minimapPos = {} } })

    test.assertEqual(nil, icon.registered.EveryDayCarry.state.minimapPos)
end)

test.test("the tooltip names EDC and both clicks", function()
    local _, broker = start()
    local lines = {}
    broker.objects.EveryDayCarry.OnTooltipShow({
        AddLine = function(_, text)
            table.insert(lines, text)
        end,
    })

    test.assertEqual("EDC – Every Day Carry", lines[1])
    test.assertContains(table.concat(lines, " "), "Right-click for settings")
end)

test.test("without LibDBIcon there's no minimap button and no error", function()
    local started = start(nil, { ["LibDataBroker-1.1"] = newBroker() })
    test.assertFalse(started)
end)
