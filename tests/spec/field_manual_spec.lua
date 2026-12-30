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

local function newManualWindow()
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
    return window, environment, addon
end

test.test("the Field Manual draws ✎, ✕ and ⋯ as EDC's icons, which Inter has no glyph for (#173)", function()
    local window, environment, addon = newManualWindow()
    window:OpenPage("manual")
    local shown = table.concat(FakeFrames.visibleTexts(environment, window.pages.manual), "\n")
    test.assertEqual(nil, shown:find("✎", 1, true))
    test.assertEqual(nil, shown:find("✕", 1, true))
    test.assertEqual(nil, shown:find("⋯", 1, true))
    test.assertContains(shown, "Click |T" .. addon.Theme.TEXTURES.pencil .. ":12:12:")
    test.assertContains(shown, "|t to go between the Kit Check and the editor.")
    test.assertContains(shown, "Push Escape or |T" .. addon.Theme.TEXTURES.close .. ":12:12:")
    test.assertContains(shown, "use the |T" .. addon.Theme.TEXTURES.more .. ":12:12:")
end)

test.test("✕ and the crosshair step back from the Field Manual like the other pages (#173)", function()
    local window = newManualWindow()
    window:OpenPage("manual")
    test.assertTrue(window.expanded:IsVisible())
    test.assertContains(window.title.text, "FIELD MANUAL")
    window.closeButton.scripts.OnClick(window.closeButton, "LeftButton")
    test.assertTrue(window:IsShown())
    test.assertFalse(window.expanded:IsVisible())
    test.assertContains(window.title.text, "KIT CHECK")
end)

test.test("the Field Manual scrolls by the wheel and the jump list, within its height (#173)", function()
    local window = newManualWindow()
    window:OpenPage("manual")
    local page = window.pages.manual.manual
    page.scroll.height = 400
    test.assertTrue(page.height > 400, "the manual is taller than the view")
    page.scroll.scripts.OnMouseWheel(page.scroll, -1)
    test.assertEqual(40, page.scroll.offset)
    page.scroll.scripts.OnMouseWheel(page.scroll, 5)
    test.assertEqual(0, page.scroll.offset, "not above the top")
    page.links[2].scripts.OnClick(page.links[2])
    test.assertEqual(page.starts[2] - 10, page.scroll.offset)
    page.links[7].scripts.OnClick(page.links[7])
    test.assertEqual(page.height - 400, page.scroll.offset, "not past the bottom")
end)

test.test("showing the Field Manual again lays it out again with the same text, nothing added (#173)", function()
    local window = newManualWindow()
    window:OpenPage("manual")
    local page = window.pages.manual.manual
    local texts, height = #page.texts, page.height
    window.pages.manual:Hide()
    window.pages.manual:Show()
    window.pages.manual.scripts.OnShow(window.pages.manual)
    test.assertEqual(texts, #page.texts)
    test.assertEqual(height, page.height)
end)
