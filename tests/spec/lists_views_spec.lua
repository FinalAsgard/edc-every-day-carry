local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon(
    "Core/Profiles.lua",
    "Core/Ignores.lua",
    "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua",
    "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua",
    "Core/SettingsModel.lua",
    "Core/WindowModel.lua",
    "Core/Requirement.lua",
    "Core/ListEditing.lua",
    "Core/DropResolution.lua",
    "Core/ProfileEditorModel.lua",
    "Core/EditableList.lua",
    "Core/CarrySummary.lua",
    "Core/Library.lua",
    "Core/ActiveRequirements.lua",
    "Core/CarryState.lua",
    "Core/SupplyPlan.lua",
    "Core/SupplyGroups.lua",
    "Core/Exclusions.lua",
    "Core/PlaceJobs.lua",
    "Core/BankSnapshot.lua",
    "Core/CharacterSnapshot.lua",
    "Adapters/Theme.lua",
    "Adapters/ItemInfo.lua",
    "Adapters/ItemTooltip.lua",
    "Adapters/ListsMenu.lua",
    "Adapters/KitCheck.lua",
    "Adapters/BaseEditor.lua",
    "Adapters/MyLists.lua",
    "Adapters/MissionProfiles.lua",
    "Adapters/StorageEditor.lua",
    "Adapters/NewListDialog.lua",
    "Adapters/LibraryBrowser.lua",
    "Adapters/CategorySettings.lua",
    "Adapters/CharacterSettings.lua",
    "Adapters/ExclusionSettings.lua",
    "Adapters/EdcWindow.lua"
)

local NAMES = { [100] = "Morning Glory Dew", [200] = "Major Healing Potion", [300] = "Elixir of the Mongoose" }

local function carry(itemID, count)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = false, anyRank = false }
end

-- The New list dialog's category menu row named `text` (shown), or nil.
local function dialogItem(world, text)
    local index
    for index = 1, #world.dialog.menuItems do
        local item = world.dialog.menuItems[index]
        if item:IsVisible() and item.label.text == text then
            return item
        end
    end
end

-- Opens the dialog's category drop-down if it's closed.
local function openCategories(world)
    if not world.dialog:IsCategoryMenuOpen() then
        world.dialog.picker.scripts.OnClick(world.dialog.picker, "LeftButton")
    end
end

local function chooseNewCategory(world)
    openCategories(world)
    local item = dialogItem(world, "+ New category")
    item.scripts.OnClick(item, "LeftButton")
end

-- The window with every view, as EveryDayCarry.lua builds it, over a saved
-- database with one character, "aria".
local function newWorld(base)
    local timers = {}
    local cursor = {}
    local environment = FakeFrames.install({
        GetCursorInfo = function()
            if cursor.item ~= nil then
                return "item", cursor.item
            end
        end,
        ClearCursor = function()
            cursor.item = nil
        end,
        C_Item = {
            GetItemInfo = function(itemID)
                return NAMES[itemID] or ("Thing " .. tostring(itemID)), nil, 1, 1, 1, "", "", 20, "", "icon"
            end,
            GetItemInfoInstant = function(value)
                if type(value) == "number" then
                    return value
                end
            end,
            RequestLoadItemDataByID = function() end,
        },
        C_Timer = {
            After = function(_, callback)
                table.insert(timers, callback)
            end,
        },
    })
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.aria.characterList = base or {}
    local library = addon.Library.Create(database)
    local itemInfo = addon.ItemInfo.Create(environment)
    local state = addon.CarryState.Create({
        base = database.characters.aria.characterList,
        universal = database.universalList,
        nameOf = function(itemID)
            return itemInfo:Name(itemID)
        end,
        library = library,
        characterKey = "aria",
    })
    local world = { environment = environment, database = database, library = library, state = state,
        timers = timers, cursor = cursor, newListOpened = 0 }
    local window
    world.dialog = addon.NewListDialog.Create({
        environment = environment,
        state = state,
        characterName = function()
            return "Aria"
        end,
        onCreated = function(id)
            window:EditList(id)
        end,
    })
    local function openNewList(onCreated)
        world.newListOpened = world.newListOpened + 1
        world.dialog:Show(window.frame, onCreated)
    end
    world.place = { zone = "Stormwind City", subzone = "Trade District" }
    world.exclusions = addon.Exclusions.Create(database.exclusions)
    world.kitCheck = addon.KitCheck.Create({ environment = environment, state = state, itemInfo = itemInfo,
        onNewList = openNewList, onEdit = function(profileId, listId)
            window:EditFromKit(profileId, listId)
        end, onSetStorage = function(itemID)
            window:EditStorage(itemID)
        end, exclusions = world.exclusions, zone = function()
            return world.place.zone, world.place.subzone
        end })
    world.lists = addon.MyLists.Create({ environment = environment, state = state, itemInfo = itemInfo,
        onSetStorage = function(itemID)
            window:EditStorage(itemID)
        end, onNewList = openNewList, onAddExisting = function()
            window:ShowPage("library")
        end })
    world.profiles = addon.MissionProfiles.Create({ environment = environment, state = state, itemInfo = itemInfo,
        onSetStorage = function(itemID)
            window:EditStorage(itemID)
        end, onNewList = openNewList, characterName = function()
            return "Aria"
        end })
    world.storage = addon.StorageEditor.Create({ environment = environment, state = state, itemInfo = itemInfo,
        characterName = function()
            return "Aria"
        end })
    world.browser = addon.LibraryBrowser.Create({ environment = environment, state = state, itemInfo = itemInfo,
        onCopied = function(id)
            window:EditList(id)
        end })
    world.categories = addon.CategorySettings.Create({ environment = environment, state = state })
    world.characters = addon.CharacterSettings.Create({ environment = environment, state = state })
    world.excluded = addon.ExclusionSettings.Create({ environment = environment, exclusions = world.exclusions })
    window = addon.EdcWindow.Create({
        environment = environment,
        settings = addon.SettingsModel.Create({}),
        model = addon.WindowModel.Create(),
        version = "1.0",
        views = {
            compact = world.kitCheck,
            base = addon.BaseEditor.Create({ environment = environment, state = state, itemInfo = itemInfo }),
            profiles = world.profiles,
            lists = world.lists,
            storage = world.storage,
            library = world.browser,
        },
        settingsCards = { world.categories, world.excluded, world.characters },
    })
    world.window = window
    return world
end

local function texts(world, frame)
    return table.concat(FakeFrames.visibleTexts(world.environment, frame or world.window.frame), "\n")
end

local function click(frame, mouseButton)
    frame.scripts.OnClick(frame, mouseButton or "LeftButton")
end

-- A list made straight in the library, with items, for the views to show.
local function makeList(world, name, category, items, active)
    local id = world.library:CreateList(name, "aria", category)
    local index
    for index = 1, #(items or {}) do
        table.insert(world.database.lists[id].items, items[index])
    end
    if active then
        addon.Profiles.SetChecked(world.library:Character("aria"), "custom", id, true)
    end
    world.state:Changed()
    return id
end

local function menuEntry(world, label)
    local menu = world.kitCheck.menu
    local index
    for index = 1, #menu.items do
        local item = menu.items[index]
        if item:IsVisible() and item.label.text == label then
            return item
        end
    end
    error("no dropdown entry " .. label)
end

test.test("the header shows the profile picker, and on Custom a Lists chip with a gray 0", function()
    local world = newWorld()
    world.window:Show()

    test.assertEqual("Custom", world.kitCheck.profilePicker.label.text)
    local badge = world.kitCheck.listsChip.badge
    test.assertTrue(world.kitCheck.listsChip:IsShown())
    test.assertEqual("0", badge.count.text)
    test.assertEqual(addon.Theme.COLORS.raised[1], badge.fill.color[1])
    test.assertContains(texts(world), "Lists")
end)

test.test("with lists on the badge turns gold", function()
    local world = newWorld()
    makeList(world, "Molten Core", "cat3", {}, true)
    makeList(world, "Healer", "cat1", {}, true)
    makeList(world, "Tank", "cat1", {}, false)
    world.window:Show()

    local badge = world.kitCheck.listsChip.badge
    test.assertEqual("2", badge.count.text)
    test.assertEqual(addon.Theme.COLORS.badgeGold[1], badge.fill.color[1])
end)

local function profileEntry(world, label)
    local menu = world.kitCheck.profileMenu
    local index
    for index = 1, #menu.items do
        local item = menu.items[index]
        if item:IsVisible() and item.label.text == label then
            return item
        end
    end
    error("no profile entry " .. label)
end

test.test("picking a profile on the Kit check switches its lists in place; Lists shows only on Custom", function()
    local world = newWorld()
    local forge = makeList(world, "Forge Work", "cat4", { carry(300, 1) })
    makeList(world, "Healer", "cat1", { carry(200, 5) }, true)
    local crafting = world.state:CreateProfile("Crafting")
    world.state:SetChecked(crafting, forge, true)
    world.window:Show()
    test.assertContains(texts(world), "Major Healing Potion")

    click(world.kitCheck.profilePicker)
    local shown = texts(world, world.kitCheck.profileMenu)
    test.assertContains(shown, "Custom")
    test.assertContains(shown, "Crafting")
    test.assertFalse(profileEntry(world, "Custom").box:IsShown(), "no checkboxes: only one is picked")
    test.assertTrue(profileEntry(world, "Custom").picked)
    test.assertTrue(profileEntry(world, "Custom").fill:IsShown(), "the picked one is filled")
    test.assertEqual("Custom", world.kitCheck.profileMenu.items[2].label.text, "Custom is always last")
    test.assertEqual("Mission:", world.kitCheck.profilePicker.prefix.text)
    click(profileEntry(world, "Crafting"))

    test.assertFalse(world.kitCheck.profileCatcher:IsShown(), "picking closes the dropdown")
    test.assertEqual(crafting, world.database.characters.aria.selectedProfile)
    test.assertEqual("Crafting", world.kitCheck.profilePicker.label.text)
    test.assertFalse(world.kitCheck.listsChip:IsShown(), "no Lists dropdown off Custom")
    local now = texts(world)
    test.assertContains(now, "Elixir of the Mongoose")
    test.assertEqual(nil, string.find(now, "Major Healing Potion", 1, true), "Custom's list is off")

    click(world.kitCheck.profilePicker)
    click(profileEntry(world, "Custom"))
    test.assertTrue(world.kitCheck.listsChip:IsShown())
    test.assertContains(texts(world), "Major Healing Potion")
end)

test.test("the dropdown lists the character's lists under category headings, with checkboxes", function()
    local world = newWorld()
    makeList(world, "Molten Core", "cat3", { carry(100, 1) }, true)
    makeList(world, "Healer", "cat1", { carry(100, 1), carry(200, 5) })
    makeList(world, "Odds", nil)
    world.window:Show()

    click(world.kitCheck.listsChip)

    local shown = texts(world, world.kitCheck.menu)
    test.assertContains(shown, "ROLE")
    test.assertContains(shown, "RAID")
    test.assertContains(shown, "UNCATEGORIZED")
    test.assertEqual(nil, string.find(shown, "DUNGEON", 1, true), "empty categories are hidden")
    test.assertContains(shown, "2 items")
    test.assertContains(shown, "New list…")
    test.assertTrue(menuEntry(world, "Molten Core").box.check:IsShown())
    test.assertFalse(menuEntry(world, "Healer").box.check:IsShown())
    -- Role comes before Raid, and Uncategorized last.
    local role = menuEntry(world, "Healer").points[1][5]
    local raid = menuEntry(world, "Molten Core").points[1][5]
    local odds = menuEntry(world, "Odds").points[1][5]
    test.assertTrue(role > raid and raid > odds, "rows follow the category order")
end)

test.test("a checkbox switches a list on and off, saved per character, and the menu stays open", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1", { carry(200, 5) })
    world.window:Show()
    click(world.kitCheck.listsChip)

    click(menuEntry(world, "Healer"))

    test.assertTrue(world.database.characters.aria.profiles[1].lists[id])
    test.assertTrue(world.kitCheck.menuCatcher:IsShown())
    test.assertTrue(menuEntry(world, "Healer").box.check:IsShown())
    test.assertEqual("1", world.kitCheck.listsChip.badge.count.text)
    test.assertContains(texts(world), "Major Healing Potion", "the Kit check takes the list in at once")
    test.assertContains(texts(world), "Healer", "the row names the deciding list")

    click(menuEntry(world, "Healer"))
    test.assertEqual(nil, world.database.characters.aria.profiles[1].lists[id])
    click(world.kitCheck.menuCatcher)
    test.assertFalse(world.kitCheck.menuCatcher:IsShown(), "clicking elsewhere closes it")
end)

test.test("New list… in the dropdown closes it and opens the New list dialog", function()
    local world = newWorld()
    world.window:Show()
    click(world.kitCheck.listsChip)

    click(world.kitCheck.menu.newList)

    test.assertFalse(world.kitCheck.menuCatcher:IsShown())
    test.assertEqual(1, world.newListOpened)
    test.assertTrue(world.dialog:IsShown())
    local shown = texts(world, world.dialog.frame)
    test.assertContains(shown, "New list")
    test.assertContains(shown, "Name")
    test.assertContains(shown, "Category")
    test.assertContains(shown, "Role", "the drop-down shows the first category")
    test.assertContains(shown, "Linked to Aria and saved in your library.")
end)

test.test("the dialog creates the list in the chosen category, linked here, and opens it", function()
    local world = newWorld()
    world.window:Show()
    world.dialog:Show(world.window.frame)
    test.assertEqual("cat1", world.dialog.categoryId, "the first category (Role) starts picked")

    local box = world.dialog.nameBox
    box:SetText("Blackwing Lair")
    test.assertEqual("Role", world.dialog.picker.label.text)
    openCategories(world)
    click(dialogItem(world, "Raid"))
    test.assertFalse(world.dialog:IsCategoryMenuOpen(), "choosing closes the drop-down")
    test.assertEqual("Raid", world.dialog.picker.label.text)
    box.scripts.OnEnterPressed(box)

    test.assertFalse(world.dialog:IsShown())
    local linked = world.library:Linked("aria")
    test.assertEqual(1, #linked)
    test.assertEqual("Blackwing Lair", linked[1].list.name)
    test.assertEqual("cat3", linked[1].list.categoryId)
    test.assertTrue(world.window.model:IsExpanded())
    test.assertEqual("lists", world.window.model.page)
    test.assertEqual(linked[1].id, world.lists.editing, "the new list opens in the editor")
    test.assertContains(texts(world), "Blackwing Lair")
    test.assertEqual("Raid", world.lists.editor.subheading.text)
end)

test.test("the dialog refuses an empty name and Cancel makes nothing", function()
    local world = newWorld()
    world.window:Show()
    world.dialog:Show(world.window.frame)

    world.dialog.nameBox:SetText("   ")
    click(world.dialog.createButton)
    test.assertTrue(world.dialog:IsShown())
    test.assertContains(texts(world, world.dialog.frame), "Give the list a name.")

    click(world.dialog.cancelButton)
    test.assertFalse(world.dialog:IsShown())
    test.assertEqual(nil, next(world.database.lists))
end)

local function openMyLists(world)
    world.window:Show()
    world.window:ShowPage("lists")
end

test.test("the side panel shows Base loadout, Mission profiles, My lists and Library, then Settings and the version", function()
    local world = newWorld()
    openMyLists(world)

    local shown = texts(world)
    test.assertContains(shown, "Base loadout")
    test.assertContains(shown, "Mission profiles")
    test.assertContains(shown, "My lists")
    test.assertContains(shown, "Library")
    test.assertContains(shown, "Settings")
    test.assertContains(shown, "v1.0")
end)

test.test("My lists groups the lists by category, each with its item count, and no switches", function()
    local world = newWorld()
    makeList(world, "Molten Core", "cat3", { carry(100, 1), carry(200, 1), carry(300, 1) }, true)
    makeList(world, "Healer", "cat1", { carry(200, 5) })
    openMyLists(world)

    local shown = texts(world)
    test.assertContains(shown, "2 lists")
    test.assertContains(shown, "ROLE")
    test.assertContains(shown, "RAID")
    test.assertContains(shown, "3 items")
    test.assertContains(shown, "1 item")
    test.assertContains(shown, "Click a list to edit its items.")
    test.assertEqual("Healer", world.lists.rows[1].name.text)
    test.assertEqual(nil, world.lists.rows[1].switch, "lists are switched by profiles, not here")
    test.assertEqual(nil, string.find(shown, " on", 1, true))
end)

local function kitRow(world, name)
    local index
    for index = 1, #world.kitCheck.rows do
        local row = world.kitCheck.rows[index]
        if row:IsVisible() and row.name.text == name then
            return row
        end
    end
    error("no Kit check row " .. name)
end

test.test("a pooled Kit check row wraps its source again after a clipped Craft shortfall line (PR #164)", function()
    local world = newWorld({ carry(300, 1) })
    table.insert(world.database.universalList, carry(100, 2))
    world.window:Show()
    local row = kitRow(world, "Morning Glory Dew")
    row.source:SetWordWrap(false)
    world.kitCheck:Refresh()
    test.assertEqual(true, kitRow(world, "Morning Glory Dew").source.wordWrap)
end)

test.test("hiding the Kit check page closes an open row menu (PR #164)", function()
    local world = newWorld({ carry(300, 1) })
    table.insert(world.database.universalList, carry(100, 2))
    world.window:Show()
    click(kitRow(world, "Morning Glory Dew"), "RightButton")
    test.assertTrue(world.kitCheck.rowCatcher:IsShown())
    world.kitCheck.page.scripts.OnHide(world.kitCheck.page)
    test.assertFalse(world.kitCheck.rowCatcher:IsShown())
end)

test.test("a Kit check row offers Ignore on this character, on the list that decided it", function()
    local world = newWorld({ carry(300, 1) })
    table.insert(world.database.universalList, carry(100, 2))
    makeList(world, "Healer", "cat1", { carry(200, 5) }, true)
    world.window:Show()

    click(kitRow(world, "Morning Glory Dew"), "RightButton")
    test.assertTrue(world.kitCheck.rowCatcher:IsShown())
    test.assertContains(texts(world, world.kitCheck.rowMenu), "Ignore on this character")
    click(world.kitCheck.rowMenu.ignore)
    test.assertFalse(world.kitCheck.rowCatcher:IsShown())

    click(kitRow(world, "Major Healing Potion"), "RightButton")
    click(world.kitCheck.rowMenu.ignore)

    local shown = texts(world)
    test.assertEqual(nil, string.find(shown, "Morning Glory Dew", 1, true), "ignored items don't count")
    test.assertEqual(nil, string.find(shown, "Major Healing Potion", 1, true))
    test.assertContains(shown, "Ignoring 2 items")
    test.assertTrue(world.database.characters.aria.ignores.universal[100] ~= nil)

    click(kitRow(world, "Elixir of the Mongoose"), "RightButton")
    click(world.kitCheck.rowMenu.ignore)
    test.assertTrue(world.database.characters.aria.ignores.character[300] ~= nil, "the character's own list too")
    test.assertContains(texts(world), "Ignoring 3 items")
end)

test.test("the Ignoring line counts only the lists that count now: a profile that leaves a list off hides its ignores", function()
    local world = newWorld({ carry(300, 1) })
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5) }, true)
    world.window:Show()
    click(kitRow(world, "Major Healing Potion"), "RightButton")
    click(world.kitCheck.rowMenu.ignore)
    test.assertContains(texts(world), "Ignoring 1 item")

    local questing = world.state:CreateProfile("Questing")
    world.state:SelectProfile(questing)
    test.assertEqual(0, #world.state:Ignored(), "Healer isn't on in Questing")
    test.assertEqual(nil, string.find(texts(world), "Ignoring", 1, true))
    test.assertTrue(world.database.characters.aria.ignores[healer][200] ~= nil, "the ignore is kept")

    world.state:SelectProfile("custom")
    test.assertContains(texts(world), "Ignoring 1 item")
end)

test.test("the Ignoring line opens the ignored items, and × stops ignoring one", function()
    local world = newWorld()
    table.insert(world.database.universalList, carry(100, 2))
    world.state:Ignore("universal", 100)
    world.window:Show()

    test.assertContains(texts(world), "SQUARED AWAY")
    test.assertContains(texts(world), "Ignoring 1 item")
    local block = world.kitCheck.ignored
    test.assertFalse(block.rows[1]:IsShown(), "closed at first")
    local before = world.kitCheck:Height()
    click(block.toggle)
    test.assertTrue(block.rows[1]:IsShown())
    test.assertEqual("Morning Glory Dew", block.rows[1].name.text)
    test.assertEqual("· Universal", block.rows[1].list.text)
    test.assertTrue(world.kitCheck:Height() > before, "the window grows to fit them")

    click(block.rows[1].stop)
    test.assertFalse(world.state:IsIgnored("universal", 100))
    test.assertFalse(block:IsShown(), "nothing ignored: no line")
    test.assertContains(texts(world), "Morning Glory Dew")
end)

test.test("in a shared list's editor a row can be ignored, and shows dimmed until unignored", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1", { carry(200, 5) })
    openMyLists(world)
    click(world.lists.rows[1])
    local editor = world.lists.editor

    editor.rows[1].scripts.OnMouseUp(editor.rows[1], "RightButton")
    local ignore
    local index
    for index = 1, #editor.menu.items do
        if editor.menu.items[index]:IsVisible() and editor.menu.items[index].label.text == "Ignore on this character" then
            ignore = editor.menu.items[index]
        end
    end
    test.assertTrue(ignore ~= nil)
    click(ignore)

    test.assertTrue(world.state:IsIgnored(id, 200))
    test.assertEqual(addon.BaseEditor.IGNORED_ALPHA, editor.rows[1].alpha)
    test.assertEqual("ignored", editor.rows[1].tag.label.text)
    editor.rows[1].scripts.OnMouseUp(editor.rows[1], "RightButton")
    test.assertContains(texts(world, editor.menu), "Stop ignoring")
end)

test.test("the Base kit offers ignores on both tabs: Universal and the character's own", function()
    local world = newWorld({ carry(300, 1) })
    table.insert(world.database.universalList, carry(100, 2))
    world.window:Show()
    world.window:ToggleView()
    world.window:ShowPage("base")
    local editor = world.window.views.base

    editor.rows[1].scripts.OnMouseUp(editor.rows[1], "RightButton")
    test.assertContains(texts(world, editor.menu), "Ignore on this character")
    editor:CloseMenu()

    editor:SelectTab("universal")
    editor.rows[1].scripts.OnMouseUp(editor.rows[1], "RightButton")
    test.assertContains(texts(world, editor.menu), "Ignore on this character")
end)

local function heading(headings, label)
    local index
    for index = 1, #headings do
        if headings[index]:IsVisible() and headings[index].label.text == label then
            return headings[index]
        end
    end
    error("no heading " .. label)
end

test.test("the Custom Lists dropdown has plain headings, with lists a step in under each", function()
    local world = newWorld()
    local smithing = world.library:AddSubcategory("cat4", "Blacksmithing")
    makeList(world, "Mining", "cat4", {})
    makeList(world, "Forge Work", smithing, {}, true)
    world.window:Show()
    click(world.kitCheck.listsChip)

    local professions = heading(world.kitCheck.menu.headings, "PROFESSIONS")
    local blacksmithing = heading(world.kitCheck.menu.headings, "BLACKSMITHING")
    test.assertEqual(nil, professions.box, "no checkbox on a heading")
    test.assertEqual(nil, professions.scripts.OnClick)
    test.assertEqual(0, professions.points[1][4])
    test.assertEqual(12, blacksmithing.points[1][4], "a subcategory sits a step in")
    test.assertEqual(12, menuEntry(world, "Mining").points[1][4], "a category's list sits a step in")
    test.assertEqual(24, menuEntry(world, "Forge Work").points[1][4], "a subcategory's list sits two steps in")
end)

test.test("a long Lists dropdown scrolls, with New list... still in view below it", function()
    local world = newWorld()
    local index
    for index = 1, 40 do
        makeList(world, "List " .. index, "cat1", {})
    end
    world.window:Show()
    click(world.kitCheck.listsChip)

    local menu = world.kitCheck.menu
    test.assertEqual(addon.ListsMenu.MENU_MAX_HEIGHT, menu.scroll.viewHeight, "the lists show in a bounded viewport")
    test.assertTrue(menu.scroll.contentHeight > menu.scroll.viewHeight, "the rest scrolls")
    test.assertTrue(menu:GetHeight() < addon.ListsMenu.MENU_MAX_HEIGHT + 100, "the menu stays on screen")
    test.assertTrue(menu.newList:IsVisible(), "New list... is outside the scroll")
    menu.scroll.scripts.OnMouseWheel(menu.scroll, -1)
    test.assertTrue(menu.scroll.offset > 0, "the wheel scrolls the lists")
end)

test.test("a character from before the starter kit sees a one-time Universal note until it's dismissed", function()
    local world = newWorld()
    world.database.characters.aria.notes = { universal = true }
    world.window:Show()
    local before = world.kitCheck:Height()
    world.state:Changed()

    test.assertTrue(world.kitCheck.note:IsShown())
    test.assertContains(texts(world), "a Universal list that every character shares")
    click(world.kitCheck.note.close)

    test.assertFalse(world.kitCheck.note:IsShown())
    test.assertEqual(nil, world.database.characters.aria.notes.universal, "not shown again")
    test.assertTrue(world.kitCheck:Height() <= before)
end)

local function openProfiles(world)
    world.window:Show()
    world.window:ShowPage("profiles")
end

-- Opens the profile picker's dropdown and returns the entry named `name`.
local function pickerEntry(world, name)
    if world.profiles.profileCatcher == nil or not world.profiles.profileCatcher:IsShown() then
        click(world.profiles.picker)
    end
    if name == "New profile…" then
        return world.profiles.profileMenu.newProfile
    end
    local index
    for index = 1, #world.profiles.menuItems do
        local item = world.profiles.menuItems[index]
        if item:IsVisible() and item.label.text == name then
            return item
        end
    end
    error("no profile entry " .. name)
end

-- Opens the editor's Lists dropdown and returns its entry named `name`.
local function profileListEntry(world, name)
    if not world.profiles.listsMenu or not world.profiles.listsMenu:IsShown() then
        click(world.profiles.listsChip)
    end
    local menu = world.profiles.listsMenu.menu
    local index
    for index = 1, #menu.items do
        if menu.items[index]:IsVisible() and menu.items[index].label.text == name then
            return menu.items[index]
        end
    end
    error("no list entry " .. name)
end

-- The editor's item rows (shown), as "list|item" in screen order.
local function editorRows(world)
    local found = {}
    local index
    for index = 1, #world.profiles.rows do
        local row = world.profiles.rows[index]
        if row:IsVisible() and row.itemID ~= nil then
            table.insert(found, { row = row, name = row.name.text, listId = row.listId, mode = row.mode })
        end
    end
    return found
end

local function editorRow(world, name, mode)
    local rows = editorRows(world)
    local index
    for index = 1, #rows do
        if rows[index].name == name and (mode == nil or rows[index].mode == mode) then
            return rows[index].row
        end
    end
    error("no editor row " .. name)
end

test.test("the picker lists this character's profiles but Custom, and picking one views it", function()
    local world = newWorld()
    local healerId = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local raidId = makeList(world, "Molten Core", "cat3", { carry(300, 2) })
    local questing = world.state:CreateProfile("Questing")
    local raid = world.state:CreateProfile("Raid")
    world.state:SetChecked(questing, healerId, true)
    world.state:SetChecked(raid, raidId, true)
    world.state:SelectProfile(questing)
    openProfiles(world)

    test.assertEqual("Questing", world.profiles.picker.label.text, "it opens on the profile picked on the Kit check")
    test.assertContains(texts(world), "Major Healing Potion")
    test.assertEqual(nil, string.find(texts(world), "Elixir of the Mongoose", 1, true))
    local index
    pickerEntry(world, "Raid")
    for index = 1, #world.profiles.menuItems do
        local item = world.profiles.menuItems[index]
        test.assertFalse(item:IsVisible() and item.label.text == "Custom", "Custom isn't a profile here")
    end

    click(pickerEntry(world, "Raid"))

    test.assertFalse(world.profiles.profileCatcher:IsShown(), "picking closes the dropdown")
    test.assertEqual("Raid", world.profiles.picker.label.text)
    test.assertContains(texts(world), "Elixir of the Mongoose")
    test.assertEqual(nil, string.find(texts(world), "Major Healing Potion", 1, true))
    test.assertEqual(questing, world.state:SelectedProfile().id, "viewing doesn't pick it on the Kit check")
end)

test.test("with only Custom, Mission profiles asks for a first profile", function()
    local world = newWorld()
    makeList(world, "Healer", "cat1", {}, true)
    openProfiles(world)

    test.assertEqual(nil, world.profiles.chosen)
    test.assertContains(texts(world), "No profiles yet.")
    test.assertFalse(world.profiles.listsChip:IsShown())
    test.assertTrue(pickerEntry(world, "New profile…"):IsShown())
end)

test.test("New profile starts blank and opens the Lists dropdown once it is named", function()
    local world = newWorld()
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5) }, true)
    openProfiles(world)

    click(pickerEntry(world, "New profile…"))
    local box = world.profiles.newBox
    test.assertTrue(box:IsShown())
    test.assertTrue(box.placeholder:IsShown())
    box:SetText("H")
    box.scripts.OnTextChanged(box)
    test.assertFalse(box.placeholder:IsShown(), "typing hides the placeholder")
    box:SetText("")
    box.scripts.OnTextChanged(box)
    test.assertTrue(box.placeholder:IsShown())
    box:SetText("Custom")
    box.scripts.OnEnterPressed(box)
    test.assertContains(texts(world), "There's already a profile called that.")
    test.assertTrue(box:IsShown(), "still naming it")
    box:SetText("Healing Dungeon")
    box.scripts.OnEnterPressed(box)

    test.assertFalse(box:IsShown())
    test.assertEqual("Healing Dungeon", world.profiles.picker.label.text)
    test.assertTrue(world.profiles.listsMenu:IsShown(), "the Lists dropdown opens by itself")
    local id = world.profiles.chosen
    test.assertFalse(world.state:IsChecked(id, healer), "it starts blank")
    test.assertEqual(nil, string.find(texts(world), "Major Healing Potion", 1, true))

    click(profileListEntry(world, "Healer"))
    test.assertTrue(world.state:IsChecked(id, healer))
    test.assertTrue(world.profiles.listsMenu:IsShown(), "ticking keeps it open")
    test.assertTrue(profileListEntry(world, "Healer").box.check:IsShown())
    test.assertEqual("1", world.profiles.listsChip.badge.count.text)
    test.assertContains(texts(world, world.profiles.page), "Major Healing Potion")
    test.assertEqual("custom", world.database.characters.aria.selectedProfile,
        "setting a profile up doesn't pick it")
    click(profileListEntry(world, "Healer"))
    test.assertFalse(world.state:IsChecked(id, healer), "unticking takes the list out again")
end)

test.test("the pencil renames the viewed profile and the bin deletes it after asking", function()
    local world = newWorld()
    local questing = world.state:CreateProfile("Questing")
    world.state:SelectProfile(questing)
    openProfiles(world)

    click(world.profiles.rename)
    local box = world.profiles.renameBox
    test.assertTrue(box:IsShown())
    box:SetText("Leveling")
    box.scripts.OnEnterPressed(box)
    test.assertEqual("Leveling", world.profiles.picker.label.text)
    test.assertEqual("Leveling", world.kitCheck.profilePicker.label.text)

    click(world.profiles.delete)
    test.assertTrue(world.profiles.confirm:IsShown())
    test.assertContains(texts(world, world.profiles.confirm), "Delete Leveling?")
    test.assertContains(texts(world, world.profiles.confirm), "The Kit check goes back to Custom.")
    click(world.profiles.confirm.ok)

    test.assertEqual(1, #world.database.characters.aria.profiles)
    test.assertEqual("Custom", world.kitCheck.profilePicker.label.text)
    test.assertContains(texts(world), "No profiles yet.")
end)

test.test("the editor has On Hand and Leave Behind, a heading per ticked list, Universal and the character first", function()
    local world = newWorld({ carry(100, 1) })
    table.insert(world.database.universalList, carry(300, 4))
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5), { itemID = 400, mode = "limit", count = 3,
        allowExtras = false, anyRank = false } })
    makeList(world, "Unused", "cat3", { carry(500, 1) })
    local raid = makeList(world, "Molten Core", "cat3", {})
    local trip = world.state:CreateProfile("Trip")
    world.state:SetChecked(trip, healer, true)
    world.state:SetChecked(trip, raid, true)
    world.state:SelectProfile(trip)
    openProfiles(world)

    local shown = texts(world, world.profiles.page)
    test.assertContains(shown, "ON HAND")
    test.assertContains(shown, "3 items")
    test.assertContains(shown, "LEAVE BEHIND")
    test.assertContains(shown, "1 item")
    test.assertEqual(nil, string.find(shown, "Unused", 1, true), "an unticked list isn't shown")
    local rows = editorRows(world)
    local order = {}
    local index
    for index = 1, #rows do
        order[index] = rows[index].name .. ":" .. rows[index].mode
    end
    test.assertEqual("Elixir of the Mongoose:carry,Morning Glory Dew:carry,Major Healing Potion:carry,Thing 400:limit",
        table.concat(order, ","), "Universal, then the character's list, then the lists; Carry before Limit")
    -- Every list has a heading in both sections, even when it has nothing of that kind.
    local heads = {}
    for index = 1, #world.profiles.groupHeadings do
        if world.profiles.groupHeadings[index]:IsVisible() then
            table.insert(heads, world.profiles.groupHeadings[index].text.text)
        end
    end
    test.assertEqual(8, #heads, "four lists under each of the two sections")
    test.assertContains(shown, "Nothing here yet.")
end)

test.test("a list's heading shows who shares it and which other profiles use it, and hides the line otherwise", function()
    local world = newWorld()
    local shared = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local plain = makeList(world, "Solo", "cat1", { carry(100, 1) })
    world.database.characters.brin = addon.Persistence.NewCharacter("Brin")
    world.database.characters.brin.linkedLists[shared] = true
    local trip = world.state:CreateProfile("Trip")
    local raid = world.state:CreateProfile("Raid")
    world.state:SetChecked(trip, shared, true)
    world.state:SetChecked(trip, plain, true)
    world.state:SetChecked(raid, shared, true)
    world.state:SelectProfile(trip)
    openProfiles(world)

    local shown = texts(world, world.profiles.page)
    test.assertContains(shown, "List shared with Brin · Also in Raid")
    local count = select(2, string.gsub(shown, "List shared with Brin", ""))
    test.assertEqual(2, count, "once under each section")
    test.assertEqual(nil, string.find(shown, "Also in Trip", 1, true), "the viewed profile isn't named")
    world.state:SetChecked(raid, shared, false)
    world.state:SelectProfile(trip)
    world.state:Changed()
    test.assertContains(texts(world, world.profiles.page), "List shared with Brin")
    test.assertEqual(nil, string.find(texts(world, world.profiles.page), "Also in", 1, true))
end)

test.test("the profile editor's section headings are colored, count items, and carry an info tooltip", function()
    local world = newWorld({ carry(100, 1) })
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5), { itemID = 400, mode = "limit", count = 3,
        allowExtras = false, anyRank = false } })
    local trip = world.state:CreateProfile("Trip")
    world.state:SetChecked(trip, healer, true)
    world.state:SelectProfile(trip)
    openProfiles(world)

    local shown = texts(world, world.profiles.page)
    test.assertContains(shown, "ON HAND")
    test.assertContains(shown, "2 items")
    test.assertContains(shown, "LEAVE BEHIND")
    test.assertContains(shown, "1 item")
    local heads = world.profiles.sectionHeadings
    test.assertEqual("On Hand: items this profile has you carry.", heads[1].info.lines[1])
    test.assertEqual("Leave Behind: items this profile limits, so extras are left behind.", heads[2].info.lines[1])
    test.assertTrue(heads[1].hint == nil)
    test.assertFalse(shown:find("bring exactly", 1, true) ~= nil)
    test.assertFalse(shown:find("carry at most", 1, true) ~= nil)
    test.assertTrue(heads[1].info:IsShown())
    test.assertEqual("Interface\\FriendsFrame\\InformationIcon", heads[1].info.texture.texture)
end)

test.test("Set storage amount in the profile editor opens Manage Storage on that item", function()
    local world = newWorld()
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local trip = world.state:CreateProfile("Trip")
    world.state:SetChecked(trip, healer, true)
    world.state:SelectProfile(trip)
    openProfiles(world)
    local row = editorRow(world, "Major Healing Potion")
    row.scripts.OnMouseUp(row, "RightButton")
    local menu = world.profiles.menu
    local at
    local index
    for index = 1, #menu.items do
        if menu.items[index]:IsVisible() and menu.items[index].label.text == "Set storage amount" then
            at = index
        end
    end
    test.assertTrue(at ~= nil)
    click(menu.items[at])
    test.assertEqual("storage", world.window.model.page)
    test.assertEqual(1, world.database.characters.aria.storage[200])
end)

test.test("hiding the Mission profiles page closes its row menu and both dropdowns", function()
    local world = newWorld()
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local trip = world.state:CreateProfile("Trip")
    world.state:SetChecked(trip, healer, true)
    world.state:SelectProfile(trip)
    openProfiles(world)
    local profiles = world.profiles

    world.profiles:OpenRowMenu(editorRow(world, "Major Healing Potion", "carry"))
    test.assertTrue(profiles.menuCatcher:IsShown())
    profiles.page.scripts.OnHide(profiles.page)
    test.assertFalse(profiles.menuCatcher:IsShown(), "the row menu")

    click(profiles.picker)
    test.assertTrue(profiles.profileCatcher:IsShown())
    profiles.page.scripts.OnHide(profiles.page)
    test.assertFalse(profiles.profileCatcher:IsShown(), "the profile dropdown")

    click(profiles.listsChip)
    test.assertTrue(profiles.listsMenu:IsShown())
    profiles.page.scripts.OnHide(profiles.page)
    test.assertFalse(profiles.listsMenu:IsShown(), "the Lists dropdown")
end)

test.test("editing a row in the profile editor changes the list itself", function()
    local world = newWorld()
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local trip = world.state:CreateProfile("Trip")
    world.state:SetChecked(trip, healer, true)
    world.state:SelectProfile(trip)
    openProfiles(world)
    local items = world.database.lists[healer].items

    local row = editorRow(world, "Major Healing Potion", "carry")
    row.countBox:SetFocus()
    row.countBox:SetText("9")
    row.countBox.scripts.OnEditFocusLost(row.countBox)
    test.assertEqual(9, items[1].count)

    click(row.modeButton)
    test.assertEqual("limit", items[1].mode, "Carry becomes Limit")
    test.assertEqual("limit", editorRow(world, "Major Healing Potion").mode)
    click(editorRow(world, "Major Healing Potion").modeButton)
    test.assertEqual("carry", items[1].mode)

    editorRow(world, "Major Healing Potion").scripts.OnMouseUp(editorRow(world, "Major Healing Potion"), "RightButton")
    local menu = world.profiles.menu
    local labels = {}
    local index
    for index = 1, #menu.items do
        if menu.items[index]:IsVisible() then
            labels[#labels + 1] = menu.items[index].label.text
        end
    end
    test.assertEqual("Allow extras,Move to Limit,Set Source Location ›,Set Disposition ›,Set storage amount,Remove", table.concat(labels, ","))
    click(menu.items[1])
    test.assertTrue(items[1].allowExtras)

    click(editorRow(world, "Major Healing Potion").removeButton)
    test.assertEqual(0, #items, "removing takes it out of the list for everyone")
    test.assertEqual(nil, string.find(texts(world, world.profiles.page), "Major Healing Potion", 1, true))
end)

test.test("a profile editor row removed while its count box has focus saves nothing and does not error", function()
    local world = newWorld()
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local trip = world.state:CreateProfile("Trip")
    world.state:SetChecked(trip, healer, true)
    world.state:SelectProfile(trip)
    openProfiles(world)
    local row = editorRow(world, "Major Healing Potion", "carry")
    row.countBox:SetFocus()
    row.countBox:SetText("9")
    click(row.removeButton)
    test.assertEqual(nil, row.listId, "the pooled row no longer belongs to a list")
    row.countBox.scripts.OnEditFocusLost(row.countBox)
    test.assertEqual(0, #world.database.lists[healer].items)
end)

test.test("the editor edits Universal and the character's own list too", function()
    local world = newWorld({ carry(100, 1) })
    table.insert(world.database.universalList, carry(300, 4))
    local trip = world.state:CreateProfile("Trip")
    world.state:SelectProfile(trip)
    openProfiles(world)

    local row = editorRow(world, "Elixir of the Mongoose")
    row.countBox:SetFocus()
    row.countBox:SetText("7")
    row.countBox.scripts.OnEditFocusLost(row.countBox)
    test.assertEqual(7, world.database.universalList[1].count)
    click(editorRow(world, "Morning Glory Dew").removeButton)
    test.assertEqual(0, #world.database.characters.aria.characterList)
end)

-- The list heading strip for `name` in section `sectionKey`.
local function groupHeading(world, name, sectionKey)
    local index
    for index = 1, #world.profiles.groupHeadings do
        local heading = world.profiles.groupHeadings[index]
        if heading:IsVisible() and heading.text.text == name and heading.sectionKey == sectionKey then
            return heading
        end
    end
    error("no heading " .. name)
end

test.test("dropping a bag item on a list's heading adds a Carry entry under On Hand and a Limit entry under Leave Behind", function()
    local world = newWorld()
    local healer = makeList(world, "Healer", "cat1", {})
    local trip = world.state:CreateProfile("Trip")
    world.state:SetChecked(trip, healer, true)
    world.state:SelectProfile(trip)
    openProfiles(world)
    local items = world.database.lists[healer].items

    world.cursor.item = 200
    groupHeading(world, "Healer", "onHand").scripts.OnReceiveDrag(groupHeading(world, "Healer", "onHand"))
    test.assertEqual(1, #items)
    test.assertEqual("carry", items[1].mode)
    test.assertEqual(nil, world.cursor.item, "the item goes back to the bag")
    test.assertEqual("carry", editorRow(world, "Major Healing Potion").mode)

    world.cursor.item = 300
    click(groupHeading(world, "Healer", "leaveBehind"))
    test.assertEqual(2, #items)
    test.assertEqual("limit", items[2].mode)
    test.assertEqual(0, items[2].count, "a Limit entry starts at Never")
    test.assertEqual("limit", editorRow(world, "Elixir of the Mongoose").mode)

    world.cursor.item = 400
    local row = editorRow(world, "Major Healing Potion")
    row.scripts.OnReceiveDrag(row)
    test.assertEqual(3, #items, "dropping on a row adds to its list, in its section")
    test.assertEqual("carry", items[3].mode)
end)

test.test("a dropped item already on the list says so and picks out its row", function()
    local world = newWorld()
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local trip = world.state:CreateProfile("Trip")
    world.state:SetChecked(trip, healer, true)
    world.state:SelectProfile(trip)
    openProfiles(world)

    world.cursor.item = 200
    click(groupHeading(world, "Healer", "leaveBehind"))

    test.assertEqual(1, #world.database.lists[healer].items, "no duplicate row")
    test.assertEqual("carry", world.database.lists[healer].items[1].mode, "and the entry is untouched")
    test.assertEqual("Already on Healer.", world.profiles.message.text)
    local row = editorRow(world, "Major Healing Potion")
    test.assertEqual(addon.Theme.COLORS.highlight[1], row.edges[1].color[1], "its row is picked out")
    local index
    for index = 1, #world.timers do
        world.timers[index]()
    end
    test.assertEqual("", world.profiles.message.text)
    test.assertEqual(addon.Theme.COLORS.divider[1], editorRow(world, "Major Healing Potion").edges[1].color[1])
end)

test.test("a list made with New list… in the editor is ticked in the viewed profile, and the window stays", function()
    local world = newWorld()
    local trip = world.state:CreateProfile("Trip")
    world.state:SelectProfile(trip)
    openProfiles(world)

    click(world.profiles.listsChip)
    click(world.profiles.listsMenu.menu.newList)
    test.assertEqual(1, world.newListOpened)
    local box = world.dialog.nameBox
    box:SetText("Blackwing Lair")
    box.scripts.OnEnterPressed(box)

    local linked = world.library:Linked("aria")
    test.assertEqual(1, #linked)
    test.assertTrue(world.state:IsChecked(trip, linked[1].id), "ticked in the viewed profile")
    test.assertEqual(nil, world.database.characters.aria.profiles[1].lists[linked[1].id], "not in Custom")
    test.assertEqual("profiles", world.window.model.page, "still on Mission profiles")
    test.assertContains(texts(world, world.profiles.page), "Blackwing Lair")
end)

test.test("stopping using a list takes it out of every profile", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1", {}, true)
    local questing = world.state:CreateProfile("Questing")
    world.state:SetChecked(questing, id, true)

    world.state:Unlink(id)

    test.assertFalse(world.state:IsChecked("custom", id))
    test.assertFalse(world.state:IsChecked(questing, id))
    world.state:Link(id)
    test.assertFalse(world.state:IsChecked(questing, id), "linked again, it starts unchecked")
end)

test.test("with no lists, My lists says how to start, and New list opens the dialog", function()
    local world = newWorld()
    openMyLists(world)

    test.assertContains(texts(world), "No lists yet.")
    click(world.lists.newButton)
    test.assertEqual(1, world.newListOpened)
end)

local function typeIn(editor, text)
    local box = editor.addBox
    box:SetFocus()
    box:SetText(text)
    box.scripts.OnEnterPressed(box)
end

local function chooseMenu(editor, label)
    local index
    for index = 1, #editor.menu.items do
        local item = editor.menu.items[index]
        if item:IsVisible() and item.label.text == label then
            click(item)
            return
        end
    end
    error("no menu item " .. label)
end

test.test("clicking a list opens it in the full editor, and ‹ goes back", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1")
    openMyLists(world)

    click(world.lists.rows[1])
    local editor = world.lists.editor
    test.assertEqual(id, world.lists.editing)
    test.assertContains(texts(world), "Healer")
    test.assertEqual("Role", world.lists.editor.subheading.text)
    test.assertContains(texts(world), "Nothing yet. Add what this list needs on top of your Base loadout.")

    -- Add, count, mode, extras, replace with Undo, remove: the base list's
    -- whole row feature set.
    typeIn(editor, "200")
    typeIn(editor, "300")
    local items = world.database.lists[id].items
    test.assertEqual(2, #items)
    editor.rows[1].countBox:SetFocus()
    editor.rows[1].countBox:SetText("5")
    editor.rows[1].countBox:ClearFocus()
    test.assertEqual(5, items[1].count)
    editor.rows[1].scripts.OnMouseUp(editor.rows[1], "RightButton")
    chooseMenu(editor, "Allow extras")
    test.assertTrue(items[1].allowExtras)
    editor.rows[2].scripts.OnMouseUp(editor.rows[2], "RightButton")
    chooseMenu(editor, "Move to Limit")
    test.assertEqual("limit", items[2].mode)
    world.cursor.item = 100
    editor.rows[1].scripts.OnReceiveDrag(editor.rows[1])
    test.assertEqual("Dropped Morning Glory Dew on Major Healing Potion", editor.dropPopup.text.text,
        "a list's editor asks too")
    click(editor.dropPopup.replace)
    test.assertEqual(100, items[1].itemID)
    click(editor.notice.undo)
    test.assertEqual(200, items[1].itemID)
    click(editor.rows[1].removeButton)
    test.assertEqual(1, #items)
    typeIn(editor, "300")
    test.assertContains(texts(world), "Already on Healer.")
    test.assertEqual(0, #world.database.characters.aria.characterList, "the base list is untouched")

    click(editor.backButton)
    test.assertEqual(nil, world.lists.editing)
    test.assertContains(texts(world), "1 item")
end)

test.test("editing an active list updates the Kit check, naming the list", function()
    local world = newWorld()
    local id = makeList(world, "Molten Core", "cat3", {}, true)
    world.window:EditList(id)

    typeIn(world.lists.editor, "300")
    world.window:Close()

    local shown = texts(world)
    test.assertContains(shown, "Elixir of the Mongoose")
    test.assertContains(shown, "Molten Core")
end)

test.test("switching lists saves a count being typed to the list it belongs to", function()
    local world = newWorld()
    local first = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local second = makeList(world, "Tank", "cat1", { carry(200, 1) })
    world.window:EditList(first)

    local box = world.lists.editor.rows[1].countBox
    box:SetFocus()
    box:SetText("9")
    world.lists:Edit(second)

    test.assertEqual(9, world.database.lists[first].items[1].count)
    test.assertEqual(1, world.database.lists[second].items[1].count)
end)

test.test("the side panel's My lists button goes back to the overview", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1")
    world.window:EditList(id)

    click(world.window.navButtons.lists)

    test.assertEqual(nil, world.lists.editing)
    test.assertTrue(world.lists.overview:IsShown())
end)

-- Another character, "bryn" (Brin Hollowmere), with a list of its own.
local function otherCharacter(world, listName, category, items)
    world.database.characters.bryn = addon.Persistence.NewCharacter("Brin Hollowmere")
    local id = world.library:CreateList(listName, "bryn", category)
    local index
    for index = 1, #(items or {}) do
        table.insert(world.database.lists[id].items, items[index])
    end
    return id
end

local function browserRow(world, name)
    local index
    for index = 1, #world.browser.rows do
        local row = world.browser.rows[index]
        if row:IsVisible() and string.find(row.title.text, name, 1, true) == 1 then
            return row
        end
    end
    error("no library row " .. name)
end

local function openLibrary(world)
    world.window:Show()
    world.window:ShowPage("library")
end

test.test("clicking a library row opens the list read-only; ‹ goes back", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    local items = world.database.lists[id].items
    items[#items + 1] = { itemID = 300, mode = "limit", count = 0, allowExtras = false, anyRank = false }
    items[#items + 1] = carry(200, 5)
    items[#items].allowExtras = true
    items[#items + 1] = { itemID = 100, mode = "limit", count = 3, allowExtras = false, anyRank = false }
    openLibrary(world)

    click(browserRow(world, "Molten Core"))
    local viewer = world.browser.viewer
    test.assertTrue(viewer:IsVisible())
    test.assertFalse(world.browser.page:IsVisible(), "the browsing view steps aside")
    test.assertEqual("Molten Core", viewer.title.text)
    test.assertContains(viewer.info.text, "Raid")
    test.assertContains(viewer.info.text, "Read only")
    local rules = {}
    local index
    for index = 1, #world.browser.itemRows do
        local row = world.browser.itemRows[index]
        if row:IsVisible() then
            table.insert(rules, row.name.text .. "=" .. row.rule.text)
        end
    end
    local text = table.concat(rules, ",")
    test.assertContains(text, "Major Healing Potion=Carry 5 · extras ok")
    test.assertTrue(string.find(text, "Elixir of the Mongoose=Never", 1, true)
        > string.find(text, "Major Healing Potion", 1, true), "Carry rows first")
    test.assertContains(text, "Morning Glory Dew=At most 3")
    test.assertTrue(viewer.linkButton:IsShown(), "Use list, since Aria doesn't use it")

    click(viewer.linkButton)
    test.assertTrue(world.library:IsLinked("aria", id))
    test.assertTrue(viewer.linkedMark:IsShown())
    test.assertTrue(viewer:IsVisible(), "still viewing")

    click(viewer.back)
    test.assertFalse(viewer:IsVisible())
    test.assertTrue(world.browser.page:IsVisible())
end)

test.test("the read-only view's Make a copy opens the copy in the editor", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    openLibrary(world)
    click(browserRow(world, "Molten Core"))
    click(world.browser.viewer.copyButton)
    test.assertTrue(world.lists.editing ~= nil and world.lists.editing ~= id)
    test.assertEqual(nil, world.browser.viewing)
end)

test.test("the Library button goes back to browsing, and a deleted list closes its view", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    openLibrary(world)
    click(browserRow(world, "Molten Core"))
    world.window:ShowPage("library")
    world.browser:Reset()
    test.assertEqual(nil, world.browser.viewing)

    click(browserRow(world, "Molten Core"))
    world.state:DeleteList(id)
    test.assertEqual(nil, world.browser.viewing)
    test.assertTrue(world.browser.page:IsVisible())
end)

test.test("Add existing on My lists opens the library browser", function()
    local world = newWorld()
    openMyLists(world)

    click(world.lists.addExistingButton)

    test.assertEqual("library", world.window.model.page)
    test.assertTrue(world.browser.help:IsVisible())
end)

test.test("a ? beside the Mission profiles, My lists and Library headings explains the page on hover", function()
    local world = newWorld()
    local tooltip = { lines = {} }
    function tooltip:SetOwner() self.lines = {} end
    function tooltip:SetText(text) self.title = text end
    function tooltip:AddLine(text, _, _, _, wrap)
        table.insert(self.lines, text)
        self.wrap = wrap
    end
    function tooltip:Show() self.shown = true end
    function tooltip:Hide() self.shown = false end
    world.environment.GameTooltip = tooltip

    local function hover(button)
        test.assertTrue(button:IsVisible(), "the ? is shown")
        test.assertEqual(addon.Theme.TEXTURES.help, button.icon.texture)
        button.scripts.OnEnter(button)
        test.assertTrue(tooltip.shown)
        test.assertTrue(tooltip.wrap, "the explanation wraps")
        local text = table.concat(tooltip.lines, "\n")
        button.scripts.OnLeave(button)
        test.assertFalse(tooltip.shown)
        return text
    end

    openProfiles(world)
    test.assertContains(hover(world.profiles.help), "saved set of your lists")
    test.assertEqual("Mission profiles", tooltip.title)
    openMyLists(world)
    test.assertContains(hover(world.lists.help), "on top of its Base loadout")
    test.assertContains(texts(world), "Right-click for more list options.")
    openLibrary(world)
    local library = hover(world.browser.help)
    test.assertContains(library, "Use list:")
    test.assertContains(library, "Make a copy:")
    test.assertEqual(9, #tooltip.lines, "five points, a blank line between each")
    test.assertEqual(" ", tooltip.lines[2])
    test.assertContains(library, "The trash can deletes")
    test.assertEqual(nil, string.find(library, "Not used", 1, true))
    test.assertEqual(nil, string.find(texts(world), "Every modifier", 1, true), "no intro text beside the heading")
end)

test.test("the browser lists every list by name with category, item count and users", function()
    local world = newWorld()
    world.database.characters.aria.displayName = "Torvald Ashgrove"
    makeList(world, "Molten Core", "cat3", { carry(100, 1), carry(200, 1) })
    otherCharacter(world, "Fishing", "cat4", { carry(300, 1) })
    local orphan = makeList(world, "Ahn'Qiraj", "cat3")
    world.database.characters.aria.linkedLists[orphan] = nil
    openLibrary(world)

    test.assertEqual("Ahn'Qiraj", string.match(world.browser.rows[1].title.text, "^[^|]+"))
    test.assertEqual("Fishing", string.match(world.browser.rows[2].title.text, "^[^|]+"))
    test.assertEqual("Molten Core", string.match(world.browser.rows[3].title.text, "^[^|]+"))
    test.assertContains(browserRow(world, "Molten Core").title.text, " · Raid · 2 items")
    test.assertEqual("Used by Torvald Ashgrove", browserRow(world, "Molten Core").used.text)
    test.assertEqual("Used by Brin Hollowmere", browserRow(world, "Fishing").used.text)
    test.assertEqual("Not used", browserRow(world, "Ahn'Qiraj").used.text)
    test.assertTrue(browserRow(world, "Molten Core").linkedMark:IsShown(), "already linked here")
    test.assertTrue(browserRow(world, "Fishing").linkButton:IsShown())
    test.assertEqual("Use list", browserRow(world, "Fishing").linkButton.label.text)
    test.assertTrue(browserRow(world, "Fishing").copyButton:IsShown())
    test.assertTrue(browserRow(world, "Molten Core").copyButton:IsShown(), "a list in use can be copied too")
end)

test.test("Use list links the list to this character, then shows Using", function()
    local world = newWorld()
    local id = otherCharacter(world, "Fishing", "cat4", { carry(300, 1) })
    openLibrary(world)
    world.database.characters.aria.displayName = "Aria"

    click(browserRow(world, "Fishing").linkButton)

    test.assertTrue(world.library:IsLinked("aria", id))
    test.assertFalse(world.library:IsActive("aria", id), "a linked list starts off here")
    test.assertTrue(browserRow(world, "Fishing").linkedMark:IsShown())
    test.assertFalse(browserRow(world, "Fishing").linkButton:IsShown())
    test.assertEqual("Used by Aria, Brin Hollowmere", browserRow(world, "Fishing").used.text)
    world.window:ShowPage("lists")
    test.assertContains(texts(world), "Fishing", "it's on My lists now")
end)

test.test("an edit on one character's list shows for the other, live", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    world.state:Link(id)
    world.state:SetChecked("custom", id, true)
    local bryn = addon.CarryState.Create({ base = {}, library = world.library, characterKey = "bryn" })

    bryn:ListEditor(id):Add(300)
    world.state:Changed()
    world.window:Show()

    test.assertContains(texts(world), "Elixir of the Mongoose")
    test.assertContains(texts(world), "Molten Core")
end)

test.test("the category tabs filter the browser, and the side panel opens it on All", function()
    local world = newWorld()
    makeList(world, "Molten Core", "cat3")
    makeList(world, "Healer", "cat1")
    openLibrary(world)

    local tabs = {}
    local index
    for index = 1, #world.browser.tabs do
        if world.browser.tabs[index]:IsVisible() then
            table.insert(tabs, world.browser.tabs[index].label.text)
        end
    end
    test.assertEqual("All,Role,Dungeon,Raid,Professions,Other", table.concat(tabs, ","))
    test.assertTrue(world.browser.tabs[1].selected)

    click(world.browser.tabs[4])
    test.assertEqual("cat3", world.browser.filter)
    test.assertEqual("Molten Core", string.match(world.browser.rows[1].title.text, "^[^|]+"))
    test.assertFalse(world.browser.rows[2]:IsVisible())

    click(world.browser.tabs[3])
    test.assertContains(texts(world), "No lists in this category.")

    click(world.window.navButtons.library)
    test.assertEqual(nil, world.browser.filter)
end)

test.test("lists with the same name show side by side, told apart by their users", function()
    local world = newWorld()
    world.database.characters.aria.displayName = "Aria"
    makeList(world, "Raid night", "cat3")
    otherCharacter(world, "Raid night", "cat3")
    openLibrary(world)

    test.assertEqual("Used by Aria", world.browser.rows[1].used.text)
    test.assertEqual("Used by Brin Hollowmere", world.browser.rows[2].used.text)
end)

test.test("an empty library says how to start", function()
    local world = newWorld()
    openLibrary(world)

    test.assertContains(texts(world), "No lists in the library yet.")
end)

test.test("each library button explains itself in a short tooltip", function()
    local world = newWorld()
    local tooltip = {}
    world.environment.GameTooltip = {
        SetOwner = function() end,
        SetText = function(_, text)
            tooltip.text = text
        end,
        Show = function()
            tooltip.shown = true
        end,
        Hide = function()
            tooltip.shown = false
        end,
    }
    otherCharacter(world, "Fishing", "cat4")
    openLibrary(world)
    local row = browserRow(world, "Fishing")

    row.linkButton.scripts.OnEnter(row.linkButton)
    test.assertEqual("Add this list to My lists. Updates are shared with all characters using this list.", tooltip.text)
    row.copyButton.scripts.OnEnter(row.copyButton)
    test.assertEqual("Create your own copy of this list that is not shared with your other characters.", tooltip.text)
    row.copyButton.scripts.OnLeave(row.copyButton)
    test.assertFalse(tooltip.shown)
end)

test.test("Make a copy puts an unlinked copy on My lists and opens it", function()
    local world = newWorld()
    local original = otherCharacter(world, "Molten Core", "cat3", { carry(300, 2) })
    openLibrary(world)

    click(browserRow(world, "Molten Core").copyButton)

    local linked = world.library:Linked("aria")
    test.assertEqual(1, #linked)
    test.assertTrue(linked[1].id ~= original)
    test.assertEqual("Molten Core", linked[1].list.name)
    test.assertEqual(2, linked[1].list.items[1].count)
    test.assertFalse(world.library:IsLinked("aria", original), "the original stays someone else's")
    test.assertEqual(linked[1].id, world.lists.editing, "the copy opens in the editor")
    test.assertFalse(world.lists.editor.bannerText:IsShown(), "a copy isn't shared")
    typeIn(world.lists.editor, "100")
    test.assertEqual(1, #world.database.lists[original].items, "editing the copy leaves the original alone")
end)

test.test("editing a shared list says so and names the other characters", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    world.state:Link(id)
    world.window:EditList(id)

    test.assertTrue(world.lists.editor.bannerText:IsShown())
    test.assertEqual("Shared with Brin Hollowmere.", world.lists.editor.bannerText.text)
    test.assertEqual("Edits change it for them too.", world.lists.editor.bannerNote.text)
    test.assertEqual(addon.Theme.Color("label"), world.lists.editor.bannerNote.color[1], "the note is the subtle gray")
    test.assertTrue(world.lists.editor.linkButton:IsShown())
    test.assertEqual("Make a copy instead", world.lists.editor.linkButton.label.text)
    click(world.lists.editor.backButton)
    test.assertContains(texts(world), "0 items · shared")

    local own = makeList(world, "Healer", "cat1")
    world.lists:Edit(own)
    test.assertFalse(world.lists.editor.bannerText:IsShown(), "a list only this character uses has no banner")
    test.assertFalse(world.lists.editor.linkButton:IsShown())
end)

test.test("the shared line names every other user", function()
    local lead, note = addon.MyLists.SharedText({ "Brin", "Cole" })
    test.assertEqual("Shared with Brin, Cole.", lead)
    test.assertEqual("Edits change it for all of them too.", note)
    test.assertEqual(nil, addon.MyLists.SharedText({}))
end)

test.test("the dropdown only switches lists and starts new ones: no delete or stop using there", function()
    local world = newWorld()
    makeList(world, "Healer", "cat1", nil, true)
    local shared = otherCharacter(world, "Molten Core", "cat3")
    world.state:Link(shared)
    world.window:Show()
    click(world.kitCheck.listsChip)

    test.assertEqual(nil, menuEntry(world, "Healer").action)
    test.assertEqual(nil, menuEntry(world, "Molten Core").action)
    test.assertEqual(nil, world.kitCheck.confirm)
    local index
    for index = 1, #world.environment.frames do
        local frame = world.environment.frames[index]
        test.assertTrue(frame.texture ~= addon.Theme.TEXTURES.trash or not frame:IsVisible(),
            "no bin anywhere in the Kit check")
    end
end)

test.test("deleting the list being edited sends My lists back to the overview", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1")
    world.window:EditList(id)

    world.state:DeleteList(id)

    test.assertEqual(nil, world.lists.editing)
    test.assertContains(texts(world), "No lists yet.")
end)

local function myListsRow(world, name)
    local index
    for index = 1, #world.lists.rows do
        local row = world.lists.rows[index]
        if row:IsVisible() and row.name.text == name then
            return row
        end
    end
    error("no My lists row " .. name)
end

local function listMenuButton(world, label)
    local buttons = world.lists.listMenu.buttons
    local index
    for index = 1, #buttons do
        if buttons[index]:IsShown() and buttons[index].label.text == label then
            return buttons[index]
        end
    end
    error("no menu button " .. label)
end

test.test("right-clicking a list offers Rename, Change category and Stop using", function()
    local world = newWorld()
    makeList(world, "Healer", "cat1")
    openMyLists(world)

    click(myListsRow(world, "Healer"), "RightButton")

    test.assertTrue(world.lists.listMenu:IsShown())
    test.assertEqual(nil, world.lists.editing, "a right-click doesn't open the editor")
    listMenuButton(world, "Rename…")
    listMenuButton(world, "Change category…")
    listMenuButton(world, "Stop using")
    click(world.lists.listMenuCatcher)
    test.assertFalse(world.lists.listMenu:IsShown(), "clicking elsewhere closes it")
end)

test.test("Rename changes the name everywhere and keeps the id", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    world.state:Link(id)
    openMyLists(world)
    click(myListsRow(world, "Molten Core"), "RightButton")
    click(listMenuButton(world, "Rename…"))

    test.assertEqual("Molten Core", world.lists.listMenu.nameBox:GetText())
    world.lists.listMenu.nameBox:SetText("   ")
    click(listMenuButton(world, "Save"))
    test.assertTrue(world.lists.listMenu:IsShown(), "an empty name is refused")
    world.lists.listMenu.nameBox:SetText("MC farm")
    world.lists.listMenu.nameBox.scripts.OnEnterPressed(world.lists.listMenu.nameBox)

    test.assertFalse(world.lists.listMenu:IsShown())
    test.assertEqual("MC farm", world.database.lists[id].name)
    test.assertEqual("MC farm", world.library:Linked("bryn")[1].list.name)
    myListsRow(world, "MC farm")
end)

test.test("Change category moves the list on every character", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    world.state:Link(id)
    openMyLists(world)
    click(myListsRow(world, "Molten Core"), "RightButton")
    click(listMenuButton(world, "Change category…"))

    test.assertTrue(listMenuButton(world, "Raid").check:IsShown(), "the current category is checked")
    click(listMenuButton(world, "Dungeon"))

    test.assertEqual("cat2", world.database.lists[id].categoryId)
    test.assertEqual("Dungeon", world.library:Groups("bryn")[1].name)
    test.assertContains(texts(world), "DUNGEON")
end)

test.test("Stop using removes the list here only; the library keeps it as not used", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1", nil, true)
    openMyLists(world)
    click(myListsRow(world, "Healer"), "RightButton")
    click(listMenuButton(world, "Stop using"))

    test.assertFalse(world.library:IsLinked("aria", id))
    test.assertEqual(nil, world.database.characters.aria.profiles[1].lists[id])
    test.assertContains(texts(world), "No lists yet.")
    openLibrary(world)
    test.assertEqual("Not used", browserRow(world, "Healer").used.text)
    click(browserRow(world, "Healer").linkButton)
    test.assertTrue(world.library:IsLinked("aria", id), "it can be used again")
end)

test.test("Delete in the library asks first, naming every user, then removes it everywhere", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    world.state:Link(id)
    world.state:SetChecked("custom", id, true)
    openLibrary(world)

    click(browserRow(world, "Molten Core").deleteButton)
    local confirm = world.browser.confirm
    test.assertTrue(confirm:IsShown())
    test.assertEqual("Delete Molten Core?", confirm.title.text)
    click(confirm.cancel)
    test.assertTrue(world.library:IsLinked("aria", id), "Cancel changes nothing")

    click(browserRow(world, "Molten Core").deleteButton)
    click(confirm.ok)
    test.assertFalse(world.library:IsLinked("aria", id), "the first step takes it off this character")
    test.assertTrue(confirm:IsShown(), "then asks about the others")
    test.assertEqual("Delete this from Brin Hollowmere?", confirm.title.text)
    test.assertEqual("Yes, delete from all characters", confirm.ok.label.text)
    test.assertTrue(confirm.ok.width > 84, "the long label fits")
    click(confirm.ok)

    test.assertEqual(nil, world.database.lists[id])
    test.assertEqual(nil, world.database.characters.bryn.linkedLists[id], "even a character not logged in")
    test.assertEqual(nil, world.database.characters.aria.profiles[1].lists[id])
    test.assertContains(texts(world), "No lists in the library yet.")
end)

test.test("Delete on a list this character doesn't use asks only about the others; Cancel keeps it for them", function()
    local world = newWorld()
    local id = otherCharacter(world, "Fishing", "cat4")
    openLibrary(world)

    click(browserRow(world, "Fishing").deleteButton)
    local confirm = world.browser.confirm
    test.assertEqual("Delete this from Brin Hollowmere?", confirm.title.text)
    click(confirm.cancel)
    test.assertTrue(world.database.characters.bryn.linkedLists[id])

    world.state:Link(id)
    click(browserRow(world, "Fishing").deleteButton)
    click(confirm.ok)
    click(confirm.cancel)
    test.assertFalse(world.library:IsLinked("aria", id), "off this character")
    test.assertTrue(world.database.characters.bryn.linkedLists[id], "still on the other")

    local own = makeList(world, "Mine Only", "cat1")
    click(browserRow(world, "Mine Only").deleteButton)
    test.assertEqual("Delete Mine Only?", confirm.title.text)
    test.assertContains(confirm.body.text, "No other character uses it.")
    click(confirm.ok)
    test.assertEqual(nil, world.database.lists[own], "nobody else: deleted after one step")
    test.assertFalse(confirm:IsShown())
end)

test.test("Settings lists characters with Forget, never for the one playing now; the library doesn't", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    openLibrary(world)
    test.assertEqual(nil, string.find(texts(world), "CHARACTERS", 1, true), "not up front in the library")
    world.window:OpenSettings()
    test.assertContains(texts(world), "CHARACTERS")
    local rows = world.characters.rows
    test.assertEqual("Aria", rows[1].name.text)
    test.assertFalse(rows[1].forget:IsShown())
    test.assertTrue(rows[1].playing:IsShown())
    test.assertEqual("Brin Hollowmere", rows[2].name.text)

    click(rows[2].forget)
    test.assertEqual("Forget Brin Hollowmere?", world.characters.confirm.title.text)
    click(world.characters.confirm.cancel)
    test.assertTrue(world.database.characters.bryn ~= nil, "Cancel keeps it")
    click(rows[2].forget)
    click(world.characters.confirm.ok)

    test.assertEqual(nil, world.database.characters.bryn)
    test.assertFalse(rows[2]:IsShown())
    openLibrary(world)
    test.assertEqual("Not used", browserRow(world, "Molten Core").used.text)
end)

test.test("Settings scrolls, and grows with the Characters card, for ten characters", function()
    local world = newWorld()
    world.window:OpenSettings()
    local content = world.window.settingsContent
    local before = content.contentHeight
    local index
    for index = 1, 9 do
        world.database.characters["alt" .. index] = addon.Persistence.NewCharacter("Alt " .. index)
    end
    world.state:Changed()

    test.assertEqual(10, #world.state:Characters())
    local card = world.characters.card
    local top = -card.points[1][5]
    test.assertTrue(content.contentHeight > before, "the content grows with the card")
    test.assertEqual(top + card.height + addon.EdcWindow.SETTINGS_GAP, content.contentHeight,
        "down to the bottom of the Characters card")
    local scroll = world.window.settingsScroll
    scroll.height = 300
    scroll.scripts.OnMouseWheel(scroll, -1)
    test.assertEqual(addon.EdcWindow.SETTINGS_STEP, scroll.offset)
    scroll.scripts.OnMouseWheel(scroll, -100)
    test.assertEqual(content.contentHeight - 300, scroll.offset, "stops at the bottom")
    scroll.scripts.OnMouseWheel(scroll, 100)
    test.assertEqual(0, scroll.offset)
end)

test.test("Settings sits in two columns: Kit check and Bags left, Window right, later cards in the shorter", function()
    local world = newWorld()
    world.window:OpenSettings()
    local frames = world.window.settingsFrames
    local kitCheck, bags, windowCard, categories, characters = frames[1], frames[2], frames[3], frames[4], frames[6]
    local width = addon.EdcWindow.CARD_WIDTH + addon.EdcWindow.SETTINGS_GAP

    test.assertEqual(20, kitCheck.points[1][4])
    test.assertEqual(20, bags.points[1][4])
    test.assertEqual(20 + width, windowCard.points[1][4], "Window is right of Kit check")
    test.assertEqual(kitCheck.points[1][5], windowCard.points[1][5], "at the same height")
    test.assertEqual(20 + width, categories.points[1][4], "List categories goes under Window, the shorter column")
    test.assertTrue(characters.points[1][4] == 20 or characters.points[1][4] == 20 + width)
    test.assertTrue(20 + 2 * addon.EdcWindow.CARD_WIDTH + addon.EdcWindow.SETTINGS_GAP + 20
        <= addon.EdcWindow.EXPANDED.width - addon.EdcWindow.SIDEBAR_WIDTH, "both columns fit the window")
end)

test.test("Make a copy instead swaps the shared list for a copy of your own, and opens it", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3", { carry(300, 2) })
    world.state:Link(id)
    world.state:SetChecked("custom", id, true)
    world.window:EditList(id)

    click(world.lists.editor.linkButton)

    local linked = world.library:Linked("aria")
    test.assertEqual(1, #linked)
    local copy = linked[1]
    test.assertTrue(copy.id ~= id)
    test.assertEqual("Molten Core", copy.list.name, "the same name, not (copy)")
    test.assertEqual(2, copy.list.items[1].count)
    test.assertTrue(world.library:IsActive("aria", copy.id), "on, as the shared one was")
    test.assertFalse(world.library:IsLinked("aria", id), "the shared list leaves this character")
    test.assertTrue(world.library:IsLinked("bryn", id), "the others keep it")
    test.assertEqual(copy.id, world.lists.editing, "the copy opens")
    test.assertFalse(world.lists.editor.bannerText:IsShown(), "and it isn't shared")
end)

test.test("the editor's ⋯ menu deletes the list after asking, and goes back to the overview", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1", { carry(200, 5) })
    world.window:EditList(id)
    local editor = world.lists.editor

    click(editor.moreButton)
    chooseMenu(editor, "Delete list…")
    test.assertTrue(editor.confirm:IsShown())
    test.assertEqual("Delete Healer?", editor.confirm.title.text)
    test.assertEqual("Delete", editor.confirm.clear.label.text)
    click(editor.confirm.cancel)
    test.assertTrue(world.database.lists[id] ~= nil, "Cancel keeps it")

    click(editor.moreButton)
    chooseMenu(editor, "Clear list…")
    test.assertEqual("Clear", editor.confirm.clear.label.text, "Clear still says Clear")
    click(editor.confirm.cancel)

    click(editor.moreButton)
    chooseMenu(editor, "Delete list…")
    click(editor.confirm.clear)
    test.assertEqual(nil, world.database.lists[id])
    test.assertEqual(nil, world.lists.editing)
    test.assertContains(texts(world), "No lists yet.")
end)

test.test("deleting a shared list from the editor asks in two steps, like the Library's trash can", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    world.state:Link(id)
    world.window:EditList(id)
    local editor = world.lists.editor

    click(editor.moreButton)
    chooseMenu(editor, "Delete list…")
    test.assertEqual("Delete Molten Core?", editor.confirm.title.text)
    click(editor.confirm.clear)
    test.assertTrue(editor.confirm:IsShown(), "then asks about the others")
    test.assertEqual("Delete this from Brin Hollowmere?", editor.confirm.title.text)
    test.assertEqual("Yes, delete from all characters", editor.confirm.clear.label.text)
    test.assertTrue(editor.confirm.clear.width > 84, "the long label fits")
    click(editor.confirm.cancel)
    test.assertFalse(world.library:IsLinked("aria", id), "Cancel: off this character")
    test.assertTrue(world.database.characters.bryn.linkedLists[id], "still on the other")
    test.assertEqual(nil, world.lists.editing, "back to the overview")

    world.state:Link(id)
    world.window:EditList(id)
    click(editor.moreButton)
    chooseMenu(editor, "Delete list…")
    click(editor.confirm.clear)
    click(editor.confirm.clear)
    test.assertEqual(nil, world.database.lists[id], "Yes: gone everywhere")
    test.assertEqual(nil, world.database.characters.bryn.linkedLists[id])

    local other = otherCharacter(world, "Onyxia", "cat3")
    world.state:Link(other)
    world.window:EditList(other)
    click(editor.moreButton)
    chooseMenu(editor, "Delete list…")
    click(editor.confirm.clear)
    editor.confirm.scripts.OnHide(editor.confirm)
    test.assertFalse(world.library:IsLinked("aria", other), "closed unanswered: as Cancel")
    test.assertTrue(world.database.characters.bryn.linkedLists[other])
end)

test.test("the library's Used by names show in class colors", function()
    local world = newWorld()
    world.environment.RAID_CLASS_COLORS = {
        PRIEST = { r = 1, g = 1, b = 1, colorStr = "ffffffff" },
        DRUID = { r = 1, g = 0.49, b = 0.04 },
    }
    world.database.characters.aria.class = "DRUID"
    local id = otherCharacter(world, "Molten Core", "cat3")
    world.database.characters.bryn.class = "PRIEST"
    world.state:Link(id)
    openLibrary(world)

    local muted = addon.Theme.ColorCode("muted")
    test.assertEqual("Used by |cffff7d0aAria|r" .. muted .. ", |cffffffffBrin Hollowmere|r" .. muted,
        browserRow(world, "Molten Core").used.text)
    world.database.characters.bryn.class = nil
    world.state:Changed()
    test.assertContains(browserRow(world, "Molten Core").used.text, ", Brin Hollowmere",
        "a character with no class color stays gray")
end)

local function categoryRow(world, name)
    local index
    for index = 1, #world.categories.rows do
        local row = world.categories.rows[index]
        if row:IsShown() and row.name.text == name then
            return row
        end
    end
    error("no category row " .. name)
end

test.test("Settings lists the categories in order with their list counts", function()
    local world = newWorld()
    makeList(world, "Molten Core", "cat3")
    makeList(world, "Onyxia", "cat3")
    world.window:OpenSettings()

    local shown = texts(world)
    test.assertContains(shown, "LIST CATEGORIES")
    local names = {}
    local index
    for index = 1, 5 do
        names[index] = world.categories.rows[index].name.text
    end
    test.assertEqual("Role,Dungeon,Raid,Professions,Other", table.concat(names, ","))
    test.assertEqual("2 lists", categoryRow(world, "Raid").count.text)
    test.assertEqual("0 lists", categoryRow(world, "Role").count.text)
end)

test.test("Add puts a new category at the end, and refuses a name already used", function()
    local world = newWorld()
    world.window:OpenSettings()
    local card = world.categories

    card.addBox:SetText(" raid ")
    click(card.addButton)
    test.assertEqual("There's already a category called that.", card.problem.text)

    card.addBox:SetText("PvP")
    card.addBox.scripts.OnEnterPressed(card.addBox)

    test.assertEqual("", card.problem.text)
    test.assertEqual("", card.addBox:GetText())
    test.assertEqual("PvP", card.rows[6].name.text)
    test.assertEqual("PvP", world.state:Categories()[6].name)
end)

test.test("the pencil renames a category for every list, and Escape cancels", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    world.state:Link(id)
    world.window:OpenSettings()
    local card = world.categories

    click(categoryRow(world, "Raid").rename)
    test.assertTrue(card.renameBox:IsShown())
    test.assertEqual("Raid", card.renameBox:GetText())
    card.renameBox.scripts.OnEscapePressed(card.renameBox)
    test.assertFalse(card.renameBox:IsShown())

    click(categoryRow(world, "Raid").rename)
    card.renameBox:SetText("Dungeon")
    card.renameBox.scripts.OnEnterPressed(card.renameBox)
    test.assertEqual("There's already a category called that.", card.problem.text)
    card.renameBox:SetText("Raids")
    card.renameBox.scripts.OnEnterPressed(card.renameBox)

    test.assertFalse(card.renameBox:IsShown())
    categoryRow(world, "Raids")
    test.assertEqual("Raids", world.library:Groups("bryn")[1].name)
end)

test.test("deleting an empty category is immediate; one with lists asks, then moves them", function()
    local world = newWorld()
    makeList(world, "Molten Core", "cat3")
    world.window:OpenSettings()
    local card = world.categories

    click(categoryRow(world, "Professions").delete)
    test.assertEqual(nil, card.confirm, "no question for an empty category")
    test.assertEqual(4, #world.state:Categories())

    click(categoryRow(world, "Raid").delete)
    test.assertTrue(card.confirm:IsShown())
    test.assertEqual("Delete Raid?", card.confirm.title.text)
    test.assertEqual("Its list moves to Uncategorized, on every character.", card.confirm.body.text)
    click(card.confirm.cancel)
    test.assertEqual(4, #world.state:Categories())

    click(categoryRow(world, "Raid").delete)
    click(card.confirm.ok)

    test.assertEqual("Role,Dungeon,Other", (function()
        local names = {}
        local index
        for index = 1, #world.state:Categories() do
            names[index] = world.state:Categories()[index].name
        end
        return table.concat(names, ",")
    end)())
    openMyLists(world)
    test.assertContains(texts(world), "UNCATEGORIZED")
end)

test.test("+ New category in the New list dialog makes the category and selects it", function()
    local world = newWorld()
    world.window:Show()
    world.dialog:Show(world.window.frame)

    chooseNewCategory(world)
    test.assertTrue(world.dialog.categoryBox:IsShown())
    world.dialog.categoryBox:SetText("other")
    world.dialog.categoryBox.scripts.OnEnterPressed(world.dialog.categoryBox)
    test.assertEqual("There's already a category called that.", world.dialog.categoryProblem.text)

    world.dialog.categoryBox:SetText("PvP")
    world.dialog.categoryBox.scripts.OnEnterPressed(world.dialog.categoryBox)

    test.assertFalse(world.dialog.categoryBox:IsShown())
    local pvp = world.state:Categories()[6]
    test.assertEqual("PvP", pvp.name)
    test.assertEqual(pvp.id, world.dialog.categoryId, "the new category is selected")
    world.dialog.nameBox:SetText("Arena")
    world.dialog:Submit()
    test.assertEqual(pvp.id, world.library:Linked("aria")[1].list.categoryId)
end)

test.test("Create uses a category typed into the new-category box without pressing Enter", function()
    local world = newWorld()
    world.window:Show()
    world.dialog:Show(world.window.frame)
    world.dialog.nameBox:SetText("Arena")
    chooseNewCategory(world)
    world.dialog.categoryBox:SetText("  PvP ")

    click(world.dialog.createButton)

    local pvp = world.state:Categories()[6]
    test.assertEqual("PvP", pvp.name)
    test.assertEqual(pvp.id, world.library:Linked("aria")[1].list.categoryId, "the list is in PvP, not Role")
    test.assertFalse(world.dialog:IsShown())
end)

test.test("Create with a clashing typed category says so and makes nothing", function()
    local world = newWorld()
    world.window:Show()
    world.dialog:Show(world.window.frame)
    world.dialog.nameBox:SetText("Arena")
    chooseNewCategory(world)
    world.dialog.categoryBox:SetText("raid")

    click(world.dialog.createButton)

    test.assertEqual("There's already a category called that.", world.dialog.categoryProblem.text)
    test.assertEqual(0, #world.library:Linked("aria"))
    test.assertEqual(5, #world.state:Categories())
    test.assertTrue(world.dialog:IsShown())
end)

test.test("Create with no list name makes no category either", function()
    local world = newWorld()
    world.window:Show()
    world.dialog:Show(world.window.frame)
    chooseNewCategory(world)
    world.dialog.categoryBox:SetText("PvP")

    click(world.dialog.createButton)

    test.assertEqual("Give the list a name.", world.dialog.problem.text)
    test.assertEqual(5, #world.state:Categories())
end)

local function listMenuButton(world, label)
    local menu = world.lists.listMenu
    local index
    for index = 1, #menu.buttons do
        local button = menu.buttons[index]
        if button:IsVisible() and button.label.text == label then
            return button
        end
    end
end

test.test("the editor's ⋯ menu changes the list's category, on every character; no pencil", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    world.state:Link(id)
    world.window:EditList(id)
    local editor = world.lists.editor
    test.assertContains(editor.subheading.text, "Raid")
    test.assertEqual(nil, editor.subtitleButton, "no pencil")

    click(editor.moreButton)
    chooseMenu(editor, "Change category…")
    test.assertTrue(world.lists.listMenu:IsVisible())
    local raid = listMenuButton(world, "Raid")
    test.assertTrue(raid.check:IsShown(), "the current category is checked")
    click(listMenuButton(world, "Dungeon"))

    test.assertEqual("cat2", world.database.lists[id].categoryId)
    test.assertContains(editor.subheading.text, "Dungeon")
    test.assertEqual("Dungeon", world.library:Groups("bryn")[1].name)
    test.assertEqual(id, world.lists.editing, "still editing the list")
end)

test.test("leaving My lists closes an open list menu", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1")
    world.window:EditList(id)
    click(world.lists.editor.moreButton)
    chooseMenu(world.lists.editor, "Rename…")
    test.assertTrue(world.lists.listMenu:IsShown())

    world.window:ShowPage("library")
    test.assertFalse(world.lists.listMenu:IsShown())
    test.assertEqual(nil, world.lists.menuList, "it no longer points at the list")

    world.window:ShowPage("lists")
    click(myListsRow(world, "Healer"), "RightButton")
    test.assertTrue(world.lists.listMenu:IsShown())
    world.lists.page.scripts.OnHide(world.lists.page)
    test.assertFalse(world.lists.listMenu:IsShown(), "closing the window closes it too")
end)

test.test("leaving My lists without a click closes the editor's ⋯ menu too (#84)", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1")
    world.window:EditList(id)
    local editor = world.lists.editor
    click(editor.moreButton)
    test.assertTrue(editor.menuCatcher:IsShown())
    world.window:ShowPage("settings")
    test.assertFalse(editor.menuCatcher:IsShown(), "another page, as /edc settings opens")

    world.window:EditList(id)
    click(editor.moreButton)
    test.assertTrue(editor.menuCatcher:IsShown())
    world.lists.page.scripts.OnHide(world.lists.page)
    test.assertFalse(editor.menuCatcher:IsShown(), "closing the window")
end)

test.test("the editor's ⋯ menu renames the list", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1")
    world.window:EditList(id)
    local editor = world.lists.editor
    click(editor.moreButton)
    chooseMenu(editor, "Rename…")
    local box = world.lists.listMenu.nameBox
    test.assertTrue(box:IsVisible())
    test.assertEqual("Healer", box:GetText())
    box:SetText("Raid healer")
    box.scripts.OnEnterPressed(box)
    test.assertEqual("Raid healer", world.database.lists[id].name)
    test.assertFalse(world.lists.listMenu:IsVisible())
    test.assertEqual(id, world.lists.editing)
end)

test.test("the editor's ⋯ menu makes a named copy for this character and opens it", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3")
    world.state:Link(id)
    world.window:EditList(id)
    local editor = world.lists.editor
    click(editor.moreButton)
    chooseMenu(editor, "Make a copy…")
    local box = world.lists.listMenu.nameBox
    test.assertEqual("Molten Core (copy)", box:GetText())
    box:SetText("   ")
    box.scripts.OnEnterPressed(box)
    test.assertTrue(box:IsVisible(), "an empty name keeps the box open")
    box:SetText("My Molten Core")
    click(listMenuButton(world, "Make a copy"))

    local copyId = world.lists.editing
    test.assertTrue(copyId ~= id, "the copy opens")
    test.assertEqual("My Molten Core", world.database.lists[copyId].name)
    test.assertTrue(world.library:IsLinked("aria", copyId))
    test.assertFalse(world.database.characters.bryn.linkedLists[copyId] == true, "not shared")
    test.assertTrue(world.library:IsLinked("aria", id), "the original stays")
end)

test.test("the Base loadout has no category pencil", function()
    local world = newWorld()
    world.window:Show()
    world.window:ShowPage("base")
    test.assertEqual(nil, world.window.views.base.subtitleButton)
end)


test.test("the Kit check's ⋯ menu excludes this subzone or the whole zone, by name", function()
    local world = newWorld()
    world.window:Show()
    click(world.kitCheck.placeButton)
    local items = world.kitCheck.placeMenu.items
    test.assertEqual("Exclude Trade District", items[1].label.text)
    test.assertEqual("Exclude all of Stormwind City", items[2].label.text)

    click(items[1])
    test.assertTrue(world.exclusions:Matches("Stormwind City", "Trade District"))
    test.assertFalse(world.exclusions:Matches("Stormwind City", "Old Town"))
    test.assertTrue(items[1].excluded, "checked now")
    click(items[1])
    test.assertFalse(world.exclusions:Matches("Stormwind City", "Trade District"), "clicking again removes it")

    world.place.subzone = ""
    click(world.kitCheck.placeCatcher)
    click(world.kitCheck.placeButton)
    test.assertEqual("Exclude all of Stormwind City", items[1].label.text, "no subzone: only the zone")
    test.assertFalse(items[2]:IsShown())
end)

test.test("Settings lists the excluded places with remove buttons, shared across characters", function()
    local world = newWorld()
    world.exclusions:Add("Stormwind City", "Trade District")
    world.exclusions:Add("Ironforge", nil)
    world.window:OpenSettings()
    local rows = world.excluded.rows
    test.assertEqual("Trade District, Stormwind City", rows[1].name.text)
    test.assertEqual("All of Ironforge", rows[2].name.text)
    test.assertTrue(world.database.exclusions[2].zone == "Ironforge", "saved account-wide")

    click(rows[1].remove)
    test.assertEqual(1, #world.database.exclusions)
    test.assertEqual("All of Ironforge", rows[1].name.text)
    test.assertFalse(rows[2]:IsShown())
end)

test.test("+ on a category adds a subcategory under it, shown a step in", function()
    local world = newWorld()
    world.window:OpenSettings()
    local card = world.categories

    test.assertFalse(card.subBox:IsShown())
    click(categoryRow(world, "Professions").addSub)
    test.assertTrue(card.subBox:IsShown())
    card.subBox:SetText("Blacksmithing")
    card.subBox.scripts.OnEnterPressed(card.subBox)

    test.assertFalse(card.subBox:IsShown())
    local row = categoryRow(world, "Blacksmithing")
    test.assertEqual(card.rows[5], row, "right after its category")
    test.assertEqual(16 + addon.CategorySettings.INDENT, row.points[1][4])
    test.assertFalse(row.addSub:IsShown(), "no subcategories under a subcategory")
    test.assertEqual("cat4", world.library:Category(row.categoryId).parentId)

    click(categoryRow(world, "Professions").addSub)
    card.subBox:SetText("blacksmithing")
    card.subBox.scripts.OnEnterPressed(card.subBox)
    test.assertEqual("There's already a category called that.", card.problem.text)
    card.subBox.scripts.OnEscapePressed(card.subBox)
    test.assertFalse(card.subBox:IsShown())
end)

test.test("a subcategory renames with the pencil, and deleting it moves its lists up", function()
    local world = newWorld()
    local smithing = world.library:AddSubcategory("cat4", "Blacksmithing")
    local id = makeList(world, "Forge Work", smithing)
    world.window:OpenSettings()
    local card = world.categories

    click(categoryRow(world, "Blacksmithing").rename)
    card.renameBox:SetText("Smithing")
    card.renameBox.scripts.OnEnterPressed(card.renameBox)
    categoryRow(world, "Smithing")
    test.assertEqual("1 list", categoryRow(world, "Professions").count.text, "a category counts its subcategories")

    click(categoryRow(world, "Smithing").delete)
    test.assertEqual("Its list moves up to Professions, on every character.", card.confirm.body.text)
    click(card.confirm.ok)
    test.assertEqual("cat4", world.database.lists[id].categoryId)
end)

test.test("deleting a category with subcategories says they go too", function()
    local world = newWorld()
    local smithing = world.library:AddSubcategory("cat4", "Blacksmithing")
    world.window:OpenSettings()
    local card = world.categories

    click(categoryRow(world, "Professions").delete)
    test.assertEqual("Its subcategory goes too.", card.confirm.body.text)

    makeList(world, "Forge Work", smithing)
    click(categoryRow(world, "Professions").delete)
    test.assertEqual("Its list moves to Uncategorized, on every character. Its subcategory goes too.",
        card.confirm.body.text)
    click(card.confirm.ok)
    test.assertEqual(nil, world.library:Category(smithing))
end)

test.test("My lists, Change category, the New list dialog and the browser show the tree", function()
    local world = newWorld()
    local smithing = world.library:AddSubcategory("cat4", "Blacksmithing")
    makeList(world, "Forge Work", smithing)
    makeList(world, "Daily Carry", "cat4")
    openMyLists(world)

    local shown = texts(world)
    test.assertContains(shown, "PROFESSIONS")
    test.assertContains(shown, "BLACKSMITHING")
    local headings = world.lists.headings
    test.assertEqual("PROFESSIONS", headings[1].text)
    test.assertEqual("BLACKSMITHING", headings[2].text)
    test.assertEqual(12, headings[2].points[1][4], "a subcategory heading sits a step in")

    click(myListsRow(world, "Daily Carry"), "RightButton")
    click(listMenuButton(world, "Change category…"))
    click(listMenuButton(world, "Professions › Blacksmithing"))
    test.assertEqual(smithing, world.database.lists[world.library:All(smithing)[1].id].categoryId)

    world.dialog:Show()
    local function shown()
        local names = {}
        local index
        for index = 1, #world.dialog.menuItems do
            local item = world.dialog.menuItems[index]
            if item:IsVisible() then
                table.insert(names, item.label.text)
            end
        end
        return table.concat(names, ",")
    end
    openCategories(world)
    test.assertEqual("Role,Dungeon,Raid,Professions,Other,+ New category", shown(), "subcategories start hidden")
    local professions = dialogItem(world, "Professions")
    test.assertTrue(professions.toggle:IsShown(), "a chevron on a category with subcategories")
    test.assertFalse(dialogItem(world, "Raid").toggle:IsShown())
    click(professions.toggle)
    test.assertEqual("Role,Dungeon,Raid,Professions,Blacksmithing,Other,+ New category", shown())
    test.assertTrue(world.dialog:IsCategoryMenuOpen(), "the chevron keeps the drop-down open")
    click(dialogItem(world, "Blacksmithing"))
    test.assertEqual(smithing, world.dialog.categoryId)
    test.assertEqual("Professions › Blacksmithing", world.dialog.picker.label.text)
    world.dialog:Hide()

    openLibrary(world)
    local tabs = {}
    for index = 1, #world.browser.tabs do
        if world.browser.tabs[index]:IsVisible() then
            table.insert(tabs, world.browser.tabs[index].label.text)
        end
    end
    test.assertEqual("All,Role,Dungeon,Raid,Professions,Other", table.concat(tabs, ","), "no tab for a subcategory")
    click(world.browser.tabs[1])
    test.assertTrue(world.browser.rows[2]:IsVisible(), "All lists every list")
end)

test.test("a category's Library tab shows each subcategory as a closed group first, then its own lists", function()
    local world = newWorld()
    local smithing = world.library:AddSubcategory("cat4", "Blacksmithing")
    world.library:AddSubcategory("cat4", "Alchemy")
    makeList(world, "Forge Work", smithing)
    makeList(world, "Daily Carry", smithing)
    makeList(world, "Mining", "cat4")
    openLibrary(world)
    click(world.browser.tabs[5])

    local group = world.browser.groups[1]
    test.assertEqual("BLACKSMITHING", group.label.text)
    test.assertEqual("2 lists", group.count.text)
    test.assertEqual("ALCHEMY", world.browser.groups[2].label.text)
    test.assertEqual("0 lists", world.browser.groups[2].count.text)
    test.assertEqual(addon.Theme.TEXTURES.chevronRight, group.chevron.texture, "closed to start")
    test.assertEqual(nil, string.find(texts(world), "Forge Work", 1, true))
    test.assertTrue(world.browser.rows[1]:IsVisible())
    local visibleRows = 0
    local index
    for index = 1, #world.browser.rows do
        if world.browser.rows[index]:IsVisible() then
            visibleRows = visibleRows + 1
        end
    end
    test.assertEqual(1, visibleRows, "only Mining, directly in Professions")
    test.assertTrue(world.browser.rows[1].points[1][5] < group.points[1][5], "the category's own lists come after its groups")
    test.assertTrue(world.browser.ownLabel:IsShown())
    test.assertEqual("LISTS IN PROFESSIONS", world.browser.ownLabel.text)
    test.assertTrue(world.browser.rows[1].points[1][5] < world.browser.ownLabel.points[1][5], "under its label")

    click(group)
    test.assertEqual(addon.Theme.TEXTURES.chevron, group.chevron.texture)
    local shown = texts(world)
    test.assertContains(shown, "Forge Work")
    test.assertContains(shown, "Daily Carry")
    test.assertEqual(16, world.browser.rows[1].points[1][4], "a group's lists sit a step in")

    click(group)
    test.assertEqual(nil, string.find(texts(world), "Forge Work", 1, true), "closed again")
end)

-- The labels of the editor's open menu, in order.
local function editorMenuLabels(editor)
    local labels = {}
    local index
    for index = 1, #editor.menu.items do
        local item = editor.menu.items[index]
        if item:IsVisible() then
            table.insert(labels, item.label.text .. (item.check:IsShown() and "✓" or ""))
        end
    end
    return table.concat(labels, ",")
end

-- Sets this character's (Aria's) source or disposition for a row's item.
local function setSource(world, entry, ...)
    return addon.CharacterRoutes.SetSource(world.database.characters.aria, entry.itemID, ...)
end

local function setAction(world, entry, ...)
    return addon.CharacterRoutes.SetAction(world.database.characters.aria, entry.itemID, ...)
end

-- Opens list `id` in My lists' editor and returns the editor.
local function editList(world, id)
    openMyLists(world)
    world.window:EditList(id)
    return world.lists.editor
end

test.test("Set storage amount in the My List editor opens Manage Storage on that item", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local editor = editList(world, id)
    editor.rows[1].scripts.OnMouseUp(editor.rows[1], "RightButton")
    chooseMenu(editor, "Set storage amount")
    test.assertEqual("storage", world.window.model.page)
    test.assertEqual(1, world.database.characters.aria.storage[200])
end)

test.test("the editor's right-click sets a row's source, with a Craft on picker listing me first", function()
    local world = newWorld()
    world.database.characters.zed = addon.Persistence.NewCharacter("Zed")
    world.database.characters.bryn = addon.Persistence.NewCharacter("Brin Hollowmere")
    local id = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local editor = editList(world, id)
    local row = editor.rows[1]
    test.assertFalse(row.routes:IsShown(), "no tag on the defaults")

    row.scripts.OnMouseUp(row, "RightButton")
    test.assertEqual("Allow extras,Move to Limit,Set Source Location ›,Set Disposition ›,Set storage amount,Ignore on this character,Remove",
        editorMenuLabels(editor))
    chooseMenu(editor, "Set Source Location ›")
    test.assertTrue(editor.menuCatcher:IsShown(), "a submenu keeps the menu open")
    test.assertEqual("None✓,Vendor,AH,Gather,Craft (self),Craft on ›,From ›", editorMenuLabels(editor))
    chooseMenu(editor, "Craft on ›")
    test.assertEqual("Brin Hollowmere,Zed", editorMenuLabels(editor), "other characters only")
    chooseMenu(editor, "Brin Hollowmere")

    local entry = world.database.lists[id].items[1]
    local sources = world.database.characters.aria.sources
    test.assertFalse(editor.menuCatcher:IsShown())
    test.assertEqual("craft", sources[200].kind, "on this character, not the row")
    test.assertEqual("bryn", sources[200].character, "stored by key")
    test.assertEqual(nil, entry.source, "the row holds no route")
    test.assertTrue(row.routes:IsShown())
    test.assertEqual("Source: Craft on Brin Hollowmere", row.routes.text, "shown by name")

    row.scripts.OnMouseUp(row, "RightButton")
    chooseMenu(editor, "Set Source Location ›")
    test.assertEqual("None,Vendor,AH,Gather,Craft (self),Craft on ›✓,From ›", editorMenuLabels(editor))
    chooseMenu(editor, "Craft on ›")
    test.assertEqual("Brin Hollowmere✓,Zed", editorMenuLabels(editor))
    editor:CloseMenu()
    row.scripts.OnMouseUp(row, "RightButton")
    chooseMenu(editor, "Set Source Location ›")
    chooseMenu(editor, "Craft (self)")
    test.assertEqual("Source: Craft", row.routes.text, "Craft on this character reads Craft")

    row.scripts.OnMouseUp(row, "RightButton")
    chooseMenu(editor, "Set Source Location ›")
    chooseMenu(editor, "None")
    test.assertEqual(nil, sources[200])
    test.assertFalse(row.routes:IsShown())
end)

test.test("the editor's right-click sets an action on every row, with Mail to listing Bank (me) first", function()
    local world = newWorld()
    world.database.characters.bryn = addon.Persistence.NewCharacter("Brin Hollowmere")
    local id = makeList(world, "Healer", "cat1", { { itemID = 300, mode = "limit", count = 0 } })
    local editor = editList(world, id)
    local row = editor.rows[1]

    row.scripts.OnMouseUp(row, "RightButton")
    test.assertEqual(nil, string.find(editorMenuLabels(editor), "Source", 1, true), "Limit rows have no source")
    chooseMenu(editor, "Set Disposition ›")
    test.assertEqual("Bank✓,Mail to ›,Vendor,AH,Craft ›,Destroy", editorMenuLabels(editor))
    chooseMenu(editor, "Vendor")
    local actions = world.database.characters.aria.actions
    test.assertEqual("vendor", actions[300].kind)
    test.assertEqual("Disposition: Sell", row.routes.text)

    row.scripts.OnMouseUp(row, "RightButton")
    chooseMenu(editor, "Set Disposition ›")
    chooseMenu(editor, "Mail to ›")
    test.assertEqual("Bank (me),Brin Hollowmere", editorMenuLabels(editor))
    chooseMenu(editor, "Brin Hollowmere")
    test.assertEqual("bryn", actions[300].character)
    test.assertEqual("Disposition: Mail to Brin Hollowmere", row.routes.text)

    row.scripts.OnMouseUp(row, "RightButton")
    chooseMenu(editor, "Set Disposition ›")
    test.assertEqual("Bank,Mail to ›✓,Vendor,AH,Craft ›,Destroy", editorMenuLabels(editor))
    chooseMenu(editor, "Bank")
    test.assertEqual("bank", actions[300].kind, "Bank can be picked outright")
    test.assertFalse(row.routes:IsShown(), "and looks like no action")
end)

test.test("the Craft submenu has a search box and a scrollable list instead of More (#170)", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1", { { itemID = 300, mode = "limit", count = 0 } })
    local editor = editList(world, id)
    local recipes = {}
    local index
    for index = 1, 30 do
        table.insert(recipes, { recipeID = index, label = "Recipe " .. index })
    end
    table.insert(recipes, { recipeID = 99, label = "Heavy Armor Kit" })
    local chosen
    local function open(current)
        editor:ShowMenu(addon.RouteMenus.CraftRecipes(current, recipes, function(_, _, _, recipeID)
            chosen = recipeID
        end), editor.rows[1])
        return editor.menu.search
    end
    local search = open(99)
    test.assertEqual("No recipe", editorMenuLabels(editor), "No recipe stays at the top, no More")
    test.assertTrue(search.frame:IsShown())
    test.assertTrue(search.box:HasFocus(), "typing starts right away")
    local function listed()
        local labels = {}
        local row
        for _, row in ipairs(search.rows) do
            if row:IsShown() then
                table.insert(labels, row.label.text .. (row.check:IsShown() and "✓" or ""))
            end
        end
        return labels
    end
    test.assertEqual(31, #listed(), "every recipe is in the scroll list")
    test.assertEqual("Craft into Heavy Armor Kit✓", listed()[31], "the saved recipe stays checked")

    search.box:SetText("HEAVY")
    search.box.scripts.OnTextChanged(search.box)
    test.assertEqual("Craft into Heavy Armor Kit✓", table.concat(listed(), ","), "case-insensitive substring")
    test.assertFalse(search.empty:IsShown())
    local shown = search.rows[1]
    shown.scripts.OnClick(shown, "LeftButton")
    test.assertEqual(99, chosen, "choosing a filtered recipe saves it")
    test.assertFalse(search.box:HasFocus(), "the box lets go of the keyboard once the menu closes")
    test.assertFalse(editor.menuCatcher:IsShown())

    search = open(nil)
    search.box:SetText("zzz")
    search.box.scripts.OnTextChanged(search.box)
    test.assertEqual(0, #listed())
    test.assertTrue(search.empty:IsShown())
    test.assertEqual("No recipes match", search.empty.text)
    search.box.scripts.OnEscapePressed(search.box)
    test.assertFalse(editor.menuCatcher:IsShown(), "Esc closes the menu")
    test.assertFalse(search.box:HasFocus())

    editor:ShowMenu({ { "Plain", function() end } }, editor.rows[1])
    test.assertFalse(editor.menu.search.frame:IsShown(), "other menus have no search box")
end)

test.test("a row naming a forgotten character keeps the name, dimmed", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local items = world.database.lists[id].items
    setSource(world, items[1], "craft", "gone", "Gone Away")
    local editor = editList(world, id)

    test.assertEqual("Source: Craft on Gone Away (forgotten)", editor.rows[1].routes.text)
    test.assertEqual(addon.Theme.COLORS.faint[1], editor.rows[1].routes.color[1])
end)

test.test("a shared list's characters each keep their own source", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3", { carry(200, 5) })
    world.library:Link("aria", id)
    local editor = editList(world, id)
    local row = editor.rows[1]
    row.scripts.OnMouseUp(row, "RightButton")
    chooseMenu(editor, "Set Source Location ›")
    chooseMenu(editor, "Craft (self)")

    local bryn = addon.CarryState.Create({ base = world.database.characters.bryn.characterList,
        universal = world.database.universalList, library = world.library, characterKey = "bryn",
        nameOf = function() return "" end })
    test.assertEqual("Source: Craft", addon.RowRoutes.Tag(world.state:Routes(200)))
    test.assertEqual(nil, addon.RowRoutes.Tag(bryn:Routes(200)), "Bryn's source is Bryn's own")
    test.assertEqual(nil, world.database.lists[id].items[1].source, "the shared row holds no route")
end)

test.test("the read-only Library view shows no sources or dispositions", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3", { carry(200, 5), carry(100, 2) })
    local items = world.database.lists[id].items
    setSource(world, items[1], "craft", "bryn", "Brin Hollowmere")
    setAction(world, items[1], "vendor")
    openLibrary(world)
    click(browserRow(world, "Molten Core"))

    local shown = texts(world)
    test.assertContains(shown, "Major Healing Potion")
    test.assertEqual(nil, string.find(shown, "Source:", 1, true))
    test.assertEqual(nil, string.find(shown, "Disposition:", 1, true))
end)

-- A visible Kit check row's route text ("" when hidden).
-- What a Kit check row says about its place: its quiet route label, or
-- the group heading it sits under when that already says it.
local function routeText(world, name)
    local row = kitRow(world, name)
    return row.route:IsShown() and row.route.text or row.group
end

-- The labels of the Kit check's open row menu, in order.
local function rowMenuLabels(world)
    local labels = {}
    local index
    for index = 1, #world.kitCheck.rowMenu.items do
        local item = world.kitCheck.rowMenu.items[index]
        if item:IsVisible() then
            table.insert(labels, item.label.text .. (item.check:IsShown() and "✓" or ""))
        end
    end
    return table.concat(labels, ",")
end

local function chooseRowMenu(world, label)
    local index
    for index = 1, #world.kitCheck.rowMenu.items do
        local item = world.kitCheck.rowMenu.items[index]
        if item:IsVisible() and item.label.text == label then
            click(item)
            return
        end
    end
    error("no row menu item " .. label)
end

test.test("Kit check rows show the source on Still need and the action on Leave behind", function()
    local world = newWorld()
    world.database.characters.bryn = addon.Persistence.NewCharacter("Brin Hollowmere")
    local mine, theirs, plain = carry(100, 5), carry(200, 5), carry(300, 1)
    setSource(world, mine, "craft", "aria", "Aria")
    setSource(world, theirs, "craft", "bryn", "Brin Hollowmere")
    local sell = { itemID = 400, mode = "limit", count = 0 }
    setAction(world, sell, "vendor")
    local toMe = { itemID = 500, mode = "limit", count = 0 }
    setAction(world, toMe, "mail", "aria", "Aria")
    local toBryn = { itemID = 600, mode = "limit", count = 0 }
    setAction(world, toBryn, "mail", "bryn", "Brin Hollowmere")
    local banked = { itemID = 700, mode = "limit", count = 0 }
    makeList(world, "Healer", "cat1", { mine, theirs, plain, sell, toMe, toBryn, banked }, true)
    world.state:SetCounts({ [400] = 2, [500] = 2, [600] = 2, [700] = 2 })
    world.window:Show()

    test.assertEqual("Craft", routeText(world, "Morning Glory Dew"),
        "crafted here, with no profession read yet: the warning icon carries the text, not the row")
    test.assertEqual("Crafted on Brin Hollowmere", routeText(world, "Major Healing Potion"), "no inline stock text")
    test.assertEqual("Brin Hollowmere · 0 in bank, 0 on hand", kitRow(world, "Major Healing Potion").info.lines[1],
        "never seen: zero, in the info icon")
    test.assertEqual("No source", routeText(world, "Elixir of the Mongoose"), "no source: the No source group")
    test.assertEqual("Sell", routeText(world, "Thing 400"))
    test.assertEqual("Bank", routeText(world, "Thing 500"), "Mail to me acts as Bank here")
    test.assertEqual("Mail to Brin Hollowmere", routeText(world, "Thing 600"))
    test.assertEqual("Bank", routeText(world, "Thing 700"), "no action reads Bank")

    local bryn = addon.CarryState.Create({ base = {}, library = world.library, characterKey = "bryn",
        nameOf = function() return "" end })
    local brynRecord = world.database.characters.bryn
    addon.CharacterRoutes.SetAction(brynRecord, 600, "mail", "bryn", "Brin Hollowmere")
    addon.CharacterRoutes.SetSource(brynRecord, 200, "craft", "bryn", "Brin Hollowmere")
    test.assertEqual("bank", bryn:Routes(600).action, "and Mail to Bryn is Bank on Bryn")
    test.assertEqual("craft", bryn:Routes(200).source, "and Craft on Bryn reads Craft there")
end)

test.test("Still need and Leave behind group their rows under place headings", function()
    local world = newWorld()
    world.database.characters.bryn = addon.Persistence.NewCharacter("Brin Hollowmere")
    local vendor, theirs, plain = carry(100, 5), carry(200, 5), carry(300, 1)
    setSource(world, vendor, "vendor")
    setSource(world, theirs, "craft", "bryn", "Brin Hollowmere")
    local sell = { itemID = 400, mode = "limit", count = 0 }
    setAction(world, sell, "vendor")
    local toBryn = { itemID = 600, mode = "limit", count = 0 }
    setAction(world, toBryn, "mail", "bryn", "Brin Hollowmere")
    local banked = { itemID = 700, mode = "limit", count = 0 }
    makeList(world, "Healer", "cat1", { vendor, theirs, plain, sell, toBryn, banked }, true)
    world.state:SetCounts({ [400] = 2, [600] = 2, [700] = 2 })
    world.window:Show()

    local headings = {}
    local index
    for index = 1, #world.kitCheck.need.groupHeadings do
        local heading = world.kitCheck.need.groupHeadings[index]
        if heading:IsShown() then
            table.insert(headings, heading.text)
        end
    end
    test.assertEqual("Vendor · 1,Crafted on Brin Hollowmere · 1,No source · 1,Bank · 1,Mail to Brin Hollowmere · 1,Sell · 1",
        table.concat(headings, ","))
    test.assertFalse(kitRow(world, "Thing 400").route:IsShown(), "the Sell heading already says it")
    test.assertFalse(kitRow(world, "Major Healing Potion").route:IsShown(), "the crafter's stock is in the info icon")
    test.assertTrue(kitRow(world, "Major Healing Potion").info:IsShown(), "the crafter's stock still shows")
end)

test.test("right-clicking a Still need row changes this character's source at once", function()
    local world = newWorld()
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5) }, true)
    world.window:Show()

    click(kitRow(world, "Major Healing Potion"), "RightButton")
    test.assertEqual("Set Source Location ›,Edit,Set storage amount,Ignore on this character", rowMenuLabels(world))
    chooseRowMenu(world, "Set Source Location ›")
    test.assertTrue(world.kitCheck.rowCatcher:IsShown(), "the submenu opens in place")
    test.assertEqual("None✓,Vendor,AH,Gather,Craft (self)", rowMenuLabels(world))
    chooseRowMenu(world, "AH")

    test.assertFalse(world.kitCheck.rowCatcher:IsShown())
    test.assertEqual("ah", world.database.characters.aria.sources[200].kind)
    test.assertEqual(nil, world.database.lists[healer].items[1].source, "the list is untouched")
    test.assertEqual("AH", routeText(world, "Major Healing Potion"), "the row updates at once")
end)

test.test("Edit on a Kit check row opens the current Mission Profile in the editor", function()
    local world = newWorld()
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local trip = world.state:CreateProfile("Trip")
    world.state:SetChecked(trip, healer, true)
    world.state:SelectProfile(trip)
    world.window:Show()

    click(kitRow(world, "Major Healing Potion"), "RightButton")
    chooseRowMenu(world, "Edit")

    test.assertEqual("profiles", world.window.model.page)
    test.assertTrue(world.window.model:IsExpanded())
    test.assertEqual(trip, world.profiles.chosen)
    test.assertEqual("Trip", world.profiles.picker.label.text)
end)

test.test("Edit on the Custom profile opens the item's list in My lists", function()
    local world = newWorld()
    local healer = makeList(world, "Healer", "cat1", { carry(200, 5) }, true)
    world.window:Show()

    click(kitRow(world, "Major Healing Potion"), "RightButton")
    chooseRowMenu(world, "Edit")

    test.assertEqual("lists", world.window.model.page)
    test.assertEqual(healer, world.lists.editing)
end)

test.test("Edit on the Custom profile opens the Base loadout tab that holds the row", function()
    local world = newWorld({ carry(300, 1) })
    table.insert(world.database.universalList, carry(100, 2))
    world.window:Show()
    local base = world.window.views.base

    click(kitRow(world, "Morning Glory Dew"), "RightButton")
    chooseRowMenu(world, "Edit")
    test.assertEqual("base", world.window.model.page)
    test.assertEqual("universal", base.tab, "a Universal row opens the Universal tab")

    world.window:ToggleView()
    click(kitRow(world, "Elixir of the Mongoose"), "RightButton")
    chooseRowMenu(world, "Edit")
    test.assertEqual("base", world.window.model.page)
    test.assertEqual("character", base.tab, "a character-list row opens the character tab")
end)

test.test("right-clicking a Leave behind row on a shared list changes this character's disposition only", function()
    local world = newWorld()
    local id = otherCharacter(world, "Molten Core", "cat3", { { itemID = 300, mode = "limit", count = 0 } })
    world.library:Link("aria", id)
    addon.Profiles.SetChecked(world.library:Character("aria"), "custom", id, true)
    world.state:SetCounts({ [300] = 4 })
    world.window:Show()

    click(kitRow(world, "Elixir of the Mongoose"), "RightButton")
    test.assertEqual("Set Disposition ›,Edit,Set storage amount,Ignore on this character", rowMenuLabels(world))
    chooseRowMenu(world, "Set Disposition ›")
    test.assertEqual("Bank✓,Mail to ›,Vendor,AH,Craft ›,Destroy", rowMenuLabels(world))
    chooseRowMenu(world, "Mail to ›")
    test.assertEqual("Bank (me),Brin Hollowmere", rowMenuLabels(world))
    chooseRowMenu(world, "Brin Hollowmere")

    test.assertEqual("bryn", world.database.characters.aria.actions[300].character)
    test.assertEqual(nil, world.database.lists[id].items[1].action, "the shared list is untouched")
    test.assertEqual(nil, world.database.characters.bryn.actions[300], "Bryn's disposition is untouched")
    test.assertEqual("Mail to Brin Hollowmere", routeText(world, "Elixir of the Mongoose"))
end)

test.test("the Kit check row menu's Craft submenu has the search box and scroll list, not More (#172)", function()
    local world = newWorld({ { itemID = 300, mode = "limit", count = 0 } })
    local aria = world.database.characters.aria
    local recipes = {}
    local index
    for index = 1, 30 do
        table.insert(recipes, { itemID = 1000 + index, recipeID = index, minYield = 1,
            reagents = { { itemIDs = { 300 }, count = 1 } } })
    end
    table.insert(recipes, { itemID = 100, recipeID = 99, minYield = 1,
        reagents = { { itemIDs = { 300 }, count = 1 } } })
    addon.RecipeBook.Record(aria.recipes, { key = "185", name = "Cooking", recipes = recipes }, 1)
    world.state:SetCounts({ [300] = 4 })
    world.window:Show()

    click(kitRow(world, "Elixir of the Mongoose"), "RightButton")
    chooseRowMenu(world, "Set Disposition ›")
    chooseRowMenu(world, "Craft ›")
    test.assertEqual("No recipe✓", rowMenuLabels(world), "No recipe stays on top, with no More")
    local search = world.kitCheck.rowMenu.search
    test.assertTrue(search.frame:IsShown())
    test.assertTrue(search.box:HasFocus())
    local function listed()
        local count = 0
        local row
        for _, row in ipairs(search.rows) do
            if row:IsShown() then
                count = count + 1
            end
        end
        return count
    end
    test.assertEqual(31, listed())
    search.box:SetText("morning")
    search.box.scripts.OnTextChanged(search.box)
    test.assertEqual(1, listed(), "case-insensitive substring")
    click(search.rows[1])
    test.assertEqual(99, addon.CharacterRoutes.ActionRecipe(aria, 300), "choosing a filtered recipe saves it")
    test.assertFalse(world.kitCheck.rowCatcher:IsShown())
    test.assertFalse(search.box:HasFocus(), "the box lets go of the keyboard")

    click(kitRow(world, "Elixir of the Mongoose"), "RightButton")
    test.assertFalse(world.kitCheck.rowMenu.search.frame:IsShown(), "other menus have no search box")
end)

test.test("Universal and character list rows get the submenus too", function()
    local world = newWorld({ carry(300, 1) })
    table.insert(world.database.universalList, carry(100, 2))
    world.window:Show()

    click(kitRow(world, "Morning Glory Dew"), "RightButton")
    chooseRowMenu(world, "Set Source Location ›")
    chooseRowMenu(world, "Gather")
    test.assertEqual("gather", world.database.characters.aria.sources[100].kind)

    click(kitRow(world, "Elixir of the Mongoose"), "RightButton")
    chooseRowMenu(world, "Set Source Location ›")
    chooseRowMenu(world, "Vendor")
    test.assertEqual("vendor", world.database.characters.aria.sources[300].kind)
end)

test.test("a Crafted on row shows the crafter's bank and bags apart, never as carried", function()
    local world = newWorld()
    world.database.characters.bryn = addon.Persistence.NewCharacter("Brin Hollowmere")
    addon.BankSnapshot.Record(world.database.characters.bryn.bank, { [200] = 2 }, 1000)
    addon.CharacterSnapshot.Record(world.database.characters.bryn.bags, { [200] = 10 }, 1000)
    local row = carry(200, 5)
    setSource(world, row, "craft", "bryn", "Brin Hollowmere")
    makeList(world, "Healer", "cat1", { row }, true)
    world.state:SetCounts({ [200] = 1 })
    world.window:Show()

    test.assertEqual("Crafted on Brin Hollowmere", routeText(world, "Major Healing Potion"), "no inline stock text")
    local info = kitRow(world, "Major Healing Potion").info
    test.assertTrue(info:IsShown())
    test.assertEqual("Interface\\FriendsFrame\\InformationIcon", info.texture.texture)
    test.assertEqual("Brin Hollowmere · 2 in bank, 10 on hand", info.lines[1])
    test.assertContains(texts(world), "STILL NEED · 1", "Bryn's stock never counts toward Aria's 5")
end)

test.test("on the Kit check a forgotten character keeps its name, dimmed, and acts as no source or Bank", function()
    local world = newWorld()
    local short = carry(200, 5)
    setSource(world, short, "craft", "gone", "Gone Away")
    local extra = { itemID = 300, mode = "limit", count = 0 }
    setAction(world, extra, "mail", "gone", "Gone Away")
    makeList(world, "Healer", "cat1", { short, extra }, true)
    world.state:SetCounts({ [300] = 3 })
    world.window:Show()

    test.assertEqual("Gone Away (forgotten)", routeText(world, "Major Healing Potion"))
    test.assertEqual(addon.Theme.COLORS.faint[1], kitRow(world, "Major Healing Potion").route.color[1])
    test.assertEqual(nil, world.state:Routes(short.itemID).source, "no source")
    test.assertEqual("Bank · Gone Away (forgotten)", routeText(world, "Elixir of the Mongoose"))
    test.assertEqual("bank", world.state:Routes(extra.itemID).action, "acts as Bank")
end)

test.test("the state's jobs and pulse set use each row's resolved routes", function()
    local world = newWorld()
    world.database.characters.bryn = addon.Persistence.NewCharacter("Brin Hollowmere")
    local toMe = { itemID = 100, mode = "limit", count = 0 }
    setAction(world, toMe, "mail", "aria", "Aria")
    local toBryn = { itemID = 200, mode = "limit", count = 0 }
    setAction(world, toBryn, "mail", "bryn", "Brin Hollowmere")
    local buy = carry(300, 5)
    setSource(world, buy, "vendor")
    makeList(world, "Healer", "cat1", { toMe, toBryn, buy }, true)
    world.state:SetCounts({ [100] = 1, [200] = 1, [300] = 1 })

    local atBank = world.state:PulseItems("bank")
    test.assertTrue(atBank[100], "Mail to me pulses at the bank")
    test.assertEqual(nil, atBank[200])
    test.assertTrue(world.state:PulseItems("mailbox")[200])

    local jobs = world.state:Jobs(function(itemID)
        return itemID == 300 and 2 or nil
    end)
    test.assertEqual(1, #jobs.stillNeed)
    test.assertEqual(4, jobs.stillNeed[1].shortfall)
    test.assertEqual("vendor", jobs.stillNeed[1].source)
    test.assertEqual(2, jobs.stillNeed[1].inBank)
    test.assertTrue(addon.PlaceJobs.HasJob("bank", jobs))
    test.assertTrue(addon.PlaceJobs.HasJob("mailbox", jobs))
end)

test.test("long lists scroll inside bounded heights, keeping Custom last and the chosen row in view (#79)", function()
    local world = newWorld()
    local KitCheck, MissionProfiles, NewListDialog = addon.KitCheck, addon.MissionProfiles, addon.NewListDialog
    local ids = {}
    local index
    for index = 1, 30 do
        ids[index] = world.state:CreateProfile(string.format("Trip %02d", index))
    end
    world.state:SelectProfile(ids[25])
    world.window:Show()

    -- The Kit check profile dropdown.
    click(world.kitCheck.profilePicker)
    local menu = world.kitCheck.profileMenu
    test.assertEqual(KitCheck.PROFILE_MENU_MAX * KitCheck.MENU_ROW, menu.scroll.viewHeight)
    test.assertEqual(KitCheck.PROFILE_MENU_MAX * KitCheck.MENU_ROW + 12, menu:GetHeight())
    test.assertEqual(31 * KitCheck.MENU_ROW, menu.scroll.contentHeight)
    test.assertEqual("Custom", menu.items[31].label.text, "Custom stays last")
    local pickedAt = 24 * KitCheck.MENU_ROW
    test.assertTrue(menu.scroll.offset <= pickedAt
        and pickedAt + KitCheck.MENU_ROW <= menu.scroll.offset + menu.scroll.viewHeight, "Trip 25 in view")
    world.kitCheck:CloseProfileMenu()

    -- The Mission profiles picker's dropdown.
    world.window:ShowPage("profiles")
    click(world.profiles.picker)
    local column = world.profiles.profileMenu.scroll
    test.assertEqual(MissionProfiles.MENU_MAX_ROWS * MissionProfiles.MENU_ROW, column.viewHeight)
    test.assertEqual(31 * MissionProfiles.MENU_ROW, column.contentHeight, "30 profiles and New profile")
    world.profiles:CloseProfileMenu()

    -- The New list category menu.
    for index = 1, 20 do
        world.state:AddCategory(string.format("Shelf %02d", index))
    end
    world.dialog:Show(world.window.frame)
    openCategories(world)
    local categories = world.dialog.categoryMenu
    test.assertEqual(NewListDialog.MENU_MAX_ROWS * NewListDialog.MENU_ROW, categories.scroll.viewHeight)
    test.assertEqual(NewListDialog.MENU_MAX_ROWS * NewListDialog.MENU_ROW + 8, categories:GetHeight())
    test.assertTrue(categories.scroll.contentHeight > categories.scroll.viewHeight)
    world.dialog:CloseCategoryMenu()
end)

test.test("an open Ignoring block scrolls past its cap; only the viewport counts toward the height (#79)", function()
    local world = newWorld()
    local KitCheck = addon.KitCheck
    local index
    for index = 1, 20 do
        table.insert(world.database.universalList, carry(1000 + index, 1))
        world.state:Ignore("universal", 1000 + index)
    end
    world.window:Show()
    click(world.kitCheck.ignored.toggle)
    local scroll = world.kitCheck.ignored.scroll
    test.assertEqual(KitCheck.IGNORED_MAX * KitCheck.IGNORED_ROW, scroll.viewHeight)
    test.assertEqual(20 * KitCheck.IGNORED_ROW, scroll.contentHeight)
    test.assertEqual(KitCheck.IGNORED_LINE + KitCheck.IGNORED_MAX * KitCheck.IGNORED_ROW + 4, world.kitCheck.ignoredHeight)
end)

-- Craft (self) on the Kit check (#111): Morning Glory Dew (100) is cooked
-- from 2 Major Healing Potion (200) and 1 Elixir of the Mongoose (300).
local function craftWorld()
    local world = newWorld({ carry(100, 3) })
    local aria = world.database.characters.aria
    addon.CharacterRoutes.SetSource(aria, 100, "craft", "aria", "Aria", "aria")
    addon.RecipeBook.Record(aria.recipes, { key = "185", name = "Cooking", recipes = {
        { itemID = 100, recipeID = 1, minYield = 1,
            reagents = { { itemIDs = { 200 }, count = 2 }, { itemIDs = { 300 }, count = 1 } } },
    } }, 1)
    world.state:SetCounts({})
    world.window:Show()
    return world
end

test.test("a Craft (self) row reads Craft N and its reagents say what they're for", function()
    local world = craftWorld()

    test.assertEqual("Craft 3", routeText(world, "Morning Glory Dew"))
    local potion = kitRow(world, "Major Healing Potion")
    test.assertEqual("for Morning Glory Dew", potion.source.text)
    test.assertEqual("0 / 6", potion.count.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    test.assertEqual("Morning Glory Dew: 3 crafts × 2", potion.tooltipLines[1])
    test.assertEqual("No source", routeText(world, "Elixir of the Mongoose"), "grouped like any Still need row")
end)

test.test("a derived row offers Set Source Location and Ignore on recipes", function()
    local world = craftWorld()

    click(kitRow(world, "Elixir of the Mongoose"), "RightButton")
    test.assertEqual("Set Source Location ›,Set storage amount,Ignore on this character", rowMenuLabels(world))
    chooseRowMenu(world, "Set Source Location ›")
    chooseRowMenu(world, "Vendor")
    test.assertEqual("vendor", world.database.characters.aria.sources[300].kind)
    test.assertEqual("Vendor", routeText(world, "Elixir of the Mongoose"))

    click(kitRow(world, "Elixir of the Mongoose"), "RightButton")
    chooseRowMenu(world, "Ignore on this character")
    test.assertTrue(world.state:IsIgnored(addon.Ignores.RECIPES, 300))
    test.assertEqual(nil, string.find(texts(world), "Elixir of the Mongoose", 1, true), "only the ignored line keeps it")
    test.assertContains(texts(world), "Ignoring 1 item")
end)

test.test("an unscanned or unknown Craft (self) row says why and derives nothing", function()
    local world = newWorld({ carry(100, 3) })
    addon.CharacterRoutes.SetSource(world.database.characters.aria, 100, "craft", "aria", "Aria", "aria")
    world.state:SetCounts({})
    world.window:Show()
    test.assertEqual("Craft", routeText(world, "Morning Glory Dew"))
    test.assertEqual(nil, string.find(texts(world), "Open the profession window", 1, true), "no inline text")
    test.assertEqual(nil, string.find(texts(world), "Major Healing Potion", 1, true))

    local tooltip = { lines = {} }
    function tooltip:SetOwner() self.lines = {} end
    function tooltip:SetText(text) self.title = text end
    function tooltip:AddLine(text) table.insert(self.lines, text) end
    function tooltip:Show() self.shown = true end
    function tooltip:Hide() self.shown = false end
    world.environment.GameTooltip = tooltip
    local row = kitRow(world, "Morning Glory Dew")
    test.assertTrue(row.warning:IsShown(), "the warning icon shows on the unscanned row")
    test.assertEqual("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew", row.warning.texture.texture)
    row.warning.scripts.OnEnter(row.warning)
    test.assertEqual("Open the profession window that crafts this item", tooltip.title)
    test.assertEqual(0, #tooltip.lines, "no professions named here, so nothing follows the first line")
    row.warning.scripts.OnLeave(row.warning)
    test.assertFalse(tooltip.shown)

    world.state.recipeContext = function()
        return { { key = "185", name = "Cooking" } }, true
    end
    addon.RecipeBook.Record(world.database.characters.aria.recipes, { key = "185", name = "Cooking", recipes = {} }, 1)
    world.state:Changed()
    test.assertEqual("You don't know this recipe", routeText(world, "Morning Glory Dew"))
    test.assertFalse(kitRow(world, "Morning Glory Dew").warning:IsShown(), "no warning once the recipe is read")
end)

test.test("a From row shows a blue info icon with the stock and age, clear of the warning icon", function()
    local world = newWorld()
    world.database.characters.alfred = addon.Persistence.NewCharacter("Alfred")
    addon.BankSnapshot.Record(world.database.characters.alfred.bank, { [200] = 2 }, 1000)
    addon.CharacterSnapshot.Record(world.database.characters.alfred.bags, { [200] = 10 }, 1000)
    local from, plain = carry(200, 5), carry(300, 1)
    setSource(world, from, "from", "alfred", "Alfred")
    makeList(world, "Healer", "cat1", { from, plain }, true)
    world.state:SetCounts({ [200] = 1, [300] = 0 })
    world.window:Show()

    local row = kitRow(world, "Major Healing Potion")
    test.assertFalse(row.route:IsShown(), "no inline text to overlap other text")
    test.assertTrue(row.info:IsShown())
    test.assertEqual("Alfred · 2 in bank, 10 on hand", row.info.lines[1])
    test.assertEqual(2, #row.info.lines, "the Seen line follows")
    test.assertFalse(row.warning:IsShown(), "no warning here")

    local tooltip = { lines = {} }
    function tooltip:SetOwner() self.lines = {} end
    function tooltip:SetText(text) self.title = text end
    function tooltip:AddLine(text) table.insert(self.lines, text) end
    function tooltip:Show() self.shown = true end
    function tooltip:Hide() self.shown = false end
    world.environment.GameTooltip = tooltip
    row.info.scripts.OnEnter(row.info)
    test.assertEqual("Alfred · 2 in bank, 10 on hand", tooltip.title)
    test.assertEqual(1, #tooltip.lines)

    test.assertFalse(kitRow(world, "Elixir of the Mongoose").info:IsShown(), "other rows have none")

    -- Both icons on one row sit side by side.
    local both = kitRow(world, "Major Healing Potion")
    local nextOffset = addon.KitCheck.PlaceIcon(both, both.warning, { "warn" }, "Major Healing Potion", 0)
    test.assertEqual(18, nextOffset, "a second icon starts past the first, 14 wide")
    addon.KitCheck.PlaceIcon(both, both.info, { "info" }, "Major Healing Potion", nextOffset)
    test.assertEqual(both.warning.points[1][4] + 18, both.info.points[1][4], "side by side, no overlap")
end)

test.test("icons take room off the name's right end, so a long name truncates before them", function()
    local row = { name = { points = {}, GetStringWidth = function() return 400 end,
        ClearAllPoints = function(self) self.points = {} end,
        SetPoint = function(self, ...) table.insert(self.points, { ... }) end }, icon = {} }
    local function button()
        return { SetPoint = function(self, ...) self.point = { ... } end, ClearAllPoints = function() end,
            Show = function() end, Hide = function() end }
    end
    local warning, info = button(), button()
    local function nameRight()
        return row.name.points[#row.name.points][4]
    end
    local offset = addon.KitCheck.PlaceIcon(row, warning, { "warn" }, "A very long name", 0)
    addon.KitCheck.PlaceIcon(row, info, { "info" }, "A very long name", offset)
    test.assertEqual(-(96 + 18 + 18 + 4), nameRight(), "both icons reserved")
    test.assertEqual(150 + 4 + 18, info.point[4], "icons sit after the (capped) visible text")
    addon.KitCheck.PlaceIcon(row, warning, {}, "Short", 0)
    addon.KitCheck.PlaceIcon(row, info, {}, "Short", 0)
    test.assertEqual(-96, nameRight(), "no icon: nothing reserved")
end)

test.test("the Kit check's Lists dropdown is the shared ListsMenu widget", function()
    local world = newWorld()
    world.window:Show()
    click(world.kitCheck.listsChip)

    test.assertTrue(world.kitCheck.listsMenu:IsShown())
    test.assertEqual(world.kitCheck.listsMenu.menu, world.kitCheck.menu)
    click(world.kitCheck.listsChip)
    test.assertFalse(world.kitCheck.listsMenu:IsShown(), "the chip toggles it closed")
end)

-- Runs every waiting timer (the fake C_Timer keeps adding to the same table).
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

local function openStorage(world)
    world.window:Show()
    world.window:ShowPage("storage")
end

local function storageRows(world)
    local rows = {}
    local index
    for index = 1, #world.storage.rows do
        if world.storage.rows[index]:IsShown() then
            table.insert(rows, world.storage.rows[index])
        end
    end
    return rows
end

test.test("the Manage Storage page adds by typing, refuses duplicates, and removes", function()
    local world = newWorld()
    openStorage(world)
    test.assertContains(texts(world, world.storage.page), "Nothing yet.")

    world.storage.addBox:SetText("100")
    world.storage.addBox.scripts.OnEnterPressed(world.storage.addBox)
    test.assertEqual(1, world.database.characters.aria.storage[100])
    test.assertEqual("", world.storage.addBox:GetText())
    local rows = storageRows(world)
    test.assertEqual(1, #rows)
    test.assertEqual("Morning Glory Dew", rows[1].name.text)
    test.assertEqual("Bank not seen", rows[1].bank.text)
    test.assertEqual(nil, string.find(texts(world, world.storage.page), "Nothing yet.", 1, true))

    world.storage.addBox:SetText("100")
    world.storage.addBox.scripts.OnEnterPressed(world.storage.addBox)
    test.assertContains(texts(world, world.storage.page), "Already on the storage list.")
    test.assertEqual(1, #storageRows(world))

    click(rows[1].removeButton)
    test.assertEqual(nil, world.database.characters.aria.storage[100])
    test.assertEqual(0, #storageRows(world))
end)

test.test("the Manage Storage page takes drops from the bags and edits the keep amount", function()
    local world = newWorld()
    openStorage(world)
    world.cursor.item = 200
    world.storage.addHolder.scripts.OnReceiveDrag(world.storage.addHolder)
    test.assertEqual(1, world.database.characters.aria.storage[200])
    test.assertEqual(nil, world.cursor.item, "the item goes back to the bag")

    world.cursor.item = 300
    world.storage.scroll.scripts.OnReceiveDrag(world.storage.scroll)
    test.assertEqual(1, world.database.characters.aria.storage[300])

    world.database.characters.aria.bank = { seenAt = 10, counts = { [200] = 15 } }
    world.state:Changed()
    local row
    local index
    for index = 1, #storageRows(world) do
        if storageRows(world)[index].itemID == 200 then
            row = storageRows(world)[index]
        end
    end
    test.assertEqual("In bank: 15", row.bank.text)
    row.keepBox:SetFocus()
    row.keepBox:SetText("20")
    row.keepBox.scripts.OnEditFocusLost(row.keepBox)
    test.assertEqual(20, world.database.characters.aria.storage[200])
    row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
    runTimers(world)
    test.assertEqual(21, world.database.characters.aria.storage[200])
end)

test.test("the wheel on a focused keep box saves the typed amount, steps it, and leaving the box keeps the step", function()
    local world = newWorld()
    openStorage(world)
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 5)
    local row = storageRows(world)[1]
    row.keepBox:SetFocus()
    row.keepBox:SetText("20")
    row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
    test.assertEqual(20, world.database.characters.aria.storage[200], "the typed 20 is saved at once")
    runTimers(world)
    test.assertEqual(21, world.database.characters.aria.storage[200], "20 typed, then one step up")
    test.assertEqual("21", row.keepBox:GetText(), "the focused box shows the step")
    row.keepBox:ClearFocus()
    test.assertEqual(21, world.database.characters.aria.storage[200], "leaving the box doesn't undo the step")
end)

test.test("typing over a pending wheel step saves the typed keep amount, not the step (PR #164)", function()
    local world = newWorld()
    openStorage(world)
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 5)
    local row = storageRows(world)[1]
    row.keepBox:SetFocus()
    row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
    test.assertEqual("6", row.keepBox:GetText())
    row.keepBox:SetText("40")
    row.keepBox:ClearFocus()
    runTimers(world)
    test.assertEqual(40, world.database.characters.aria.storage[200])
    test.assertEqual("40", row.keepBox:GetText())
end)

test.test("a wheel save flushed for another item keeps the new item's displayed step (PR #164)", function()
    local box = { text = "5" }
    function box:GetText() return self.text end
    function box:SetText(text) self.text = text end
    local saved = {}
    local environment = { C_Timer = { After = function() end } }
    addon.Theme.DeferSave(box, environment, 1, 6, function()
        saved[1] = true
        box:SetText("6")
    end)
    box:SetText("9")
    addon.Theme.DeferSave(box, environment, 2, 9, function() saved[2] = true end)
    test.assertTrue(saved[1], "the earlier item's step is saved")
    test.assertEqual("9", box:GetText(), "the new item's display is not redrawn over")
end)

test.test("scrolling Manage Storage only moves the list: no state change, recompute or redraw per wheel step (#174)", function()
    local world = newWorld()
    local clock = 100
    world.environment.GetTime = function()
        return clock
    end
    local index
    for index = 1, 40 do
        world.state:AddStorage(1000 + index)
    end
    openStorage(world)
    world.storage.scroll:SetHeight(300)

    local calls = { changed = 0, entries = 0, saves = 0, refresh = 0 }
    local state = world.state
    local changed, entries, saves = state.Changed, state.StorageEntries, state.SaveRequests
    state.Changed = function(...)
        calls.changed = calls.changed + 1
        return changed(...)
    end
    state.StorageEntries = function(...)
        calls.entries = calls.entries + 1
        return entries(...)
    end
    state.SaveRequests = function(...)
        calls.saves = calls.saves + 1
        return saves(...)
    end
    local refresh = world.storage.Refresh
    world.storage.Refresh = function(...)
        calls.refresh = calls.refresh + 1
        return refresh(...)
    end
    local before = {}
    local itemID, keep
    for itemID, keep in pairs(world.database.characters.aria.storage) do
        before[itemID] = keep
    end

    local scroll = world.storage.scroll
    local row = storageRows(world)[5]
    for index = 1, 10 do
        scroll.scripts.OnMouseWheel(scroll, -1)
        clock = clock + 0.05
        -- A keep box slides under the cursor mid-scroll: the step still scrolls.
        row.keepBox.scripts.OnMouseWheel(row.keepBox, -1)
        clock = clock + 0.05
    end
    test.assertTrue(scroll.offset > 0, "the list scrolled")
    test.assertEqual(20 * (addon.StorageEditor.ROW_HEIGHT + addon.StorageEditor.ROW_GAP), scroll.offset,
        "the keep box's steps scrolled the list too")
    test.assertEqual(0, calls.changed, "no state change per wheel step")
    test.assertEqual(0, calls.saves, "no requests recompute per wheel step")
    test.assertEqual(0, calls.entries, "no storage list rebuild per wheel step")
    test.assertEqual(0, calls.refresh, "no redraw per wheel step")
    for itemID, keep in pairs(before) do
        test.assertEqual(keep, world.database.characters.aria.storage[itemID], "keep amounts unchanged")
    end

    -- Once the list rests, the wheel on a keep box steps its amount again.
    clock = clock + addon.Theme.SCROLL_LATCH_SECONDS + 0.1
    local stepped = row.itemID
    row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
    runTimers(world)
    test.assertEqual(before[stepped] + 1, world.database.characters.aria.storage[stepped])
    test.assertEqual(1, calls.changed)
end)

local function countChanges(world)
    local calls = { changed = 0, saves = 0 }
    local state = world.state
    local changed, saves = state.Changed, state.SaveRequests
    state.Changed = function(...)
        calls.changed = calls.changed + 1
        return changed(...)
    end
    state.SaveRequests = function(...)
        calls.saves = calls.saves + 1
        return saves(...)
    end
    return calls
end

test.test("rolling the wheel on a keep box shows each step at once and saves and recalculates once (#174)", function()
    local world = newWorld()
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 5)
    openStorage(world)
    local row = storageRows(world)[1]
    local calls = countChanges(world)
    local index
    for index = 1, 12 do
        row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
        test.assertEqual(tostring(5 + index), row.keepBox:GetText(), "each step shows at once")
    end
    test.assertEqual(0, calls.changed, "no save or recalculation while the wheel rolls")
    test.assertEqual(5, world.database.characters.aria.storage[200])
    runTimers(world)
    test.assertEqual(17, world.database.characters.aria.storage[200])
    test.assertEqual(1, calls.changed, "one save for the whole roll")
    test.assertEqual(1, calls.saves, "one requests recalculation for the whole roll")
    test.assertEqual("17", row.keepBox:GetText())
    runTimers(world)
    test.assertEqual(1, calls.changed, "nothing left to save")
end)

test.test("a keep box's wheel steps save at once when the mouse leaves or the box loses focus (#174)", function()
    local world = newWorld()
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 5)
    openStorage(world)
    local row = storageRows(world)[1]
    local calls = countChanges(world)
    row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
    row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
    row.keepBox.scripts.OnLeave(row.keepBox)
    test.assertEqual(7, world.database.characters.aria.storage[200], "the mouse leaving saves")
    test.assertEqual(1, calls.changed)
    runTimers(world)
    test.assertEqual(1, calls.changed, "the timer finds nothing left")

    row.keepBox.scripts.OnMouseWheel(row.keepBox, -1)
    row.keepBox.scripts.OnEditFocusLost(row.keepBox)
    test.assertEqual(6, world.database.characters.aria.storage[200], "losing focus saves")
    test.assertEqual(2, calls.changed, "once, not again for the same text")

    -- Typing and Enter still save at once.
    row.keepBox:SetFocus()
    row.keepBox:SetText("30")
    row.keepBox.scripts.OnEnterPressed(row.keepBox)
    row.keepBox.scripts.OnEditFocusLost(row.keepBox)
    test.assertEqual(30, world.database.characters.aria.storage[200])
end)

test.test("a keep box's pending wheel steps still save to their item after the row is reused or the window closes (#174)", function()
    local world = newWorld()
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 5)
    world.state:AddStorage(300)
    world.state:SetStorageKeep(300, 8)
    openStorage(world)
    local row = storageRows(world)[1]
    local first = row.itemID
    local other = first == 200 and 300 or 200
    local before = world.database.characters.aria.storage[first]
    row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
    row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
    -- Another change redraws the page mid-pause: the box keeps showing the steps.
    world.state:Changed()
    test.assertEqual(tostring(before + 2), row.keepBox:GetText())
    -- The row is reused for the other item, and the window closes.
    world.state:RemoveStorage(first)
    test.assertEqual(other, row.itemID)
    world.state:AddStorage(first)
    world.state:SetStorageKeep(first, before)
    world.window:Hide()
    runTimers(world)
    test.assertEqual(before + 2, world.database.characters.aria.storage[first], "saved to the item that was stepped")
    test.assertEqual(other == 200 and 5 or 8, world.database.characters.aria.storage[other], "the other item is untouched")
end)

test.test("a reused keep box saves the earlier item's pending steps before stepping its new item (#174)", function()
    local world = newWorld()
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 5)
    world.state:AddStorage(300)
    world.state:SetStorageKeep(300, 8)
    openStorage(world)
    local row = storageRows(world)[1]
    local first = row.itemID
    local other = first == 200 and 300 or 200
    local storage = world.database.characters.aria.storage
    local firstBefore, otherBefore = storage[first], storage[other]
    row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
    -- The list re-sorts mid-pause and this row now shows the other item.
    row.itemID = other
    row.keepBox:SetText(tostring(otherBefore))
    row.keepBox.scripts.OnMouseWheel(row.keepBox, 1)
    test.assertEqual(firstBefore + 1, storage[first], "the first item's step is saved, not dropped")
    runTimers(world)
    test.assertEqual(otherBefore + 1, storage[other], "the new item's step saves once the wheel rests")
end)

test.test("rolling the wheel on a list editor's count box saves once (#174)", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1", { carry(200, 5) })
    world.window:EditList(id)
    local box = world.lists.editor.rows[1].countBox
    local calls = countChanges(world)
    local index
    for index = 1, 10 do
        box.scripts.OnMouseWheel(box, 1)
    end
    test.assertEqual("15", box:GetText())
    test.assertEqual(5, world.database.lists[id].items[1].count)
    test.assertEqual(0, calls.changed)
    runTimers(world)
    test.assertEqual(15, world.database.lists[id].items[1].count)
    test.assertEqual(1, calls.changed, "one save for the whole roll")
end)

test.test("rolling the wheel on a Mission Profiles count box saves once (#174)", function()
    local world = newWorld()
    local id = makeList(world, "Healer", "cat1", { carry(200, 5) })
    local trip = world.state:CreateProfile("Trip")
    world.state:SetChecked(trip, id, true)
    world.state:SelectProfile(trip)
    openProfiles(world)
    local row = editorRow(world, "Major Healing Potion", "carry")
    local calls = countChanges(world)
    local index
    for index = 1, 10 do
        row.countBox.scripts.OnMouseWheel(row.countBox, 1)
    end
    test.assertEqual("15", row.countBox:GetText())
    test.assertEqual(0, calls.changed)
    runTimers(world)
    test.assertEqual(15, world.database.lists[id].items[1].count)
    test.assertEqual(1, calls.changed, "one save for the whole roll")
end)

test.test("a list editor's count box passes the wheel to the list while it scrolls (#174)", function()
    local world = newWorld()
    local clock = 100
    world.environment.GetTime = function()
        return clock
    end
    local id = makeList(world, "Healer", "cat1", { carry(200, 5) })
    world.window:EditList(id)
    local editor = world.lists.editor
    local box = editor.rows[1].countBox
    editor.scroll.scripts.OnMouseWheel(editor.scroll, -1)
    box.scripts.OnMouseWheel(box, 1)
    test.assertEqual(5, world.database.lists[id].items[1].count, "mid-scroll: no step")
    clock = clock + addon.Theme.SCROLL_LATCH_SECONDS + 0.1
    box.scripts.OnMouseWheel(box, 1)
    runTimers(world)
    test.assertEqual(6, world.database.lists[id].items[1].count, "at rest: the wheel steps the count")
end)

test.test("Set storage amount on a Kit check row opens Manage Storage on that item, ready to type", function()
    local world = newWorld()
    makeList(world, "Healer", "cat1", { carry(200, 5) }, true)
    local index
    for index = 1, 30 do
        world.state:AddStorage(1000 + index)
    end
    world.window:Show()

    click(kitRow(world, "Major Healing Potion"), "RightButton")
    chooseRowMenu(world, "Set storage amount")

    test.assertEqual("storage", world.window.model.page)
    test.assertEqual(1, world.database.characters.aria.storage[200], "added when it wasn't stored yet")
    local row
    for index = 1, #world.storage.rows do
        if world.storage.rows[index]:IsShown() and world.storage.rows[index].itemID == 200 then
            row = world.storage.rows[index]
        end
    end
    test.assertTrue(row ~= nil)
    test.assertTrue(row.keepBox:HasFocus(), "the amount box has focus")

    -- Already stored: nothing is added twice, and the box is focused again.
    world.window.model:ShowCompact()
    world.window:Show()
    click(kitRow(world, "Major Healing Potion"), "RightButton")
    chooseRowMenu(world, "Set storage amount")
    test.assertEqual(1, world.database.characters.aria.storage[200])
    test.assertEqual("storage", world.window.model.page)
end)

test.test("the Kit tab has no For Storage section: Squared away shows with storage shortfalls and an unseen bank (#178)", function()
    local world = newWorld()
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 10)
    world.state:SetSource(200, "vendor")
    world.window:Show()
    test.assertTrue(world.kitCheck.squaredAway, "an unseen bank does not block Squared away")
    test.assertContains(texts(world), "SQUARED AWAY")
    test.assertFalse(string.find(texts(world), "FOR STORAGE", 1, true) ~= nil)
    test.assertFalse(string.find(texts(world), "Open your bank once", 1, true) ~= nil, "the notice moved to the Storage tab")

    world.database.characters.aria.bank = { seenAt = 1, counts = { [200] = 4 } }
    world.state:Changed()
    test.assertTrue(world.kitCheck.squaredAway, "a short bank does not block it")
    test.assertFalse(string.find(texts(world), "FOR STORAGE", 1, true) ~= nil)

    world.kitCheck:SelectTab("storage")
    test.assertContains(texts(world), "Major Healing Potion")
    test.assertContains(texts(world), "/ 10")
    world.kitCheck:SelectTab("kit")

    world.state:SetAction(200, "vendor")
    world.database.characters.aria.bank = { seenAt = 1, counts = { [200] = 25 } }
    world.state:Changed()
    test.assertTrue(world.kitCheck.squaredAway, "bank overage does not block it")
end)

test.test("the Storage tab count and the Storage tab's town jobs; the Kit tab's rows stay Kit only (#178)", function()
    local world = newWorld()
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 10)
    world.database.characters.aria.bank = { seenAt = 1, counts = { [200] = 4 } }
    world.window:Show()
    world.state:Changed()
    local badge = world.kitCheck.supplySwitch.storageBadge
    test.assertEqual("0", badge.count.text, "no source: not a town job, not counted")
    world.state:SetSource(200, "gather")
    test.assertEqual("0", badge.count.text, "Gather: not a town job")
    world.state:SetSource(200, "ah")
    test.assertEqual("1", badge.count.text)
    test.assertFalse(string.find(texts(world), "FOR STORAGE", 1, true) ~= nil)
end)

test.test("the Storage tab lists every stored item with bank count, state and source", function()
    local world = newWorld()
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 10)
    world.state:AddStorage(100)
    world.state:SetStorageKeep(100, 5)
    world.state:AddStorage(300)
    world.state:SetStorageKeep(300, 2)
    world.state:SetSource(100, "vendor")
    world.state:SetAction(100, "vendor")
    world.window:Show()
    world.kitCheck:SelectTab("storage")
    test.assertContains(texts(world), "Open your bank once so EDC can count it.")

    world.database.characters.aria.bank = { seenAt = 1, counts = { [200] = 4, [100] = 5, [300] = 6 } }
    world.state:Changed()
    local rows = world.kitCheck.storageTabModel
    test.assertEqual(3, #rows)
    local byItem = {}
    for _, row in ipairs(rows) do
        byItem[row.itemID] = row
    end
    test.assertEqual("short", byItem[200].state)
    test.assertEqual("full", byItem[100].state)
    test.assertEqual("over", byItem[300].state)
    test.assertTrue(byItem[200].noSource, "short with no source")
    test.assertFalse(byItem[100].noSource)
    test.assertEqual("Source: Vendor\nDisposition: Sell", byItem[100].line, "Source and Disposition on separate lines (#169)")
    test.assertEqual("No source set", byItem[200].line)
    for _, row in ipairs(world.kitCheck.storageTabRows) do
        if row.itemID == 100 then
            test.assertEqual("Source: Vendor\nDisposition: Sell", row.source.text)
            test.assertTrue(row:GetHeight() > addon.KitCheck.ROW_HEIGHT, "the card grows for the second line")
        elseif row.itemID == 200 then
            test.assertEqual(addon.KitCheck.ROW_HEIGHT, row:GetHeight())
        end
    end

    local shown
    for _, row in ipairs(world.kitCheck.storageTabRows) do
        if row.itemID == 200 then
            shown = row
        end
    end
    test.assertTrue(shown.warning:IsShown(), "the no-source warning shows")
    test.assertEqual("No source set. Choose where this comes from.", shown.warning.lines[1])
    test.assertContains(shown.count.text, "4")
    test.assertContains(shown.count.text, "10")
    for _, row in ipairs(world.kitCheck.storageTabRows) do
        if row.itemID == 100 then
            test.assertFalse(row.warning:IsShown())
        end
    end

    click(shown, "RightButton")
    local labels = rowMenuLabels(world)
    test.assertContains(labels, "Set Source Location ›")
    test.assertContains(labels, "Set Disposition ›")
    test.assertContains(labels, "Set storage amount")
    chooseRowMenu(world, "Set Source Location ›")
    chooseRowMenu(world, "Vendor")
    test.assertEqual("vendor", world.database.characters.aria.sources[200].kind)
    test.assertFalse(world.kitCheck.storageTabModel[1].noSource)
end)

test.test("bank overage shows on the Storage tab as a Take only when the disposition sends it elsewhere (#178)", function()
    local world = newWorld()
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 10)
    world.database.characters.aria.bank = { seenAt = 1, counts = { [200] = 25 } }
    world.window:Show()
    world.kitCheck:SelectTab("storage")
    world.state:Changed()
    test.assertFalse(string.find(texts(world), "over storage", 1, true) ~= nil, "Bank disposition: stays in the bank")
    world.state:SetAction(200, "vendor")
    test.assertContains(texts(world), "Take 15 from bank · over storage")
    world.kitCheck:SelectTab("kit")
    test.assertFalse(string.find(texts(world), "over storage", 1, true) ~= nil, "not on the Kit tab")
end)

test.test("the Kit check's Leave behind row shows what is stashed beside what goes on, and a stash alone still shows", function()
    local world = newWorld()
    makeList(world, "Healer", "cat1", { carry(200, 5) }, true)
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 20)
    world.state:SetAction(200, "vendor")
    world.database.characters.aria.bank = { seenAt = 1, counts = { [200] = 15 } }
    world.state:SetCounts({ [200] = 40 })
    world.window:Show()
    local shown = texts(world)
    test.assertContains(shown, "LEAVE BEHIND · 1")
    test.assertContains(kitRow(world, "Major Healing Potion").count.text, "Stash 5 · Sell 30")

    world.database.characters.aria.bank = { seenAt = 1, counts = { [200] = 0 } }
    world.state:SetCounts({ [200] = 25 })
    shown = texts(world)
    test.assertContains(shown, "LEAVE BEHIND · 1", "the bank wants all of the surplus: the row stays")
    test.assertContains(kitRow(world, "Major Healing Potion").count.text, "Stash 20")
    test.assertFalse(string.find(kitRow(world, "Major Healing Potion").count.text, "Sell", 1, true) ~= nil)
    test.assertFalse(string.find(shown, "SQUARED AWAY", 1, true) ~= nil)
end)

test.test("a stored item on no carry list can have its disposition set from its Leave behind row", function()
    local world = newWorld()
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 10)
    world.database.characters.aria.bank = { seenAt = 1, counts = { [200] = 10 } }
    world.state:SetCounts({ [200] = 5 })
    world.window:Show()
    test.assertContains(texts(world), "LEAVE BEHIND · 1")

    click(kitRow(world, "Major Healing Potion"), "RightButton")
    test.assertContains(rowMenuLabels(world), "Set Disposition ›")
    chooseRowMenu(world, "Set Disposition ›")
    chooseRowMenu(world, "Vendor")
    test.assertEqual("vendor", world.database.characters.aria.actions[200].kind)
end)

test.test("a keep amount typed while the rows re-sort saves to the item whose box was focused", function()
    local world = newWorld()
    openStorage(world)
    world.state:AddStorage(200)
    world.state:AddStorage(100)
    local row = storageRows(world)[1]
    test.assertEqual(200, row.itemID, "Major Healing Potion sorts first")
    row.keepBox:SetFocus()
    row.keepBox:SetText("7")
    world.state:AddStorage(300)
    test.assertEqual(300, storageRows(world)[1].itemID, "Elixir of the Mongoose now sorts first")
    row.keepBox:ClearFocus()
    test.assertEqual(7, world.database.characters.aria.storage[200])
    test.assertEqual(1, world.database.characters.aria.storage[300], "the item now in that row is untouched")
end)

-- #171: a Craft into whose other reagents the bags and bank can't cover shows
-- the red "Need N more X to craft" on the Kit check row, next to the
-- storage alert. Major Healing Potion (200) crafts Morning Glory Dew (100)
-- with 2 x 200 and 1 x Elixir of the Mongoose (300) each.
test.test("a Craft into short of another reagent says in red what it needs on the Kit check row (#171)", function()
    local world = newWorld({ { itemID = 200, mode = "limit", count = 0, allowExtras = false, anyRank = false } })
    local aria = world.database.characters.aria
    addon.RecipeBook.Record(aria.recipes, { key = "185", name = "Cooking", recipes = {
        { itemID = 100, recipeID = 1, minYield = 1,
            reagents = { { itemIDs = { 200 }, count = 2 }, { itemIDs = { 300 }, count = 1 } } },
    } }, 1)
    world.state:SetAction(200, "craft", nil, nil, 1)
    world.state:AddStorage(200)
    world.state:SetStorageKeep(200, 4)
    -- 5 over, bank 4 of 4: 3 crafts, 3 Elixirs; bags 1, bank 0: 2 short.
    addon.BankSnapshot.Record(aria.bank, { [200] = 4 }, 1000)
    world.state:SetCounts({ [200] = 5, [300] = 1 })
    world.window:Show()

    local row = kitRow(world, "Major Healing Potion")
    local red = addon.Theme.ColorCode("over") .. "Need 2 more Elixir of the Mongoose to craft|r"
    test.assertContains(row.source.text, red)
    test.assertEqual(addon.KitCheck.STORAGE_SOURCE_ROOM, row.source.width, "the long line is bounded, not run under the count (PR #164)")
    test.assertEqual(addon.RowRoutes.CRAFT_UNCOVERED, routeText(world, "Major Healing Potion"))
    test.assertTrue(row.warning:IsShown())
end)

test.test("a menu row rebound under the pointer hides the tooltip of its old clipped label (PR #164)", function()
    local world = newWorld()
    local tooltip = {}
    function tooltip:SetOwner() end
    function tooltip:SetText(text) self.title = text end
    function tooltip:Show() self.shown = true end
    function tooltip:Hide() self.shown = false end
    world.environment.GameTooltip = tooltip
    local id = makeList(world, "Healer", "cat1", { { itemID = 300, mode = "limit", count = 0 } })
    local editor = editList(world, id)
    local item = addon.BaseEditor.NewMenuItem(editor, editor.frame)
    item.fullText = "A very long recipe label that was clipped"
    item.scripts.OnEnter(item)
    test.assertTrue(tooltip.shown, "the clipped label's tooltip is up")

    -- A filter puts a short label in the same row, which clears fullText.
    addon.BaseEditor.SetMenuItem(item, { "Short", function() end })
    test.assertFalse(tooltip.shown, "the old tooltip is gone")
    item.scripts.OnLeave(item)
    test.assertFalse(tooltip.shown)
end)
