local test = require("tests.test_helper")

local addon = test.newAddon("Core/CommandRouter.lua")
local CommandRouter = addon.CommandRouter

local function newRouter()
    local output = {}
    local router = CommandRouter.Create(function(message)
        table.insert(output, message)
    end)
    return router, output
end

test.test("input is split into a lower-case command and its arguments", function()
    local command, arguments = CommandRouter.Parse("  PROBE   Client  extra ")
    test.assertEqual("probe", command)
    test.assertEqual("Client  extra", arguments)

    command, arguments = CommandRouter.Parse(nil)
    test.assertEqual("", command)
    test.assertEqual("", arguments)
end)

test.test("each command runs with its arguments", function()
    local router = newRouter()
    local ran = {}
    router:Register("settings", "open the settings", function(arguments)
        table.insert(ran, "settings:" .. arguments)
    end)
    router:Register("probe", "report", function(arguments)
        table.insert(ran, "probe:" .. arguments)
    end)

    test.assertTrue(router:Execute("settings"))
    test.assertTrue(router:Execute("Probe client"))
    test.assertEqual("settings:,probe:client", table.concat(ran, ","))
end)

test.test("empty input runs the default command", function()
    local router = newRouter()
    local toggles = 0
    router:SetDefault("open or close the window", function()
        toggles = toggles + 1
    end)

    test.assertTrue(router:Execute(""))
    test.assertTrue(router:Execute("   "))
    test.assertEqual(2, toggles)
end)

test.test("an unknown command says so and points at help", function()
    local router, output = newRouter()

    test.assertFalse(router:Execute("dance"))
    test.assertEqual(1, #output)
    test.assertContains(output[1], "Unknown command 'dance'")
    test.assertContains(output[1], "/edc help")
end)

test.test("help lists the default and every command, one per line", function()
    local router, output = newRouter()
    router:SetDefault("open or close the window", function() end)
    router:Register("help", "list the commands", function() end)
    router:Register("settings", "open the settings", function() end)

    router:PrintHelp()

    test.assertContains(output[1], "[EDC]")
    test.assertContains(output[1], "Commands:")
    test.assertEqual("  /edc - open or close the window", output[2])
    test.assertEqual("  /edc help - list the commands", output[3])
    test.assertEqual("  /edc settings - open the settings", output[4])
end)

test.test("registering a command twice replaces it without listing it twice", function()
    local router = newRouter()
    local which
    router:Register("help", "first", function()
        which = "first"
    end)
    router:Register("HELP", "second", function()
        which = "second"
    end)

    router:Execute("help")
    test.assertEqual("second", which)
    test.assertEqual(2, #router:HelpLines())
end)

test.test("unusable registrations are refused", function()
    local router = newRouter()
    test.assertFalse(router:Register("", "x", function() end))
    test.assertFalse(router:Register("x", "x", nil))
end)

test.test("hidden commands run but stay out of help", function()
    local messages = {}
    local router = addon.CommandRouter.Create(function(message)
        table.insert(messages, message)
    end)
    local ran = false
    router:Register("open", "open it", function() end)
    router:Register("probe", "secret", function()
        ran = true
    end, { hidden = true })

    local help = table.concat(router:HelpLines(), "\n")
    test.assertContains(help, "open it")
    test.assertEqual(nil, string.find(help, "probe", 1, true))
    test.assertTrue(router:Execute("probe"))
    test.assertTrue(ran)
end)
