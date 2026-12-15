local test = require("tests.test_helper")

local addon = test.newAddon("Core/Probe.lua")

test.test("a bare probe lists its topics", function()
    local probe = addon.Probe.Create()
    probe:Register("client", "the client", function()
        return {}
    end)
    probe:Register("bags", "the bags", function()
        return {}
    end)

    local lines = probe:Lines("")

    test.assertContains(lines[1], "Probe topics (read-only):")
    test.assertEqual("  /edc probe client - the client", lines[2])
    test.assertEqual("  /edc probe bags - the bags", lines[3])
end)

test.test("a topic prints its lines", function()
    local probe = addon.Probe.Create()
    probe:Register("client", "the client", function()
        return { "Client: WoW Forever", "Build: 1.0" }
    end)

    local lines = probe:Lines(" CLIENT ")

    test.assertContains(lines[1], "Probe: client")
    test.assertEqual("  Client: WoW Forever", lines[2])
    test.assertEqual("  Build: 1.0", lines[3])
end)

test.test("an unknown topic says so and lists the topics", function()
    local probe = addon.Probe.Create()
    probe:Register("client", "the client", function()
        return {}
    end)

    local lines = probe:Lines("weather")

    test.assertContains(lines[1], "Unknown probe topic 'weather'.")
    test.assertContains(lines[2], "Probe topics")
end)

test.test("a failing topic is reported, not thrown", function()
    local probe = addon.Probe.Create()
    probe:Register("broken", "fails", function()
        error("no such API", 0)
    end)

    local lines = probe:Lines("broken")

    test.assertEqual("  The probe failed: no such API", lines[2])
end)

test.test("a topic gets what follows its name", function()
    local probe = addon.Probe.Create()
    local received
    probe:Register("item", "an item", function(arguments)
        received = arguments
        return {}
    end)

    probe:Lines("  item  210930  210931 ")

    test.assertEqual("210930  210931", received)
end)

