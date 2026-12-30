local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon(
    "Core/SettingsModel.lua",
    "Core/WindowModel.lua",
    "Core/Requirement.lua",
    "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua",
    "Core/ListEditing.lua",
    "Core/DropResolution.lua",
    "Core/ProfileEditorModel.lua",
    "Core/EditableList.lua",
    "Core/CarrySummary.lua",
    "Core/Profiles.lua",
    "Core/Ignores.lua",
    "Core/Library.lua",
    "Core/ActiveRequirements.lua",
    "Core/CarryState.lua",
    "Core/SupplyPlan.lua",
    "Core/SupplyGroups.lua",
    "Core/BankSnapshot.lua",
    "Core/CharacterSnapshot.lua",
    "Adapters/Theme.lua",
    "Adapters/ItemInfo.lua",
    "Adapters/ItemTooltip.lua",
    "Adapters/ListsMenu.lua",
    "Adapters/KitCheck.lua",
    "Adapters/BaseEditor.lua",
    "Adapters/EdcWindow.lua"
)

local NAMES = { [100] = "Morning Glory Dew", [200] = "Major Healing Potion", [300] = "Elixir of the Mongoose" }

-- A window with both views over `base`, in a client where `loaded` items are
-- cached. Returns a world table for the specs.
local function newWorld(base, loaded, universal)
    local timers = {}
    -- The item being dragged; ClearCursor drops it back in the bag.
    local cursor = { cleared = 0 }
    local environment = FakeFrames.install({
        GetCursorInfo = function()
            if cursor.item ~= nil then
                return "item", cursor.item, "|Hitem:" .. cursor.item .. "|h"
            end
        end,
        ClearCursor = function()
            cursor.item = nil
            cursor.cleared = cursor.cleared + 1
        end,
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
        universal = universal,
        nameOf = function(itemID)
            return itemInfo:Name(itemID)
        end,
    })
    local bank = {}
    local kitCheck = addon.KitCheck.Create({ environment = environment, state = state, itemInfo = itemInfo,
        bankHint = function(itemID, shortfall)
            return addon.BankSnapshot.Hint(bank, itemID, shortfall), addon.BankSnapshot.AgeText(bank, 4600),
                addon.BankSnapshot.Covers(bank, itemID, shortfall), addon.BankSnapshot.Count(bank, itemID)
        end })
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
    return { bank = bank,
        environment = environment,
        state = state,
        itemInfo = itemInfo,
        kitCheck = kitCheck,
        editor = editor,
        window = window,
        timers = timers,
        cursor = cursor,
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
    test.assertEqual(nil, string.find(shown, "always on", 1, true), "the ? explains it instead")
    test.assertTrue(world.editor.help:IsVisible())
    test.assertContains(world.editor.help.helpText, "Universal: shared by every character")
    test.assertContains(shown, "CARRY · 2")
    test.assertEqual("Morning Glory Dew", world.editor.rows[1].name.text)
    test.assertEqual("20", world.editor.rows[1].countBox.text)
    test.assertEqual("5", world.editor.rows[2].countBox.text)
end)

test.test("a duplicate is refused and the existing row is picked out for a moment", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)

    world.cursor.item = 200
    world.editor.addHolder.scripts.OnReceiveDrag(world.editor.addHolder)

    test.assertEqual(2, #base)
    test.assertEqual(nil, world.cursor.item, "the item still goes back to the bag")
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

test.test("the add box asks for a drag or a typed item", function()
    local world = newWorld({})
    openEditor(world)

    test.assertContains(texts(world), "Drag an item here, or type an item ID or name and press Enter")
    test.assertEqual(nil, string.find(texts(world), "hift-click", 1, true))
    world.editor.addBox:SetFocus()
    test.assertFalse(world.editor.placeholder:IsShown(), "the hint gets out of the way while typing")
end)

local function typeIn(world, text)
    local box = world.editor.addBox
    box:SetFocus()
    box:SetText(text)
    box.scripts.OnEnterPressed(box)
end

test.test("typing an item ID or a known item name and pressing Enter adds it", function()
    local base = {}
    local world = newWorld(base)
    world.environment.C_Item.GetItemInfoInstant = function(value)
        if value == 200 or value == "Major Healing Potion" then
            return 200
        end
        if value == 100 then
            return 100
        end
    end
    openEditor(world)

    typeIn(world, " 100 ")
    test.assertEqual(100, base[1].itemID)
    test.assertEqual(1, base[1].count)
    test.assertEqual("", world.editor.addBox.text, "the box clears for the next one")

    typeIn(world, "Major Healing Potion")
    test.assertEqual(200, base[2].itemID)
end)

test.test("a typed item that can't be found says so and stays in the box", function()
    local base = { carry(100, 1) }
    local world = newWorld(base)
    world.environment.C_Item.GetItemInfoInstant = function(value)
        if value == 100 then
            return 100
        end
    end
    openEditor(world)

    typeIn(world, "99999")
    test.assertContains(texts(world), "No item has that ID.")
    test.assertEqual("99999", world.editor.addBox.text)

    typeIn(world, "Thunderfury")
    test.assertContains(texts(world), "Try its item ID.")

    typeIn(world, "100")
    test.assertEqual(1, #base)
    test.assertContains(texts(world), "Already on your Base loadout.")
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
    box:ClearFocus()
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

local function limit(itemID, count)
    return { itemID = itemID, mode = "limit", count = count, allowExtras = false, anyRank = false }
end

local function rightClick(world, row)
    row.scripts.OnMouseUp(row, "RightButton")
    return world.editor.menu
end

local function menuLabels(world)
    local labels = {}
    local index
    for index = 1, #world.editor.menu.items do
        local item = world.editor.menu.items[index]
        if item:IsVisible() then
            table.insert(labels, item.label.text)
        end
    end
    return table.concat(labels, ",")
end

local function choose(world, label)
    local index
    for index = 1, #world.editor.menu.items do
        local item = world.editor.menu.items[index]
        if item:IsVisible() and item.label.text == label then
            item.scripts.OnClick(item, "LeftButton")
            return
        end
    end
    error("no menu item " .. label)
end

test.test("the editor shows Carry and Limit rows in separate sections, with the hint", function()
    local world = newWorld({ carry(100, 20), limit(200, 0), carry(300, 2) })
    openEditor(world)

    local shown = texts(world)
    test.assertContains(shown, "CARRY · 2")
    test.assertContains(shown, "LIMIT · 1")
    test.assertContains(shown, "carry at most this many")
    test.assertContains(shown, "Drop an item on a row to replace it · right-click for more")
    test.assertEqual("Morning Glory Dew", world.editor.rows[1].name.text)
    test.assertEqual("Elixir of the Mongoose", world.editor.rows[2].name.text)
    test.assertEqual("Major Healing Potion", world.editor.rows[3].name.text)
    local limitTop = world.editor.rows[3].points[1][5]
    test.assertTrue(limitTop < world.editor.rows[2].points[1][5], "Limit rows come after Carry rows")
end)

test.test("a Limit of 0 reads Never, and only then", function()
    local base = { limit(200, 0), limit(300, 3), carry(100, 0) }
    local world = newWorld(base)
    openEditor(world)

    local function tagOf(itemID)
        local index
        for index = 1, #world.editor.rows do
            local row = world.editor.rows[index]
            if row.itemID == itemID then
                return row.tag:IsShown() and row.tag.label.text or ""
            end
        end
    end
    test.assertEqual("Never", tagOf(200))
    test.assertEqual("", tagOf(300))
    test.assertEqual("", tagOf(100), "a Carry of 0 isn't Never")

    world.state:SetCount(300, 0)
    test.assertEqual("Never", tagOf(300))
end)

test.test("the Limit heading appears only with Limit rows", function()
    local world = newWorld({ carry(100, 20) })
    openEditor(world)

    test.assertEqual(nil, string.find(texts(world), "LIMIT", 1, true))
end)

test.test("right-click moves a row to Limit (at Never) and back (at 1)", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)

    rightClick(world, world.editor.rows[2])
    test.assertTrue(world.editor.menuCatcher:IsShown())
    test.assertEqual("Allow extras,Move to Limit,Set Source Location ›,Set Disposition ›,Remove", menuLabels(world))
    choose(world, "Move to Limit")

    test.assertFalse(world.editor.menuCatcher:IsShown())
    test.assertEqual("limit", base[2].mode)
    test.assertEqual(0, base[2].count, "moved to Limit: Never")
    test.assertContains(texts(world), "CARRY · 1")
    test.assertContains(texts(world), "LIMIT · 1")

    rightClick(world, world.editor.rows[2])
    test.assertEqual("Move to Carry,Set Disposition ›,Remove", menuLabels(world))
    choose(world, "Move to Carry")
    test.assertEqual("carry", base[2].mode)
    test.assertEqual(1, base[2].count)
end)

test.test("the button left of the bin moves a row between Carry and Limit", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)
    local button = world.editor.rows[2].modeButton
    test.assertEqual(addon.Theme.TEXTURES.limit, button.icon.texture, "a Carry row: the circle with a slash")
    test.assertEqual("Move to Limit (Never)", button.tooltip)

    button.scripts.OnClick(button, "LeftButton")
    test.assertEqual("limit", base[2].mode)
    test.assertEqual(0, base[2].count)
    test.assertContains(texts(world), "Never")
    local limitRow = world.editor.rows[2]
    test.assertEqual(200, limitRow.itemID)
    test.assertEqual(addon.Theme.TEXTURES.carry, limitRow.modeButton.icon.texture, "a Limit row: the circle with a plus")
    test.assertEqual("Move to Carry", limitRow.modeButton.tooltip)

    limitRow.modeButton.scripts.OnClick(limitRow.modeButton, "LeftButton")
    test.assertEqual("carry", base[2].mode)
    test.assertEqual(1, base[2].count)
end)

test.test("a mode change offers Undo, which puts back the old mode and count", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)
    local button = world.editor.rows[2].modeButton
    button.scripts.OnClick(button, "LeftButton")
    test.assertEqual(0, base[2].count)
    test.assertTrue(world.editor.notice:IsShown())
    test.assertContains(world.editor.notice.text.text, "to Limit")

    world.editor.notice.undo.scripts.OnClick(world.editor.notice.undo, "LeftButton")
    test.assertEqual("carry", base[2].mode)
    test.assertEqual(5, base[2].count, "the old count is back")
end)

test.test("the Base loadout's chosen tab is filled dark red", function()
    local world = newWorld({ carry(100, 1) })
    openEditor(world)
    local tabs = world.editor.tabs
    test.assertTrue(tabs ~= nil, "the Base loadout has tabs")
    local chosen = tabs.buttons[world.editor.tab]
    test.assertTrue(chosen.fill:IsShown())
    test.assertEqual(addon.Theme.COLORS.primary[1], chosen.fill.color[1])
    test.assertEqual(addon.Theme.COLORS.onPrimary[1], chosen.label.color[1])
end)

test.test("right-clicking the icon opens the menu too; clicking elsewhere closes it", function()
    local world = newWorld({ carry(100, 20) })
    openEditor(world)
    local iconButton = world.editor.rows[1].iconButton

    iconButton.scripts.OnClick(iconButton, "RightButton")
    test.assertTrue(world.editor.menuCatcher:IsShown())
    world.editor.menuCatcher.scripts.OnClick(world.editor.menuCatcher, "LeftButton")
    test.assertFalse(world.editor.menuCatcher:IsShown())

    iconButton.scripts.OnClick(iconButton, "RightButton")
    world.editor.menu.scripts.OnKeyDown(world.editor.menu, "ESCAPE")
    test.assertFalse(world.editor.menuCatcher:IsShown())
end)

test.test("Remove from the menu deletes the row", function()
    local base = { carry(100, 20), limit(200, 0) }
    local world = newWorld(base)
    openEditor(world)

    rightClick(world, world.editor.rows[2])
    choose(world, "Remove")

    test.assertEqual(1, #base)
    test.assertEqual(100, base[1].itemID)
end)

test.test("the Kit check lists Limit items over their limit under Leave behind", function()
    local world = newWorld({ carry(100, 20), limit(200, 0), limit(300, 5) })
    world.state:SetCounts({ [100] = 12, [200] = 12, [300] = 5 })
    world.window:Show()

    local shown = texts(world)
    test.assertContains(shown, "STILL NEED · 1")
    test.assertContains(shown, "LEAVE BEHIND · 1")
    test.assertEqual("Morning Glory Dew", world.kitCheck.rows[1].name.text)
    test.assertEqual("Major Healing Potion", world.kitCheck.rows[2].name.text)
    test.assertEqual("|cffef5a5f12|r|cff8a939b (limit 0)|r", world.kitCheck.rows[2].count.text)
    test.assertFalse(world.kitCheck.rows[3] ~= nil and world.kitCheck.rows[3]:IsShown())
end)

test.test("Leave behind alone shows without a Still need heading", function()
    local world = newWorld({ limit(200, 0) })
    world.state:SetCounts({ [200] = 3 })
    world.window:Show()

    local shown = texts(world)
    test.assertContains(shown, "LEAVE BEHIND · 1")
    test.assertEqual(nil, string.find(shown, "STILL NEED", 1, true))
    test.assertEqual(nil, string.find(shown, "SQUARED AWAY", 1, true))
end)

test.test("an over-carried Carry item is left behind by its extra amount", function()
    local world = newWorld({ carry(100, 20) })
    world.state:SetCounts({ [100] = 28 })
    world.window:Show()

    local shown = texts(world)
    test.assertContains(shown, "LEAVE BEHIND · 1")
    test.assertEqual("|cffef5a5f8|r|cff8a939b (carry 20)|r", world.kitCheck.rows[1].count.text)
    test.assertEqual(nil, string.find(shown, "SQUARED AWAY", 1, true))

    world.state:SetAllowExtras(100, true)
    test.assertContains(texts(world), "SQUARED AWAY")
end)

test.test("squared away only when both sections are empty", function()
    local world = newWorld({ carry(100, 2), limit(200, 0) })
    world.state:SetCounts({ [100] = 2, [200] = 1 })
    world.window:Show()
    test.assertEqual(nil, string.find(texts(world), "SQUARED AWAY", 1, true))

    world.state:SetCounts({ [100] = 2 })
    test.assertContains(texts(world), "SQUARED AWAY")
end)

test.test("Allow extras toggles from the menu on Carry rows, showing N+ and a check", function()
    local base = { carry(100, 20) }
    local world = newWorld(base)
    openEditor(world)
    local row = world.editor.rows[1]
    test.assertFalse(row.plus:IsShown(), "off by default")

    rightClick(world, row)
    test.assertFalse(world.editor.menu.items[1].check:IsShown())
    choose(world, "Allow extras")

    test.assertTrue(base[1].allowExtras)
    test.assertTrue(row.plus:IsShown())
    test.assertEqual("20", row.countBox.text)
    test.assertEqual("extras ok", row.tag.label.text)
    test.assertEqual(addon.Requirement.UNBOUNDED, world.state:Requirements()[100].max)

    rightClick(world, row)
    test.assertTrue(world.editor.menu.items[1].check:IsShown())
    choose(world, "Allow extras")
    test.assertFalse(base[1].allowExtras)
    test.assertFalse(row.plus:IsShown())
end)

test.test("Limit rows don't offer Allow extras, and moving to Limit clears it", function()
    local base = { carry(100, 20) }
    local world = newWorld(base)
    openEditor(world)
    world.state:SetAllowExtras(100, true)

    rightClick(world, world.editor.rows[1])
    choose(world, "Move to Limit")
    test.assertFalse(base[1].allowExtras)
    test.assertFalse(world.editor.rows[1].plus:IsShown())

    rightClick(world, world.editor.rows[1])
    test.assertEqual("Move to Carry,Set Disposition ›,Remove", menuLabels(world))
end)


-- Runs every waiting timer (and empties the list in place: the fake
-- C_Timer keeps adding to the same table).
local function runTimers(world)
    local pending = {}
    while #world.timers > 0 do
        table.insert(pending, table.remove(world.timers, 1))
    end
    local index
    for index = 1, #pending do
        pending[index]()
    end
end

local function drop(world, frame, itemID)
    world.cursor.item = itemID
    frame.scripts.OnReceiveDrag(frame)
end

test.test("dropping an item on the add box or empty space adds a Carry row of 1", function()
    local base = {}
    local world = newWorld(base)
    openEditor(world)

    drop(world, world.editor.addHolder, 100)
    test.assertEqual(100, base[1].itemID)
    test.assertEqual("carry", base[1].mode)
    test.assertEqual(1, base[1].count)
    test.assertEqual(nil, world.cursor.item, "the item went back to the bag")

    drop(world, world.editor.scroll, 200)
    test.assertEqual(2, #base)

    world.cursor.item = 400
    world.editor.scroll.scripts.OnMouseUp(world.editor.scroll, "LeftButton")
    test.assertEqual(400, base[3].itemID, "a picked-up item clicked onto the list adds too")
end)

test.test("dropping with nothing on the cursor does nothing", function()
    local base = {}
    local world = newWorld(base)
    openEditor(world)

    world.editor.scroll.scripts.OnReceiveDrag(world.editor.scroll)
    test.assertEqual(0, #base)
    test.assertEqual(0, world.cursor.cleared)
end)

local function popupShown(world)
    return world.editor.dropCatcher ~= nil and world.editor.dropCatcher:IsShown() and world.editor.dropPopup:IsShown()
end

local function click(button)
    button.scripts.OnClick(button, "LeftButton")
end

test.test("dropping onto a row asks Add or Replace in a popup by that row, changing nothing yet", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)

    drop(world, world.editor.rows[2], 250)

    test.assertTrue(popupShown(world))
    test.assertEqual(nil, world.cursor.item, "the item went back to the bag")
    test.assertEqual("Dropped Thing 250 on Major Healing Potion", world.editor.dropPopup.text.text)
    test.assertEqual(world.editor.rows[2], world.editor.dropPopup.points[1][2], "anchored to the row")
    test.assertEqual("Add as new row", world.editor.dropPopup.add.label.text)
    test.assertEqual("Replace", world.editor.dropPopup.replace.label.text)
    test.assertEqual(2, #base)
    test.assertEqual(200, base[2].itemID)
end)

test.test("Add as new row (or Enter) appends a Carry row of 1 and leaves the row alone", function()
    local base = { carry(100, 20), limit(200, 0) }
    local world = newWorld(base)
    openEditor(world)

    drop(world, world.editor.rows[2], 250)
    click(world.editor.dropPopup.add)

    test.assertFalse(popupShown(world))
    test.assertEqual(3, #base)
    test.assertEqual(200, base[2].itemID)
    test.assertEqual(250, base[3].itemID)
    test.assertEqual("carry", base[3].mode)
    test.assertEqual(1, base[3].count)

    drop(world, world.editor.rows[1], 350)
    world.editor.dropPopup.scripts.OnKeyDown(world.editor.dropPopup, "ENTER")
    test.assertFalse(popupShown(world))
    test.assertEqual(350, base[4].itemID)
end)

test.test("Escape or a click elsewhere cancels the popup and changes nothing", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)

    drop(world, world.editor.rows[1], 250)
    world.editor.dropPopup.scripts.OnKeyDown(world.editor.dropPopup, "ESCAPE")
    test.assertFalse(popupShown(world))

    drop(world, world.editor.rows[1], 250)
    click(world.editor.dropCatcher)
    test.assertFalse(popupShown(world))

    test.assertEqual(2, #base)
    test.assertEqual(100, base[1].itemID)
    test.assertFalse(world.editor.notice:IsShown())
end)

test.test("Replace swaps the row's item in place, with an Undo notice", function()
    local base = { carry(100, 20), carry(200, 5), limit(300, 0) }
    local world = newWorld(base)
    openEditor(world)
    world.state:SetAllowExtras(200, true)

    drop(world, world.editor.rows[2], 250)
    click(world.editor.dropPopup.replace)

    test.assertFalse(popupShown(world))
    test.assertEqual(250, base[2].itemID)
    test.assertEqual(5, base[2].count)
    test.assertTrue(base[2].allowExtras)
    test.assertEqual("carry", base[2].mode)
    test.assertEqual(nil, world.cursor.item)
    test.assertTrue(world.editor.notice:IsShown())
    test.assertEqual("Replaced Major Healing Potion → Thing 250", world.editor.notice.text.text)
    test.assertTrue(world.editor.hint:IsShown(), "the notice pops up at the top; the hint stays")
    test.assertEqual("TOP", world.editor.notice.points[1][1])
    test.assertEqual("DIALOG", world.editor.notice.strata)

    drop(world, world.editor.rows[3].iconButton, 350)
    click(world.editor.dropPopup.replace)
    test.assertEqual(350, base[3].itemID)
    test.assertEqual("limit", base[3].mode)
end)

test.test("dropping an item already on the list opens no popup: its row flashes", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)

    drop(world, world.editor.rows[1], 200)

    test.assertFalse(popupShown(world))
    test.assertEqual(2, #base)
    test.assertEqual(100, base[1].itemID)
    test.assertEqual(200, base[2].itemID)
    test.assertContains(texts(world), "Already on this list.")
    test.assertEqual(200, world.editor.highlighted, "the existing row is picked out")
    test.assertFalse(world.editor.notice:IsShown())

    drop(world, world.editor.rows[1], 100)
    test.assertFalse(popupShown(world), "a row's own item is already there too")
    test.assertEqual(100, world.editor.highlighted)
end)

test.test("Undo after a replace restores the row; the notice then goes", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)

    drop(world, world.editor.rows[1], 150)
    click(world.editor.dropPopup.replace)
    local undo = world.editor.notice.undo
    undo.scripts.OnClick(undo, "LeftButton")

    test.assertEqual(100, base[1].itemID)
    test.assertEqual(20, base[1].count)
    test.assertFalse(world.editor.notice:IsShown())
    test.assertTrue(world.editor.hint:IsShown())
end)

test.test("Remove offers Undo, which puts the row back in its place", function()
    local base = { carry(100, 20), carry(200, 5), carry(300, 2) }
    local world = newWorld(base)
    openEditor(world)

    world.editor.rows[2].removeButton.scripts.OnClick(world.editor.rows[2].removeButton)
    test.assertEqual("Removed Major Healing Potion", world.editor.notice.text.text)
    world.editor.notice.undo.scripts.OnClick(world.editor.notice.undo, "LeftButton")

    test.assertEqual(3, #base)
    test.assertEqual(200, base[2].itemID)
    test.assertEqual(5, base[2].count)
    test.assertEqual("Major Healing Potion", world.editor.rows[2].name.text)
end)

test.test("the Undo notice disappears after a few seconds, and only the latest timer hides it", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)

    world.editor.rows[1].removeButton.scripts.OnClick(world.editor.rows[1].removeButton)
    local older = world.timers[#world.timers]
    world.editor.rows[1].removeButton.scripts.OnClick(world.editor.rows[1].removeButton)
    older()
    test.assertTrue(world.editor.notice:IsShown(), "an older timer leaves the newer notice")

    runTimers(world)
    test.assertFalse(world.editor.notice:IsShown())
end)

test.test("Clear base list asks first, then empties the list, with Undo", function()
    local base = { carry(100, 20), carry(200, 5) }
    local world = newWorld(base)
    openEditor(world)

    world.editor.moreButton.scripts.OnClick(world.editor.moreButton, "LeftButton")
    test.assertEqual("Clear base list…", menuLabels(world))
    choose(world, "Clear base list…")
    test.assertTrue(world.editor.confirm:IsShown())
    test.assertContains(world.editor.confirm.body.text, "All 2 items")
    test.assertEqual(2, #base, "nothing happens before confirming")

    world.editor.confirm.cancel.scripts.OnClick(world.editor.confirm.cancel, "LeftButton")
    test.assertFalse(world.editor.confirm:IsShown())
    test.assertEqual(2, #base)

    world.editor:ConfirmClear()
    world.editor.confirm.clear.scripts.OnClick(world.editor.confirm.clear, "LeftButton")
    test.assertEqual(0, #base)
    test.assertContains(texts(world), "Nothing yet.")
    test.assertEqual("Cleared your Base loadout", world.editor.notice.text.text)

    world.editor.notice.undo.scripts.OnClick(world.editor.notice.undo, "LeftButton")
    test.assertEqual(2, #base)
end)

test.test("clearing an empty list just says so", function()
    local world = newWorld({})
    openEditor(world)

    world.editor:ConfirmClear()
    test.assertFalse(world.editor.confirm:IsShown())
    test.assertContains(texts(world), "already empty")
end)

test.test("the mouse wheel over a count box steps the count and saves it", function()
    local base = { carry(100, 2) }
    local world = newWorld(base)
    openEditor(world)
    local box = world.editor.rows[1].countBox

    box.scripts.OnMouseWheel(box, 1)
    test.assertEqual("3", box.text, "the box shows the step at once")
    test.assertEqual(2, base[1].count, "saved once the wheel rests")
    runTimers(world)
    test.assertEqual(3, base[1].count)
    test.assertEqual("3", box.text)
    box.scripts.OnMouseWheel(box, -1)
    box.scripts.OnMouseWheel(box, -1)
    box.scripts.OnMouseWheel(box, -1)
    runTimers(world)
    test.assertEqual(1, base[1].count, "floors at 1")
    test.assertEqual("1", box.text)

    box:SetFocus()
    box:SetText("40")
    box.scripts.OnMouseWheel(box, 1)
    runTimers(world)
    test.assertEqual(41, base[1].count, "steps from what's typed")
    test.assertEqual("41", box.text)
end)

test.test("typing over a pending wheel step saves the typed count (PR #164)", function()
    local base = { carry(100, 5) }
    local world = newWorld(base)
    openEditor(world)
    local box = world.editor.rows[1].countBox
    box:SetFocus()
    box.scripts.OnMouseWheel(box, 1)
    box:SetText("40")
    box:ClearFocus()
    runTimers(world)
    test.assertEqual(40, base[1].count)
    test.assertEqual("40", box.text)
end)

test.test("the mouse wheel takes a Limit row down to Never", function()
    local base = { limit(200, 1) }
    local world = newWorld(base)
    openEditor(world)
    local row = world.editor.rows[1]

    row.countBox.scripts.OnMouseWheel(row.countBox, -1)
    row.countBox.scripts.OnMouseWheel(row.countBox, -1)
    runTimers(world)

    test.assertEqual(0, base[1].count)
    test.assertEqual("0", row.countBox.text)
    test.assertEqual("Never", row.tag.label.text)
end)

test.test("a scrolled Kit check scrolls back when its list gets shorter", function()
    local base = {}
    local itemID
    for itemID = 1001, 1012 do
        table.insert(base, carry(itemID, 1))
    end
    local world = newWorld(base)
    world.window:Show()
    local scroll = world.kitCheck.need.scroll

    scroll.scripts.OnMouseWheel(scroll, -1)
    scroll.scripts.OnMouseWheel(scroll, -1)
    test.assertTrue(scroll.offset > 0)

    local counts = {}
    for itemID = 1001, 1010 do
        counts[itemID] = 1
    end
    world.state:SetCounts(counts)

    test.assertContains(texts(world), "STILL NEED · 2")
    test.assertEqual(0, scroll.offset, "the two left are in view")
end)

test.test("the editor's list scrolls back when rows are removed", function()
    local base = {}
    local itemID
    for itemID = 1001, 1003 do
        table.insert(base, carry(itemID, 1))
    end
    local world = newWorld(base)
    openEditor(world)
    world.editor.scroll.GetHeight = function()
        return 400
    end
    world.editor.scroll.offset = 500

    world.state:Remove(1001)

    test.assertEqual(0, world.editor.scroll.offset)
end)

test.test("Still need rows show the bank hint, with its age on hover; never before a visit", function()
    local world = newWorld({ carry(100, 20), carry(200, 5) })
    world.state:SetCounts({ [100] = 12 })
    world.window:Show()
    test.assertFalse(world.kitCheck.rows[1].bank:IsShown(), "bank never seen: no hint")

    addon.BankSnapshot.Record(world.bank, { [100] = 3, [200] = 9 }, 1000)
    world.state:SetCounts({ [100] = 12 })
    test.assertEqual("(9 in bank ✓)", world.kitCheck.rows[1].bank.text.text, "covers the 5 missing")
    test.assertEqual("(3 in bank)", world.kitCheck.rows[2].bank.text.text, "short of the 8 needed")
    test.assertEqual("Bank seen 1 h ago", world.kitCheck.rows[1].bank.age)
    test.assertEqual(addon.KitCheck.CountText(12, 15), world.kitCheck.rows[2].count.text, "the bank's part")
    test.assertEqual(addon.KitCheck.CountText(15, 20), world.kitCheck.rows[3].count.text, "the remainder after the bank")
end)

local function tab(world, key)
    local button = world.editor.tabs.buttons[key]
    button.scripts.OnClick(button, "LeftButton")
end

test.test("the Base kit page switches between Universal and the character's own list", function()
    local base, universal = { carry(100, 20) }, { carry(200, 1) }
    local world = newWorld(base, nil, universal)
    openEditor(world)

    test.assertTrue(world.editor.tabs:IsVisible())
    test.assertEqual("Universal", world.editor.tabs.buttons.universal.label.text)
    test.assertEqual("Aria", world.editor.tabs.buttons.character.label.text)
    test.assertTrue(world.editor.tabs.buttons.character.fill:IsShown(), "the character's tab is first chosen")
    test.assertEqual("Morning Glory Dew", world.editor.rows[1].name.text)

    tab(world, "universal")
    test.assertTrue(world.editor.tabs.buttons.universal.fill:IsShown())
    test.assertFalse(world.editor.tabs.buttons.character.fill:IsShown())
    test.assertEqual("Major Healing Potion", world.editor.rows[1].name.text)
    test.assertTrue(world.editor.rows[2] == nil or not world.editor.rows[2]:IsShown())

    typeIn(world, "300")
    test.assertEqual(2, #universal, "adds go to Universal")
    test.assertEqual(300, universal[2].itemID)
    test.assertEqual(1, #base)

    tab(world, "character")
    test.assertEqual("Morning Glory Dew", world.editor.rows[1].name.text)
end)

test.test("the Universal tab is the full list editor: counts, modes, Undo and Clear", function()
    local universal = { carry(100, 2), carry(200, 1) }
    local world = newWorld({}, nil, universal)
    openEditor(world)
    tab(world, "universal")

    world.editor.rows[1].countBox:SetFocus()
    world.editor.rows[1].countBox:SetText("5")
    world.editor.rows[1].countBox:ClearFocus()
    test.assertEqual(5, universal[1].count)
    world.editor.rows[2].scripts.OnMouseUp(world.editor.rows[2], "RightButton")
    test.assertEqual("Move to Limit", world.editor.menu.items[2].label.text)
    world.editor.menu.items[2].scripts.OnClick(world.editor.menu.items[2])
    test.assertEqual("limit", universal[2].mode)

    world.editor.moreButton.scripts.OnClick(world.editor.moreButton)
    test.assertEqual("Clear Universal list…", world.editor.menu.items[1].label.text)
    world.editor.menu.items[1].scripts.OnClick(world.editor.menu.items[1])
    world.editor.confirm.clear.scripts.OnClick(world.editor.confirm.clear)
    test.assertEqual(0, #universal)
    test.assertEqual("Cleared the Universal list", world.editor.notice.text.text)
    world.editor.notice.undo.scripts.OnClick(world.editor.notice.undo, "LeftButton")
    test.assertEqual(2, #universal)
end)

test.test("Universal items show on the Kit check like the character's own", function()
    local world = newWorld({ carry(100, 2) }, nil, { carry(200, 3) })
    world.state:SetCounts({ [100] = 2 })
    world.window:Show()

    test.assertContains(texts(world), "STILL NEED · 1")
    test.assertEqual("Major Healing Potion", world.kitCheck.rows[1].name.text)
end)

test.test("a Base kit with only Universal items isn't called empty", function()
    local world = newWorld({}, nil, { carry(200, 1) })
    world.state:SetCounts({ [200] = 1 })
    world.window:Show()

    local shown = texts(world)
    test.assertContains(shown, "Every item on your Base loadout is on target.")
end)

test.test("own bank first: when the bank covers the shortfall the row shows the bank, not the source", function()
    local covered, short = carry(100, 20), carry(200, 5)
    local world = newWorld({ covered, short })
    -- Sources belong to the character's record.
    local record = { displayName = "Aria", linkedLists = {}, ignores = {},
        profiles = { { id = "custom", name = "Custom", lists = {} } }, selectedProfile = "custom" }
    world.state.Character = function()
        return record
    end
    world.state:SetSource(100, "vendor")
    world.state:SetSource(200, "vendor")
    world.window:Show()
    local function routeOf(name)
        local index
        for index = 1, #world.kitCheck.rows do
            local row = world.kitCheck.rows[index]
            if row:IsVisible() and row.name.text == name then
                return row.route:IsShown() and row.route.text or row.group
            end
        end
    end
    test.assertEqual("Vendor", routeOf("Morning Glory Dew"), "bank never seen: the source shows")

    addon.BankSnapshot.Record(world.bank, { [100] = 38, [200] = 2 }, 1000)
    world.state:SetCounts({})
    test.assertEqual("Bank", routeOf("Morning Glory Dew"), "38 in bank covers the 20: the Bank group")
    test.assertEqual("Bank", routeOf("Major Healing Potion"), "2 in bank covers part of the 5: its row is first")
end)

test.test("bank first split: the banked part shows under Bank, the remainder under the source", function()
    local world = newWorld({ carry(100, 10), carry(200, 5), carry(300, 4) })
    local record = { displayName = "Aria", linkedLists = {}, ignores = {},
        profiles = { { id = "custom", name = "Custom", lists = {} } }, selectedProfile = "custom" }
    world.state.Character = function()
        return record
    end
    world.state:SetSource(100, "vendor")
    world.state:SetSource(200, "vendor")
    world.state:SetSource(300, "vendor")
    world.window:Show()
    addon.BankSnapshot.Record(world.bank, { [100] = 8, [200] = 9 }, 1000)
    world.state:SetCounts({})
    local function rowsOf(name)
        local found = {}
        local index
        for index = 1, #world.kitCheck.rows do
            local row = world.kitCheck.rows[index]
            if row:IsVisible() and row.name.text == name then
                table.insert(found, row)
            end
        end
        return found
    end
    local dew = rowsOf("Morning Glory Dew")
    test.assertEqual(2, #dew, "10 needed, 8 in the bank: two rows")
    test.assertEqual("Bank", dew[1].group)
    test.assertEqual(addon.KitCheck.CountText(0, 8), dew[1].count.text)
    test.assertEqual("(8 in bank)", dew[1].bank.text.text)
    test.assertEqual("Vendor", dew[2].group)
    test.assertEqual(addon.KitCheck.CountText(8, 10), dew[2].count.text, "2 left to buy")
    test.assertFalse(dew[2].bank:IsShown(), "the bank hint stays on the Bank row")
    local potion = rowsOf("Major Healing Potion")
    test.assertEqual(1, #potion, "the bank covers it all: Bank only")
    test.assertEqual("Bank", potion[1].group)
    local elixir = rowsOf("Elixir of the Mongoose")
    test.assertEqual(1, #elixir, "nothing banked: the source alone")
    test.assertEqual("Vendor", elixir[1].group)
end)

test.test("an uncovered Craft's Leave behind row warns: Storage is covered, not enough to craft", function()
    local lines = addon.KitCheck.WarningLines({ extra = 5 }, { action = "craft" }, true)
    test.assertEqual(addon.RowRoutes.CRAFT_UNCOVERED, lines[1])
    test.assertEqual("Storage is covered, not enough to craft", lines[1])
    test.assertEqual(0, #addon.KitCheck.WarningLines({ extra = 0 }, { action = "craft" }, true))
    test.assertEqual(0, #addon.KitCheck.WarningLines({ extra = 5 }, { action = "craft" }, false))
end)
