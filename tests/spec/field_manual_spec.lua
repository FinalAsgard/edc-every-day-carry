local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local ORDER = { "About", "1. The Kit Check", "2. Change the items in your kit", "3. Mission Profiles",
    "4. Manage Storage", "5. My Lists and the Library", "6. Quick reference" }

local function newAddon()
    return test.newAddon("Core/FieldManual.lua", "Core/SettingsModel.lua", "Core/WindowModel.lua",
        "Adapters/Theme.lua", "Adapters/FieldManualPage.lua", "Adapters/EdcWindow.lua")
end

test.test("the Field Manual has every section in order, each with a title and blocks (#173)", function()
    local addon = newAddon()
    local sections = addon.FieldManual.SECTIONS
    test.assertEqual(#ORDER, #sections)
    local index
    for index = 1, #sections do
        test.assertEqual(ORDER[index], sections[index].title)
        test.assertTrue(#sections[index].blocks >= 1, sections[index].title .. " has blocks")
    end
    test.assertEqual(table.concat(ORDER, "|"), table.concat(addon.FieldManual.Titles(), "|"))
end)

test.test("the Field Manual text holds no Markdown markup (#173)", function()
    local addon = newAddon()
    local function check(text)
        test.assertEqual(nil, text:find("**", 1, true), text)
        test.assertEqual(nil, text:find("|", 1, true), text)
        test.assertEqual(nil, text:find("`", 1, true), text)
        test.assertEqual(nil, text:find("^#"), text)
    end
    local function items(list)
        local index
        for index = 1, #list do
            if type(list[index]) == "table" then
                check(list[index].text)
                items(list[index].items or {})
            else
                check(list[index])
            end
        end
    end
    local _, section, block
    for _, section in ipairs(addon.FieldManual.SECTIONS) do
        check(section.title)
        for _, block in ipairs(section.blocks) do
            if block.text ~= nil then
                check(block.text)
            elseif block.type == "table" then
                items(block.columns)
                local _, row
                for _, row in ipairs(block.rows) do
                    items(row)
                    test.assertEqual(#block.columns, #row, "every row fills its columns")
                end
            else
                items(block.items)
            end
        end
    end
end)

test.test("the Field Manual page sits above Settings and shows the text (#173)", function()
    local addon = newAddon()
    local environment = FakeFrames.install({})
    local window = addon.EdcWindow.Create({
        environment = environment,
        settings = addon.SettingsModel.Create({}),
        model = addon.WindowModel.Create(),
        version = "1.6.0",
        subtitle = function() return "" end,
    })
    window:Build()
    local manual = window.navButtons.manual
    test.assertEqual("Field Manual", manual.label.text)
    window:OpenPage("manual")
    test.assertTrue(window.pages.manual:IsShown())
    test.assertFalse(window.pages.settings:IsShown())
    local shown = table.concat(FakeFrames.visibleTexts(environment, window.frame), "\n")
    test.assertContains(shown, "EDC (Everyday Carry) makes sure that you leave town with the correct items.")
    test.assertContains(shown, "Attach for <name>")
    test.assertContains(shown, "6. Quick reference")
end)
