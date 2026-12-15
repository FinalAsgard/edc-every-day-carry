local test = require("tests.test_helper")

local addon = test.newAddon("Core/Lifecycle.lua")

local function newClient()
    local client = { messages = {}, loggedIn = false, events = {} }
    function client:CreateEventFrame()
        return {}
    end
    function client:SetEventHandler(_, handler)
        self.handler = handler
    end
    function client:RegisterEvent(_, eventName)
        self.events[eventName] = true
    end
    function client:IsLoggedIn()
        return self.loggedIn
    end
    function client:Print(message)
        table.insert(self.messages, message)
    end
    return client
end

test.test("lifecycle starts at login, once", function()
    local client = newClient()
    local starts = 0
    local lifecycle = addon.Lifecycle.Create(client, function()
        starts = starts + 1
        return true
    end)

    test.assertTrue(lifecycle:Start())
    test.assertTrue(client.events.ADDON_LOADED)
    test.assertTrue(client.events.PLAYER_LOGIN)
    test.assertTrue(client.events.PLAYER_ENTERING_WORLD)

    client.handler(nil, "ADDON_LOADED", "EveryDayCarry")
    test.assertEqual(0, starts, "not logged in yet")
    client.handler(nil, "PLAYER_LOGIN")
    client.handler(nil, "PLAYER_ENTERING_WORLD")
    test.assertEqual(1, starts)
    test.assertEqual(0, #client.messages)
end)

test.test("lifecycle starts on ADDON_LOADED when already logged in", function()
    local client = newClient()
    client.loggedIn = true
    local starts = 0
    local lifecycle = addon.Lifecycle.Create(client, function()
        starts = starts + 1
        return true
    end)
    lifecycle:Start()

    client.handler(nil, "ADDON_LOADED", "SomeOtherAddon")
    test.assertEqual(0, starts)
    client.handler(nil, "ADDON_LOADED", "EveryDayCarry")
    test.assertEqual(1, starts)
end)

test.test("a failed start is reported once and retried", function()
    local client = newClient()
    local attempts = 0
    local lifecycle = addon.Lifecycle.Create(client, function()
        attempts = attempts + 1
        if attempts < 3 then
            return false, "not yet"
        end
        return true
    end)
    lifecycle:Start()

    client.handler(nil, "PLAYER_LOGIN")
    client.handler(nil, "PLAYER_ENTERING_WORLD")
    client.handler(nil, "PLAYER_ENTERING_WORLD")
    client.handler(nil, "PLAYER_ENTERING_WORLD")

    test.assertEqual(3, attempts)
    test.assertEqual(1, #client.messages)
    test.assertContains(client.messages[1], "Saved data is unavailable (not yet).")
end)

test.test("a start that raises is reported, not thrown", function()
    local client = newClient()
    local lifecycle = addon.Lifecycle.Create(client, function()
        error("broken", 0)
    end)
    lifecycle:Start()

    client.handler(nil, "PLAYER_LOGIN")

    test.assertEqual(1, #client.messages)
    test.assertContains(client.messages[1], "(broken)")
end)
