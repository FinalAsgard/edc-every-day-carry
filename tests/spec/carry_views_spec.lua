local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon(
    "Core/SettingsModel.lua",
    "Core/WindowModel.lua",
    "Core/Requirement.lua",
    "Core/ListEditing.lua",
    "Core/CarrySummary.lua",
    "Core/CarryState.lua",
    "Adapters/Theme.lua",
    "Adapters/ItemInfo.lua",
    "Adapters/ItemTooltip.lua",
    "Adapters/KitCheck.lua",
    "Adapters/BaseEditor.lua",
    "Adapters/EdcWindow.lua"
)

local NAMES = { [100] = "Morning Glory Dew", [200] = "Major Healing Potion", [300] = "Elixir of the Mongoose" }

-- A window with both views over `base`, in a client where `loaded` items are
-- cached. Returns a world table for the specs.
local function newWorld(base, loaded)
    local timers = {}
    local hooks = {}
    local environment = FakeFrames.install({
        C_Item = {
            GetItemInfo = function(itemID)
                if loaded == nil or loaded[itemID] then
                    return NAMES[itemID] or ("Thing " .. itemID), nil, 1, 1, 1, "", "", 20, "", "icon-" .. itemID
                end
            end,
            RequestLoadItemDataByID = function() end,
        },
        C_Timer = {
            After = function(_, callback)
                table.insert(timers, callback)
            end,
        },
        hooksecurefunc = function(name, hook)
            hooks[name] = hook
        end,
        ChatEdit_InsertLink = function() end,
        GameTooltip = {
            SetOwner = function() end,
            SetItemByID = function(self, itemID)
                self.itemID = itemID
            end,
            Show = function(self)
                self.shown = true
            end,
            Hide = function(self)
                self.shown = false
            end,
        },
    })
    local itemInfo = addon.ItemInfo.Create(environment)
    local state = addon.CarryState.Create({
        base = base or {},
        nameOf = function(itemID)
            return itemInfo:Name(itemID)
        end,
    })
    local kitCheck = addon.KitCheck.Create({ environment = environment, state = state, itemInfo = itemInfo })
    local editor = addon.BaseEditor.Create({
        environment = environment,
        state = state,
        itemInfo = itemInfo,
        characterName = function()
            return "Aria"
        end,
    })
    local window = addon.EdcWindow.Create({
        environment = environment,
        settings = addon.SettingsModel.Create({}),
        model = addon.WindowModel.Create(),
        version = "1.0",
        views = { compact = kitCheck, base = editor },
    })
    return {
        environment = environment,
        state = state,
        itemInfo = itemInfo,
        kitCheck = kitCheck,
        editor = editor,
        window = window,
        timers = timers,
        hooks = hooks,
    }
end

local function texts(world, frame)
    return table.concat(FakeFrames.visibleTexts(world.environment, frame or world.window.frame), "\n")
end

local function carry(itemID, count)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = false, anyRank = false }
end

local function openEditor(world)
    world.window:Show()
    world.window:ToggleView()
    world.window:ShowPage("base")
end

test.test("an empty base list is squared away and points at the editor", function()
    local world = newWorld()
    world.window:Show()

    local shown = texts(world)
    test.assertContains(shown, "SQUARED AWAY")
    test.assertContains(shown, "Your Base loadout is empty.")
    test.assertContains(shown, "Base")
end)

test.test("the Kit check lists what's still needed as have / need, missing first", function()
    local world = newWorld({ carry(100, 20), carry(200, 5), carry(300, 2) })
    world.state:SetCounts({ [100] = 12, [300] = 2 })
    world.window:Show()

    local shown = texts(world)
    test.assertContains(shown, "STILL NEED · 2")
    test.assertEqual("Major Healing Potion", world.kitCheck.rows[1].name.text)
    test.assertEqual(addon.KitCheck.CountText(0, 5), world.kitCheck.rows[1].count.text)
    test.assertEqual("Morning Glory Dew", world.kitCheck.rows[2].name.text)
    test.assertEqual("|cff5aa9f212|r|cff8a939b / 20|r", world.kitCheck.rows[2].count.text)
    test.assertEqual("Base", world.kitCheck.rows[2].source.text)
    test.assertEqual("icon-200", world.kitCheck.rows[1].icon.texture)
    test.assertEqual(nil, string.find(shown, "SQUARED AWAY", 1, true))
end)

test.test("the Kit check updates live as the bags change, and the window fits it", function()
    local world = newWorld({ carry(100, 20), carry(200, 5) })
    world.window:Show()
    local tall = world.window.frame.height
    test.assertContains(texts(world), "STILL NEED · 2")

    world.state:SetCounts({ [200] = 5 })
    test.assertContains(texts(world), "STILL NEED · 1")
    test.assertFalse(world.kitCheck.rows[2]:IsShown())
    test.assertTrue(world.window.frame.height < tall, "one row shorter")

    world.state:SetCounts({ [100] = 20, [200] = 5 })
    test.assertContains(texts(world), "Every item on your Base loadout is on target.")
end)

test.test("hovering a Kit check row shows the item's tooltip", function()
    local world = newWorld({ carry(200, 5) })
    world.window:Show()

    world.kitCheck.rows[1].scripts.OnEnter(world.kitCheck.rows[1])
    test.assertEqual(200, world.environment.GameTooltip.itemID)
    test.assertTrue(world.environment.GameTooltip.shown)
    world.kitCheck.rows[1].scripts.OnLeave(world.kitCheck.rows[1])
    test.assertFalse(world.environment.GameTooltip.shown)
end)

test.test("an item the game hasn't loaded shows a placeholder, then fills in", function()
    local loaded = {}
    local world = newWorld({ carry(300, 1) }, loaded)
    openEditor(world)

    test.assertEqual("Item #300", world.editor.rows[1].name.text)
    loaded[300] = true
    world.itemInfo.frame.scripts.OnEvent(world.itemInfo.frame, "GET_ITEM_INFO_RECEIVED", 300, true)
    test.assertEqual("Elixir of the Mongoose", world.editor.rows[1].name.text)
end)

test.test("the editor shows the base list with names, counts and the character", function()
    local world = newWorld({ carry(100, 20), carry(200, 5) })
    openEditor(world)

    local shown = texts(world)
    test.assertContains(shown, "Base loadout")
    test.assertContains(shown, "Aria only · always on")
    test.assertContains(shown, "CARRY · 2")
    test.assertEqual("Morning Glory Dew", world.editor.rows[1].name.text)
    test.assertEqual("20", world.editor.rows[1].countBox.text)
    test.assertEqual("5", world.editor.rows[2].countBox.text)
end)

test.test("shift-clicking a link while the add box has focus adds a Carry row of 1", function()
    local base = {}
    local world = newWorld(base)
    openEditor(world)
    local link = "|cffffffff|Hitem:100::::::::60:::::|h[Morning Glory Dew]|h|r"

    world.hooks.ChatEdit_InsertLink(link)
    test.assertEqual(0, #base, "ignored while the box isn't focused")

    world.editor.addBox:SetFocus()
    world.hooks.ChatEdit_InsertLink(link)
    test.assertEqual(1, #base)
    test.assertEqual(100, base[1].itemID)
    test.assertEqual("carry", base[1].mode)
    test.assertEqual(1, base[1].count)
    test.assertEqual("1", world.editor.rows[1].countBox.text)
    test.assertContains(texts(world), "CARRY · 1")
end)

test.test("typing an item ID and pressing Enter adds it too", function()
    local base = {}
    local world = newWorld(base)
    openEditor(world)

    world.editor.addBox:SetText(" 200 ")
    world.editor.addBox.scripts.OnEnterPressed(world.editor.addBox)

    test.assertEqual(200, base[1].itemID)
    test.assertEqual("", world.editor.addBox.text)
end)

test.test("a duplicate is refused and the existing row is picked out for a moment", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)

    world.editor.addBox:SetFocus()
    world.hooks.ChatEdit_InsertLink("|Hitem:200|h[Major Healing Potion]|h")

    test.assertEqual(2, #base)
    test.assertContains(texts(world), "Already on your Base loadout.")
    test.assertEqual(addon.Theme.COLORS.highlight[1], world.editor.rows[2].edges[1].color[1])
    test.assertEqual(addon.Theme.COLORS.divider[1], world.editor.rows[1].edges[1].color[1])

    local index
    for index = 1, #world.timers do
        world.timers[index]()
    end
    test.assertEqual(addon.Theme.COLORS.divider[1], world.editor.rows[2].edges[1].color[1])
    test.assertEqual(nil, string.find(texts(world), "Already on", 1, true))
end)

test.test("something that isn't an item is refused with a message", function()
    local base = {}
    local world = newWorld(base)
    openEditor(world)

    world.editor.addBox:SetText("healing potion")
    world.editor.addBox.scripts.OnEnterPressed(world.editor.addBox)

    test.assertEqual(0, #base)
    test.assertContains(texts(world), "That isn't an item link or item ID.")
end)

test.test("the count box saves on Enter and on losing focus, and refuses bad counts", function()
    local base = { carry(100, 20) }
    local world = newWorld(base)
    openEditor(world)
    local box = world.editor.rows[1].countBox

    box:SetFocus()
    box:SetText("40")
    box.scripts.OnEnterPressed(box)
    test.assertEqual(40, base[1].count)
    test.assertFalse(box:HasFocus())

    box:SetFocus()
    box:SetText("0")
    world.editor.addBox:SetFocus()
    test.assertEqual(0, base[1].count, "saved when focus moved away")

    box:SetFocus()
    box:SetText("")
    box:ClearFocus()
    test.assertEqual(0, base[1].count)
    test.assertEqual("0", box.text, "the saved count comes back")
    test.assertContains(texts(world), "Counts are whole numbers from 0 to 9999.")

    box:SetFocus()
    box:SetText("7")
    box.scripts.OnEscapePressed(box)
    test.assertEqual(0, base[1].count, "Escape keeps the saved count")
    test.assertEqual("0", box.text)
end)

test.test("a bag update doesn't overwrite a count being typed", function()
    local base = { carry(100, 20) }
    local world = newWorld(base)
    openEditor(world)
    local box = world.editor.rows[1].countBox

    box:SetFocus()
    box:SetText("3")
    world.state:SetCounts({ [100] = 4 })

    test.assertEqual("3", box.text)
end)

test.test("remove deletes the row and the Kit check follows", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)

    world.editor.rows[1].removeButton.scripts.OnClick(world.editor.rows[1].removeButton)

    test.assertEqual(1, #base)
    test.assertEqual(200, base[1].itemID)
    test.assertEqual("Major Healing Potion", world.editor.rows[1].name.text)
    test.assertFalse(world.editor.rows[2]:IsShown())
    test.assertContains(texts(world), "CARRY · 1")
    test.assertEqual(1, #world.state:Summary().stillNeed)
end)

test.test("removing a row while its count box has focus saves nothing", function()
    local base = { carry(100, 20) }
    local world = newWorld(base)
    openEditor(world)
    local box = world.editor.rows[1].countBox

    box:SetFocus()
    box:SetText("9")
    world.editor.rows[1].removeButton.scripts.OnClick(world.editor.rows[1].removeButton)
    box:ClearFocus()

    test.assertEqual(0, #base)
    test.assertEqual(nil, string.find(texts(world), "Counts are", 1, true))
end)

test.test("hovering a row's icon in the editor shows the item's tooltip", function()
    local world = newWorld({ carry(300, 1) })
    openEditor(world)
    local iconButton = world.editor.rows[1].iconButton

    iconButton.scripts.OnEnter(iconButton)
    test.assertEqual(300, world.environment.GameTooltip.itemID)
end)
