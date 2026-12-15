local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local function newOptions(environment)
    local addon = test.newAddon("Adapters/AddonOptions.lua")
    local opened = 0
    local options = addon.AddonOptions.Create({
        environment = environment,
        open = function()
            opened = opened + 1
        end,
    })
    return options, function()
        return opened
    end
end

-- Every widget made on `panel`.
local function childrenOf(environment, panel)
    local children = {}
    local index
    for index = 1, #environment.frames do
        if environment.frames[index].parent == panel then
            table.insert(children, environment.frames[index])
        end
    end
    return children
end

test.test("the AddOns options entry is only a button that opens EDC's settings", function()
    local registered = {}
    local environment = FakeFrames.install({
        Settings = {
            RegisterCanvasLayoutCategory = function(frame, name)
                registered.frame, registered.name = frame, name
                return { name = name }
            end,
            RegisterAddOnCategory = function(category)
                registered.category = category
            end,
        },
    })
    local hidden
    environment.SettingsPanel = { name = "SettingsPanel" }
    environment.HideUIPanel = function(panel)
        hidden = panel
    end
    local options, opened = newOptions(environment)

    test.assertTrue(options:Register())

    test.assertEqual("EDC – Every Day Carry", registered.name)
    local children = childrenOf(environment, registered.frame)
    test.assertEqual(1, #children, "the panel holds one thing")
    test.assertEqual("Button", children[1].kind)
    test.assertEqual("Open EDC settings", children[1].text)

    children[1].scripts.OnClick(children[1])
    test.assertEqual(1, opened())
    test.assertEqual(environment.SettingsPanel, hidden, "the game's options close")
end)

test.test("the game's options close through their own Close when they have one", function()
    local environment = FakeFrames.install({
        Settings = {
            RegisterCanvasLayoutCategory = function(frame)
                return { frame = frame }
            end,
            RegisterAddOnCategory = function() end,
        },
    })
    local closed, hidden, skipped = 0, 0, nil
    environment.SettingsPanel = {
        Close = function(_, skipTransition)
            closed = closed + 1
            skipped = skipTransition
        end,
    }
    environment.HideUIPanel = function()
        hidden = hidden + 1
    end
    local options = newOptions(environment)
    options:Register()

    options.button.scripts.OnClick(options.button)

    test.assertEqual(1, closed)
    test.assertEqual(true, skipped, "the game menu isn't reopened behind EDC")
    test.assertEqual(0, hidden)
end)

test.test("older clients get an Interface Options panel", function()
    local added
    local environment = FakeFrames.install({
        InterfaceOptions_AddCategory = function(frame)
            added = frame
        end,
    })
    local options = newOptions(environment)

    test.assertTrue(options:Register())
    test.assertEqual("EDC – Every Day Carry", added.name)
end)

test.test("a client with no options API gets no entry and no error", function()
    local options = newOptions(FakeFrames.install({}))
    test.assertFalse(options:Register())
end)
