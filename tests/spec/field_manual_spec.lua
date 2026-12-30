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
    test.assertContains(shown, "6. Reference")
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
    local page = window.pages.manual.manual
    page.tabs[6].scripts.OnClick(page.tabs[6])
    shown = table.concat(FakeFrames.visibleTexts(environment, window.pages.manual), "\n")
    test.assertEqual(nil, shown:find("⋯", 1, true))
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

local function manualText(environment, window)
    return table.concat(FakeFrames.visibleTexts(environment, window.pages.manual), "\n")
end

test.test("the Field Manual shows one section per tab, and a tab switches to its section from the top (#175)", function()
    local window, environment, addon = newManualWindow()
    window:OpenPage("manual")
    local page = window.pages.manual.manual
    test.assertEqual(#ORDER, #page.tabs)
    test.assertEqual("About|1. Kit Check|2. Your kit|3. Profiles|4. Storage|5. Lists|6. Reference",
        table.concat(addon.FieldManual.Tabs(), "|"))
    local index
    for index = 1, #page.tabs do
        test.assertEqual(addon.FieldManual.SECTIONS[index].tab, page.tabs[index].label.text)
    end
    test.assertEqual(nil, page.links, "no jump list")
    local shown = manualText(environment, window)
    test.assertContains(shown, "EDC FIELD MANUAL")
    test.assertContains(shown, "EDC (Everyday Carry) makes sure that you leave town with the correct items.")
    test.assertEqual(nil, shown:find("Attach for <name>", 1, true), "other sections are not shown")
    test.assertTrue(page.tabs[1].fill:IsShown())
    test.assertFalse(page.tabs[2].fill:IsShown())

    page.scroll.height = 200
    page.scroll.scripts.OnMouseWheel(page.scroll, -1)
    page.tabs[2].scripts.OnClick(page.tabs[2])
    shown = manualText(environment, window)
    test.assertContains(shown, "1. The Kit Check")
    test.assertContains(shown, "Attach for <name>")
    test.assertEqual(nil, shown:find("EDC (Everyday Carry) makes sure", 1, true), "About is hidden")
    test.assertEqual(0, page.scroll.offset, "a new tab starts at the top")
    test.assertTrue(page.tabs[2].fill:IsShown())
    test.assertFalse(page.tabs[1].fill:IsShown())

    page.tabs[7].scripts.OnClick(page.tabs[7])
    shown = manualText(environment, window)
    test.assertContains(shown, "6. Quick reference")
    test.assertContains(shown, "/edc settings")
    test.assertEqual(nil, shown:find("Attach for <name>", 1, true))
end)

test.test("a Field Manual section taller than the page scrolls inside its tab, within its height (#175)", function()
    local window = newManualWindow()
    window:OpenPage("manual")
    local page = window.pages.manual.manual
    page.tabs[2].scripts.OnClick(page.tabs[2])
    page.scroll.height = 400
    test.assertTrue(page.height > 400, "the Kit Check section is taller than the view")
    page.scroll.scripts.OnMouseWheel(page.scroll, -1)
    test.assertEqual(40, page.scroll.offset)
    page.scroll.scripts.OnMouseWheel(page.scroll, 5)
    test.assertEqual(0, page.scroll.offset, "not above the top")
    page.scroll.scripts.OnMouseWheel(page.scroll, -1000)
    test.assertEqual(page.height - 400, page.scroll.offset, "not past the bottom")
end)

test.test("the Field Manual has the maintainer's wording for the bank, Supply, Storage and Craft into (#175)", function()
    local window, environment = newManualWindow()
    window:OpenPage("manual")
    local page = window.pages.manual.manual
    page.tabs[2].scripts.OnClick(page.tabs[2])
    local shown = manualText(environment, window)
    test.assertContains(shown, "It compares your bags and worn gear with your lists. Items in the bank do not count as On Hand.")
    test.assertEqual(nil, shown:find("It does not count the bank as carried.", 1, true))
    test.assertContains(shown, "Supply: items that your other characters asked you for.")
    test.assertEqual(nil, shown:find("It shows only if one of them needs something from you.", 1, true))
    test.assertContains(shown, "Storage: every item that you intend to keep stockpiled in the bank, with its amount and state. Yellow is short. Red is over.")
    page.tabs[5].scripts.OnClick(page.tabs[5])
    shown = manualText(environment, window)
    test.assertContains(shown, "Craft into is different: EDC counts the bank and your bags together. It can take items from the bank to complete a craft. See section 3.")
end)

test.test("showing the Field Manual again lays it out again with the same text, nothing added (#173)", function()
    local window = newManualWindow()
    window:OpenPage("manual")
    local page = window.pages.manual.manual
    page.tabs[3].scripts.OnClick(page.tabs[3])
    local texts, height = #page.panes[3].texts, page.height
    window.pages.manual:Hide()
    window.pages.manual:Show()
    window.pages.manual.scripts.OnShow(window.pages.manual)
    test.assertEqual(texts, #page.panes[3].texts)
    test.assertEqual(height, page.height)
    test.assertEqual(3, page.selected, "the same tab stays open")
end)
