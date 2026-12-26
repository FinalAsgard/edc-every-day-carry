local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")
local Support = require("tests.requests_support")

local addon = test.newAddon(
    "Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua",
    "Core/SettingsModel.lua", "Core/Requirement.lua", "Core/ListEditing.lua", "Core/EditableList.lua",
    "Core/CarrySummary.lua", "Core/Library.lua", "Core/ActiveRequirements.lua", "Core/CarryState.lua",
    "Core/BankSnapshot.lua", "Core/CharacterSnapshot.lua", "Core/SupplyPlan.lua", "Core/SupplyGroups.lua",
    "Adapters/Theme.lua", "Adapters/ItemInfo.lua", "Adapters/ItemTooltip.lua", "Adapters/ListsMenu.lua", "Adapters/KitCheck.lua"
)
local SupplyPlan = addon.SupplyPlan
local DAY = 86400

-- A row, and the source its character picks for the item (moved onto the
-- record by `routed`: sources belong to the character, not the row).
local function carry(itemID, count, source, sourceKey)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = false, anyRank = false,
        pick = source ~= nil and { source, sourceKey } or nil }
end

local function routed(record)
    local index
    for index = 1, #record.characterList do
        local entry = record.characterList[index]
        if entry.pick ~= nil then
            addon.CharacterRoutes.SetSource(record, entry.itemID, entry.pick[1], entry.pick[2])
            entry.pick = nil
        end
    end
    return record
end

-- A saved character with bags (and optionally bank) seen at `seenAt`.
local function alt(key, name, list, bags, bank, seenAt)
    local record = addon.Persistence.NewCharacter(name)
    record.characterList = list
    routed(record)
    if seenAt ~= nil then
        record.bags = { seenAt = seenAt, counts = bags or {} }
    end
    if bank ~= nil then
        record.bank = { seenAt = seenAt, counts = bank }
    end
    return { key = key, name = name, record = record }
end

-- The requests the alts saved for "me": each alt that has been seen logs in
-- and saves what it needs from the others (an alt never seen has asked
-- nothing).
local function requestsOf(characters)
    local database = addon.Persistence.NewDatabase()
    database.characters.me = addon.Persistence.NewCharacter("Me")
    local index
    for index = 1, #characters do
        database.characters[characters[index].key] = characters[index].record
    end
    for index = 1, #characters do
        local record = characters[index].record
        if characters[index].key ~= "me" and type(record.bags) == "table" and record.bags.seenAt ~= nil then
            Support.LogIn(addon, database, characters[index].key)
        end
    end
    local library = addon.Library.Create(database)
    local saved = library:Characters()
    for index = 1, #saved do
        saved[index].record = library:Character(saved[index].key)
    end
    return addon.SupplyRequests.AddressedTo(saved, "me")
end

local function build(characters, own)
    own = own or {}
    return SupplyPlan.Build({
        currentKey = "me",
        requests = requestsOf(characters),
        ownNeed = function(itemID)
            return own.need and own.need[itemID] or 0
        end,
        ownStock = function(itemID)
            return own.bank and own.bank[itemID] or 0, own.bags and own.bags[itemID] or 0
        end,
        nameOf = function(itemID)
            return itemID == 1 and "Root Tea" or ("Item " .. itemID)
        end,
        now = 10 * DAY,
    })
end

test.test("a request is the alt's shortfall less its own bank; spare less your own kit decides Craft", function()
    local rows = build({
        alt("druid", "Druid", { carry(1, 10, "craft", "me") }, { [1] = 2 }, { [1] = 4 }, 10 * DAY - 60),
        alt("paladin", "Paladin", { carry(1, 3, "craft", "me") }, {}, nil, 8 * DAY),
        alt("rogue", "Rogue", { carry(1, 5, "craft", "someoneelse") }, {}, nil, 10 * DAY),
        alt("mage", "Mage", { carry(1, 5) }, {}, nil, 10 * DAY),
    }, { need = { [1] = 2 }, bank = { [1] = 3 }, bags = { [1] = 2 } })
    test.assertEqual(1, #rows)
    local row = rows[1]
    test.assertEqual(7, row.need, "Druid 10 − 2 bags − 4 bank = 4, Paladin 3; other crafters' and unsourced rows don't count")
    test.assertEqual(5, row.have)
    test.assertEqual(3, row.spare, "3 bank + 2 bags − 2 your own kit needs")
    test.assertEqual(4, row.craft)
    test.assertEqual("Root Tea: asked for 7 · you have 5 (3 bank, 2 bags) · Craft 4", SupplyPlan.Line(row))
    test.assertEqual("Druid asked for 4", SupplyPlan.AltText(row.alts[1], 10 * DAY))
    test.assertTrue(row.alts[2].stale, "seen two days ago")
    test.assertEqual("Paladin asked for 3 (Asked 2 days ago)", SupplyPlan.AltText(row.alts[2], 10 * DAY))
end)

test.test("an alt that has asked nothing adds nothing, and neither does the character playing", function()
    local rows = build({
        alt("druid", "Druid", { carry(1, 10, "craft", "me") }, nil, nil, nil),
        alt("me", "Me", { carry(1, 10, "craft", "me") }, {}, nil, 10 * DAY),
    })
    test.assertEqual(0, #rows, "an empty plan")
end)

test.test("with enough spare there's nothing to craft, and the line leaves Craft out", function()
    local rows = build({ alt("druid", "Druid", { carry(1, 4, "craft", "me") }, {}, nil, 10 * DAY) },
        { bank = { [1] = 20 } })
    test.assertEqual(0, rows[1].craft)
    test.assertEqual("Root Tea: asked for 4 · you have 20 (20 bank, 0 bags)", SupplyPlan.Line(rows[1]))
end)

-- A database with the crafter (aria, playing) and a druid alt.
local function supplyWorld(druidBags)
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.druid = addon.Persistence.NewCharacter("Druid")
    database.characters.druid.characterList = { carry(1, 6, "craft", "aria") }
    routed(database.characters.druid)
    if druidBags ~= nil then
        database.characters.druid.bags = { seenAt = 100, counts = druidBags }
    end
    database.characters.aria.bank = { seenAt = 100, counts = { [1] = 1 } }
    local library = addon.Library.Create(database)
    local state = addon.CarryState.Create({ base = database.characters.aria.characterList, library = library,
        characterKey = "aria", characterName = "Aria", nameOf = function(itemID)
            return itemID == 1 and "Root Tea" or ("Item " .. itemID)
        end })
    if druidBags ~= nil then
        Support.LogIn(addon, database, "druid")
    end
    return state, database
end

test.test("CarryState:Supply reads the requests the alts saved", function()
    local state = supplyWorld({ [1] = 2 })
    state:SetCounts({ [1] = 1 })
    local rows = state:Supply(200)
    test.assertEqual(1, #rows)
    test.assertEqual(4, rows[1].need)
    test.assertEqual(2, rows[1].craft, "1 bank + 1 bags spare")
    test.assertEqual(0, #(supplyWorld(nil):Supply(200)), "a druid that has asked nothing")
end)

local function kitCheck(state)
    local environment = FakeFrames.install({
        C_Item = {
            GetItemInfo = function(itemID)
                return "Thing " .. itemID, nil, 1, 1, 1, "", "", 20, "", "icon"
            end,
            RequestLoadItemDataByID = function() end,
        },
    })
    local view = addon.KitCheck.Create({ environment = environment, state = state,
        itemInfo = addon.ItemInfo.Create(environment), now = function()
            return 200
        end })
    view:Build(environment.CreateFrame("Frame"))
    return view
end

test.test("the Kit | Supply switch is always shown, with a gray count badge", function()
    local state = supplyWorld({})
    local view = kitCheck(state)
    test.assertTrue(view.supplySwitch:IsShown())
    test.assertEqual("1", view.supplySwitch.badge.count.text)
    test.assertEqual(table.concat({ addon.Theme.Color("label") }, ","),
        table.concat(view.supplySwitch.badge.count.color or {}, ","), "gray, never red")

    local supply = view.supplySwitch.buttons.supply
    supply.scripts.OnClick(supply, "LeftButton")
    test.assertTrue(view.supply:IsShown())
    test.assertFalse(view.need:IsShown())
    test.assertEqual("Bank", view.supplyGroups[1].label)
    test.assertEqual("Craft", view.supplyGroups[2].label)
    test.assertEqual("Thing 1", view.supplyRows[2].name.text, "icon and name like a Kit row")
    test.assertEqual("icon", view.supplyRows[2].icon.texture)
    test.assertEqual("5", view.supplyRows[2].count.text)
    test.assertEqual("for Druid · Open the profession window that crafts this item", view.supplyRows[2].detail.text)

    local other = kitCheck((supplyWorld(nil)))
    test.assertTrue(other.supplySwitch:IsShown(), "the Supply tab is always shown")
    test.assertEqual("kit", other.tab)
    local tab = other.supplySwitch.buttons.supply
    tab.scripts.OnClick(tab, "LeftButton")
    test.assertEqual(addon.KitCheck.SUPPLY_EMPTY_TEXT, other.supplyHeadings[1].text, "and says so when empty")
end)

test.test("send amounts come from the bags, keep your own kit's need, and go to alts by name", function()
    local rows = build({
        alt("druid", "Druid", { carry(1, 10, "craft", "me") }, {}, nil, 10 * DAY),
        alt("paladin", "Paladin", { carry(1, 3, "craft", "me") }, {}, nil, 10 * DAY),
        alt("bard", "Bard", { carry(2, 2, "craft", "me") }, {}, nil, 10 * DAY),
    }, { need = { [1] = 2 }, bank = { [1] = 50 }, bags = { [1] = 14 } })
    local sends = SupplyPlan.Sends(rows)
    local text = {}
    local index
    for index = 1, #sends do
        local items = {}
        local item
        for item = 1, #sends[index].items do
            table.insert(items, sends[index].items[item].itemID .. "×" .. sends[index].items[item].count)
        end
        table.insert(text, sends[index].name .. " " .. table.concat(items, ","))
    end
    test.assertEqual("Druid 1×10 · Paladin 1×2", table.concat(text, " · "),
        "12 spare in the bags (14 − 2 own); the bank can't be mailed; nothing of item 2 to send")
end)

test.test("worn gear isn't bag stock: it covers your own need, and only the bags are mailed", function()
    local rows = SupplyPlan.Build({
        currentKey = "me",
        requests = requestsOf({ alt("druid", "Druid", { carry(1, 1, "craft", "me") }, {}, nil, 10 * DAY) }),
        ownNeed = function()
            return 1
        end,
        ownStock = function()
            return 0, 1, 1
        end,
        now = 10 * DAY,
    })
    test.assertEqual(1, rows[1].bags, "the worn one isn't counted as bags")
    test.assertEqual(0, rows[1].reserve, "the worn one covers your own need")
    test.assertEqual(1, SupplyPlan.Sends(rows)[1].items[1].count)
    local none = SupplyPlan.Sends({ { itemID = 1, bags = 0, reserve = 0,
        alts = { { key = "druid", name = "Druid", need = 1 } } } })
    test.assertEqual(0, #none, "nothing in the bags: nothing to send, so no mailbox job")
    local promised = SupplyPlan.Sends(rows, { [1] = 1 })
    test.assertEqual(0, #promised, "a Mail extra already promises it")
end)

test.test("the Kit | Supply switch has its own row, and a long Supply list scrolls", function()
    local state, database = supplyWorld({})
    local list = database.characters.druid.characterList
    local index
    for index = 2, 30 do
        table.insert(list, carry(index, 1, "craft", "aria"))
    end
    routed(database.characters.druid)
    Support.LogIn(addon, database, "druid")
    local view = kitCheck(state)
    test.assertEqual(addon.KitCheck.SUPPLY_SWITCH_ROW, view.switchHeight)
    test.assertEqual(addon.KitCheck.CHIPS_HEIGHT + addon.KitCheck.SUPPLY_SWITCH_ROW, view:HeaderHeight())
    local supply = view.supplySwitch.buttons.supply
    supply.scripts.OnClick(supply, "LeftButton")
    test.assertEqual(addon.KitCheck.MAX_HEIGHT, view.supply.scroll.viewHeight)
    test.assertEqual(2 * addon.KitCheck.GROUP_HEADING + 31 * (addon.KitCheck.ROW_HEIGHT + addon.KitCheck.ROW_GAP),
        view.supply.scroll.contentHeight, "Bank and Craft headings, 31 rows (item 1 is in both)")
    test.assertEqual(addon.KitCheck.MAX_HEIGHT, view.contentHeight, "only the viewport counts")
end)

test.test("From alts need what they lack from this character, with no Craft count or reagents", function()
    local rows = build({
        alt("druid", "Druid", { carry(1, 20, "from", "me") }, { [1] = 2 }, { [1] = 3 }, 10 * DAY),
        alt("rogue", "Rogue", { carry(1, 5, "from", "someoneelse") }, {}, nil, 10 * DAY),
    }, { bank = { [1] = 36 }, bags = { [1] = 4 } })
    test.assertEqual(1, #rows)
    test.assertEqual(15, rows[1].need, "20 − 2 bags − 3 bank")
    test.assertEqual("from", rows[1].kind)
    test.assertEqual("from", rows[1].alts[1].kind)
    test.assertEqual(0, rows[1].craft)
    test.assertEqual("Root Tea: asked for 15 · you have 40 (36 bank, 4 bags)", SupplyPlan.Line(rows[1]))
end)

test.test("From and Craft alts share a row; only the Craft part can be crafted", function()
    local rows = build({
        alt("druid", "Druid", { carry(1, 10, "from", "me") }, {}, nil, 10 * DAY),
        alt("paladin", "Paladin", { carry(1, 6, "craft", "me") }, {}, nil, 10 * DAY),
    }, { bank = { [1] = 12 } })
    test.assertEqual("mixed", rows[1].kind)
    test.assertEqual(16, rows[1].need)
    test.assertEqual(4, rows[1].craft, "12 spare covers the From part first, Craft is the rest")
    local short = build({
        alt("druid", "Druid", { carry(1, 10, "from", "me") }, {}, nil, 10 * DAY),
        alt("paladin", "Paladin", { carry(1, 6, "craft", "me") }, {}, nil, 10 * DAY),
    }, { bank = { [1] = 2 } })
    test.assertEqual(6, short[1].craft, "never more than the Craft alts' own part")
end)

test.test("Sends covers From alts, from the bags", function()
    local rows = build({
        alt("druid", "Druid", { carry(1, 10, "from", "me") }, {}, nil, 10 * DAY),
    }, { bank = { [1] = 50 }, bags = { [1] = 6 } })
    local sends = SupplyPlan.Sends(rows)
    test.assertEqual("druid", sends[1].recipient)
    test.assertEqual(6, sends[1].items[1].count)
end)

test.test("Withdrawals: what the sends need beyond the bags, less your own kit, capped by the bank", function()
    local function rowsFor(own, need)
        return build({ alt("druid", "Druid", { carry(1, need, "from", "me") }, {}, nil, 10 * DAY) }, own)
    end
    local function count(rows)
        local list = SupplyPlan.Withdrawals(rows)
        return list[1] ~= nil and list[1].count or 0
    end
    test.assertEqual(14, count(rowsFor({ bank = { [1] = 40 }, bags = { [1] = 6 } }, 20)), "20 needed, 6 in the bags")
    test.assertEqual(0, count(rowsFor({ bank = { [1] = 40 }, bags = { [1] = 30 } }, 20)), "the bags already cover it")
    test.assertEqual(10, count(rowsFor({ bank = { [1] = 10 }, bags = { [1] = 0 } }, 20)), "capped by the bank")
    test.assertEqual(20, count(rowsFor({ bank = { [1] = 40 }, bags = { [1] = 5 }, need = { [1] = 5 } }, 20)),
        "your own 5 stay in the bags, so none of them is free to send")
    test.assertEqual(0, count({}), "no rows")
end)

test.test("a From source resolves on the state, is never a buying job, and shows its age", function()
    local state, database = supplyWorld({ [1] = 2 })
    database.characters.druid.displayName = "Druid"
    local ok = state:SetSource(1, "from", "druid", "Druid")
    test.assertTrue(ok)
    test.assertEqual("from", state:Routes(1).source)
    test.assertEqual("Druid", state:Routes(1).sourceName)
    test.assertEqual(nil, state:SetSource(1, "from", "aria", "Aria"), "can't point a character at itself")
    table.insert(database.characters.aria.characterList, carry(1, 5))
    state:SetCounts({})
    local jobs = state:Jobs()
    local found = false
    local index
    for index = 1, #jobs.stillNeed do
        if jobs.stillNeed[index].itemID == 1 then
            found = true
            test.assertEqual("from", jobs.stillNeed[index].source, "From is never bought")
        end
    end
    test.assertTrue(found, "Root Tea is a shortfall, so its job exists")
    test.assertEqual("Seen just now", state:SourceAge("druid", 100))
    test.assertEqual("not seen yet", state:SourceAge("nobody", 100))
end)

local function groupSummary(groups)
    local text = {}
    local index
    for index = 1, #groups do
        local items = {}
        local item
        for item = 1, #groups[index].rows do
            local row = groups[index].rows[item]
            table.insert(items, row.itemID .. "×" .. row.count .. " (" .. row.forWhom .. ")")
        end
        table.insert(text, groups[index].label .. ": " .. table.concat(items, ", "))
    end
    return table.concat(text, " | ")
end

test.test("Supply groups: bank withdrawals, mail by recipient, crafts, each with who it is for", function()
    local rows = build({
        alt("druid", "Druid", { carry(1, 10, "from", "me"), carry(2, 4, "craft", "me") }, {}, nil, 10 * DAY),
        alt("paladin", "Paladin", { carry(1, 3, "from", "me") }, {}, nil, 10 * DAY),
    }, { need = {}, bank = { [1] = 20, [2] = 0 }, bags = { [1] = 5, [2] = 0 } })
    test.assertEqual("Bank: 1×8 (Druid, Paladin) | Mail to Druid: 1×5 (Druid) | Craft: 2×4 (Druid)",
        groupSummary(addon.SupplyGroups.Build(rows)),
        "13 needed: 5 in bags to mail now (Druid first), the other 8 to take from the bank; item 2 is crafted")
end)

test.test("Supply groups: an item moves from Bank to Mailbox once it is in the bags, and drops when covered", function()
    local function groups(bank, bags, druidHas)
        local rows = build({ alt("druid", "Druid", { carry(1, 6, "from", "me") }, druidHas, nil, 10 * DAY) },
            { need = {}, bank = { [1] = bank }, bags = { [1] = bags } })
        return groupSummary(addon.SupplyGroups.Build(rows))
    end
    test.assertEqual("Bank: 1×6 (Druid)", groups(10, 0, {}))
    test.assertEqual("Mail to Druid: 1×6 (Druid)", groups(4, 6, {}), "taken out: now in the bags")
    test.assertEqual("", groups(4, 6, { [1] = 6 }), "the druid already has it: the row drops")
    test.assertEqual(0, #addon.SupplyGroups.Build({}))
end)

test.test("Supply groups: bag items promised to a Mail extra stay out of the Mailbox group", function()
    local rows = build({ alt("druid", "Druid", { carry(1, 6, "from", "me") }, {}, nil, 10 * DAY) },
        { need = {}, bank = { [1] = 0 }, bags = { [1] = 6 } })
    test.assertEqual("Mail to Druid: 1×2 (Druid)", groupSummary(addon.SupplyGroups.Build(rows, { [1] = 4 })),
        "4 of the 6 in the bags are already promised to a Mail extra")
end)

-- The Craft N button on the Supply tab's Craft rows.
local function supplyWithCrafter(crafter)
    local state = supplyWorld({})
    local environment = FakeFrames.install({
        C_Item = {
            GetItemInfo = function(itemID)
                return "Thing " .. itemID, nil, 1, 1, 1, "", "", 20, "", "icon"
            end,
            RequestLoadItemDataByID = function() end,
        },
    })
    local view = addon.KitCheck.Create({ environment = environment, state = state, crafter = crafter,
        itemInfo = addon.ItemInfo.Create(environment), now = function()
            return 200
        end })
    view:Build(environment.CreateFrame("Frame"))
    local supply = view.supplySwitch.buttons.supply
    supply.scripts.OnClick(supply, "LeftButton")
    return view
end

test.test("Supply Craft rows have no per-row button; the errand bar shows one red Craft button", function()
    local crafted = {}
    local crafter = {
        OfferForItems = function(_, itemID, items)
            return { text = "Craft 5", count = 5 }, 5
        end,
        Craft = function(_, itemID, wanted)
            table.insert(crafted, { itemID, wanted })
        end,
    }
    local view = supplyWithCrafter(crafter)
    test.assertEqual(nil, view.supplyRows[2].craft, "no row button")
    local button = view.errandButtons[1]
    test.assertTrue(button:IsShown())
    test.assertTrue(button.primary, "red like the other errands")
    test.assertEqual("Craft 5 Thing 1", button.label.text)
    -- The same on the Kit tab.
    local kit = view.switchButtons ~= nil and view.switchButtons.kit or view.supplySwitch.buttons.kit
    kit.scripts.OnClick(kit, "LeftButton")
    test.assertTrue(view.errandButtons[1]:IsShown(), "shown on either tab")
    button.scripts.OnClick(button)
    test.assertEqual(1, #crafted)
    test.assertEqual(1, crafted[1][1])
    test.assertEqual(5, crafted[1][2])
end)

test.test("the Craft button is hidden when the crafter offers nothing, and without a crafter", function()
    local view = supplyWithCrafter({ OfferForItems = function() return nil end, Craft = function() end })
    test.assertFalse(view.errandButtons[1] ~= nil and view.errandButtons[1]:IsShown())
    view = supplyWithCrafter(nil)
    test.assertFalse(view.errandButtons[1] ~= nil and view.errandButtons[1]:IsShown())
end)

test.test("the Craft button moves to the next item as each one finishes, then goes", function()
    local left = { [1] = 2, [2] = 3 }
    local crafter = {
        OfferForItems = function(_, itemID)
            return left[itemID] > 0 and { text = "x", count = left[itemID] } or nil, left[itemID]
        end,
        Craft = function() end,
    }
    local view = supplyWithCrafter(crafter)
    local build = addon.SupplyGroups.Build
    addon.SupplyGroups.Build = function()
        return { { kind = "bank", label = "Bank", rows = { { itemID = 9, name = "Nine", count = 1, forWhom = "" } } },
            { kind = "craft", label = "Craft", rows = { { itemID = 1, name = "One", count = 2, forWhom = "", eligible = true }, { itemID = 2, name = "Two", count = 3, forWhom = "", eligible = true } } } }
    end
    local ok, err = pcall(function()
        view:Refresh()
        test.assertEqual("Craft 2 Thing 1", view.errandButtons[1].label.text, "list order")
        left[1] = 0
        view:Refresh()
        test.assertEqual("Craft 3 Thing 2", view.errandButtons[1].label.text, "the next item")
        left[2] = 0
        view:Refresh()
        test.assertFalse(view.errandButtons[1]:IsShown(), "nothing left")
    end)
    addon.SupplyGroups.Build = build
    test.assertTrue(ok, tostring(err))
end)

test.test("the Craft button offers an intermediate craft before the item that uses it", function()
    local asked = {}
    local crafter = {
        Offer = function(_, itemID, wanted)
            table.insert(asked, { itemID, wanted })
            return { count = wanted }
        end,
        OfferForItems = function()
            return nil
        end,
        Craft = function() end,
    }
    local view = supplyWithCrafter(crafter)
    view.supplyPlan = {}
    view.summary = { stillNeed = {
        { itemID = 100, name = "Mystic", need = 3, have = 0,
            craft = { status = "known", crafts = 3, ownCrafts = 3, depth = 0 } },
        { itemID = 110, name = "Kit", need = 3, have = 1,
            craft = { status = "known", crafts = 2, ownCrafts = 2, depth = 1 } },
        { itemID = 120, name = "Leather", need = 10, have = 0 },
    } }
    local spec = view:CraftSpec()
    test.assertEqual("Craft 2 Thing 110", spec.label, "deepest first")
    test.assertEqual(110, asked[1][1])
    crafter.Offer = function(_, itemID, wanted)
        return itemID == 100 and { count = wanted } or nil
    end
    test.assertEqual("Craft 3 Thing 100", view:CraftSpec().label, "then the item that uses it")
end)

test.test("Supply groups: sends credit the open letter, so leftovers go to the next alt", function()
    local rows = build({
        alt("druid", "Druid", { carry(1, 6, "from", "me") }, {}, nil, 10 * DAY),
        alt("paladin", "Paladin", { carry(1, 4, "from", "me") }, {}, nil, 10 * DAY),
    }, { need = {}, bank = { [1] = 0 }, bags = { [1] = 6 } })
    test.assertEqual("Mail to Druid: 1×6 (Druid)", groupSummary(addon.SupplyGroups.Build(rows)))
    local credited = {}
    local index
    for index = 1, #rows do
        credited[index] = {}
        local key, value
        for key, value in pairs(rows[index]) do
            credited[index][key] = value
        end
        credited[index].alts = { { key = "druid", name = "Druid", need = 0 }, rows[index].alts[2] }
    end
    test.assertEqual("Mail to Paladin: 1×4 (Paladin)", groupSummary(addon.SupplyGroups.Build(rows, nil, credited)),
        "the letter already holds Druid's 6: the bags go to Paladin")
end)

-- Rows with every alt's need lowered by `credit` (as Errands:CreditLetter does).
local function creditRows(rows, credit)
    local credited = {}
    local index
    for index = 1, #rows do
        local copy = {}
        local key, value
        for key, value in pairs(rows[index]) do
            copy[key] = value
        end
        copy.alts = {}
        local alt
        for _, alt in ipairs(rows[index].alts) do
            table.insert(copy.alts, { key = alt.key, name = alt.name, kind = alt.kind,
                need = math.max(0, alt.need - credit) })
        end
        credited[index] = copy
    end
    return credited
end

test.test("Supply groups: the Craft count leaves out what the open letter holds; the Bank group doesn't", function()
    local rows = build({ alt("druid", "Druid", { carry(2, 6, "craft", "me") }, {}, nil, 10 * DAY) },
        { need = {}, bank = { [2] = 0 }, bags = { [2] = 0 } })
    rows[1].reagents = { { itemID = 9, count = 6 } }
    rows[1].craftsForAlts = true
    test.assertEqual("Craft: 2×6 (Druid)", groupSummary(addon.SupplyGroups.Build(rows)))
    local asked
    local groups = addon.SupplyGroups.Build(rows, nil, creditRows(rows, 4), function(itemID, count)
        asked = { itemID, count }
        return { { itemID = 9, count = count } }
    end)
    test.assertEqual("Craft: 2×2 (Druid)", groupSummary(groups), "4 of the 6 are already in the letter")
    test.assertEqual(2, asked[2], "the reagents follow the lowered count")
    test.assertEqual(2, groups[1].rows[1].reagents[1].count)
    test.assertTrue(groups[1].rows[1].eligible, "the row's craftsForAlts")
    test.assertEqual("", groupSummary(addon.SupplyGroups.Build(rows, nil, creditRows(rows, 6))),
        "the letter holds all six: nothing to craft, and not Waiting")
    rows = build({ alt("druid", "Druid", { carry(1, 6, "from", "me") }, {}, nil, 10 * DAY) },
        { need = {}, bank = { [1] = 10 }, bags = { [1] = 0 } })
    test.assertEqual("Bank: 1×6 (Druid)", groupSummary(addon.SupplyGroups.Build(rows, nil, creditRows(rows, 6))),
        "Bank reads the plain rows")
end)

test.test("the Craft button never offers a Supply row this character doesn't craft for the alts", function()
    local offered = {}
    local crafter = {
        OfferForItems = function(_, itemID)
            table.insert(offered, itemID)
            return { count = 5 }, 5
        end,
        Craft = function() end,
    }
    local view = supplyWithCrafter(crafter)
    local build = addon.SupplyGroups.Build
    addon.SupplyGroups.Build = function()
        return { { kind = "craft", label = "Craft", rows = {
            { itemID = 1, name = "One", count = 2, forWhom = "", eligible = false },
            { itemID = 2, name = "Two", count = 3, forWhom = "", eligible = true } } } }
    end
    local ok, err = pcall(function()
        offered = {}
        test.assertEqual("Craft 5 Thing 2", view:CraftSpec().label, "item 1's source is Vendor, AH or From")
        test.assertEqual("2", table.concat(offered, ","))
    end)
    addon.SupplyGroups.Build = build
    test.assertTrue(ok, tostring(err))
end)

test.test("CarryState:Supply marks whether this character crafts each row for the alts", function()
    local state, database = supplyWorld({})
    test.assertTrue(state:Supply(200)[1].craftsForAlts, "no source of its own: Craft (self) is assumed")
    addon.CharacterRoutes.SetSource(database.characters.aria, 1, "vendor")
    test.assertFalse(state:Supply(200)[1].craftsForAlts, "its own source is Vendor")
end)

test.test("the Craft button offers a derived intermediate with no Still need row before what uses it", function()
    local crafter = {
        Offer = function(_, itemID, wanted)
            return { count = wanted }
        end,
        OfferForItems = function()
            return nil
        end,
        Craft = function() end,
    }
    local view = supplyWithCrafter(crafter)
    view.supplyPlan = {}
    local mystic = { status = "known", crafts = 2, ownCrafts = 0, depth = 0 }
    view.summary = {
        stillNeed = { { itemID = 100, name = "Mystic", need = 2, have = 0, craft = mystic } },
        -- The carried Kits are promised to another alt, so the Kit crafts
        -- with no Still need row.
        crafts = { [100] = mystic, [110] = { status = "known", crafts = 2, ownCrafts = 0, depth = 1 },
            [130] = { status = "known", crafts = 0, depth = 1 } },
    }
    local spec = view:CraftSpec()
    test.assertEqual("Craft 2 Thing 110", spec.label, "the intermediate first")
    test.assertEqual(110, spec.itemID)
end)

test.test("a Craft click plans again and crafts no more than the button showed", function()
    local crafted = {}
    local count = 5
    local crafter = {
        OfferForItems = function()
            return count > 0 and { count = count } or nil, count
        end,
        Craft = function(_, itemID, wanted, limit)
            table.insert(crafted, { itemID, wanted, limit })
        end,
    }
    local view = supplyWithCrafter(crafter)
    local button = view.errandButtons[1]
    test.assertEqual("Craft 5 Thing 1", button.label.text)
    count = 3
    button.scripts.OnClick(button)
    test.assertEqual(1, #crafted)
    test.assertEqual(3, crafted[1][3], "the plan now wants 3: capped there")
    count = 9
    view:Refresh()
    count = 20
    view.errandButtons[1].scripts.OnClick(view.errandButtons[1])
    test.assertEqual(9, crafted[2][3], "never more than the 9 shown")
    count = 0
    view.errandButtons[1].scripts.OnClick(view.errandButtons[1])
    test.assertEqual(2, #crafted, "nothing left: no craft")
end)

test.test("the view credits the open letter through the state's shared letter credit", function()
    local state = supplyWorld({})
    local credited
    local view = kitCheck(state)
    state:SetSupplyCredit(function(rows) credited = rows return rows end)
    view:Refresh()
    test.assertEqual(1, #credited, "the plan rows went through CreditLetter")
end)

test.test("Supply groups: a plan nothing else shows lands in Waiting, and the badge counts displayed items", function()
    local rows = build({ alt("druid", "Druid", { carry(1, 6, "from", "me") }, {}, nil, 10 * DAY) },
        { need = {}, bank = { [1] = 0 }, bags = { [1] = 0 } })
    local groups = addon.SupplyGroups.Build(rows)
    test.assertEqual(1, #groups)
    test.assertEqual("Waiting", groups[1].label)
    test.assertEqual("Root Tea: asked for 6 · you have 0 (0 bank, 0 bags)", groups[1].rows[1].line)
    test.assertEqual(1, addon.SupplyGroups.Count(groups))
    -- An item in both Bank and Mailbox counts once.
    local both = build({ alt("druid", "Druid", { carry(1, 10, "from", "me") }, {}, nil, 10 * DAY) },
        { need = {}, bank = { [1] = 20 }, bags = { [1] = 4 } })
    local bothGroups = addon.SupplyGroups.Build(both)
    test.assertEqual(2, #bothGroups)
    test.assertEqual(1, addon.SupplyGroups.Count(bothGroups))
    test.assertEqual(0, addon.SupplyGroups.Count({}))
end)

test.test("the Supply tab shows Waiting rows with their old text instead of an empty tab", function()
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.druid = addon.Persistence.NewCharacter("Druid")
    database.characters.druid.characterList = { carry(1, 6, "from", "aria") }
    routed(database.characters.druid)
    database.characters.druid.bags = { seenAt = 100, counts = {} }
    Support.LogIn(addon, database, "druid")
    local library = addon.Library.Create(database)
    local state = addon.CarryState.Create({ base = database.characters.aria.characterList, library = library,
        characterKey = "aria", characterName = "Aria", nameOf = function(itemID)
            return "Root Tea"
        end })
    local view = kitCheck(state)
    test.assertTrue(view.supplySwitch:IsShown())
    test.assertEqual("1", view.supplySwitch.badge.count.text)
    local supply = view.supplySwitch.buttons.supply
    supply.scripts.OnClick(supply, "LeftButton")
    test.assertEqual("Waiting", view.supplyGroups[1].label)
    test.assertTrue(view.supplyRows[1]:IsShown())
    test.assertTrue(view.supplyRows[1].detail.text:find("asked for 6", 1, true) ~= nil, view.supplyRows[1].detail.text)
end)

test.test("Supply rows keep a stale alt's age and dim it, on Bank, Mailbox and Craft rows", function()
    local rows = build({
        alt("druid", "Druid", { carry(1, 10, "from", "me"), carry(2, 3, "craft", "me") }, {}, nil, 8 * DAY),
        alt("paladin", "Paladin", { carry(1, 2, "from", "me") }, {}, nil, 10 * DAY),
    }, { need = {}, bank = { [1] = 20, [2] = 0 }, bags = { [1] = 4, [2] = 0 } })
    local groups = addon.SupplyGroups.Build(rows)
    local kinds = {}
    local groupIndex
    for groupIndex = 1, #groups do
        kinds[groups[groupIndex].kind] = groups[groupIndex]
    end
    test.assertTrue(kinds.bank ~= nil and kinds.mailbox ~= nil and kinds.craft ~= nil)
    local druid
    for groupIndex = 1, #groups do
        local entry = groups[groupIndex].rows[1]
        druid = entry.whom[1]
        test.assertEqual("Druid", druid.name)
        test.assertTrue(druid.stale, groups[groupIndex].kind .. " keeps the stale flag")
        test.assertEqual(8 * DAY, druid.seenAt)
    end
    local text = addon.KitCheck.SupplyDetail(kinds.craft.rows[1], nil, 10 * DAY)
    test.assertTrue(text:find("Druid (Asked 2 days ago)", 1, true) ~= nil, text)
    test.assertTrue(text:find(addon.Theme.ColorCode("faint"), 1, true) ~= nil, "dimmed")
    local fresh = addon.KitCheck.SupplyDetail(kinds.bank.rows[1], nil, 10 * DAY)
    test.assertTrue(fresh:find("Paladin", 1, true) ~= nil and fresh:find("Paladin (", 1, true) == nil, fresh)
end)

-- CodeRabbit on PR #126, round on 056573d.
test.test("Supply groups: a From need the open letter fully holds is done, not Waiting", function()
    local rows = build({ alt("druid", "Druid", { carry(1, 6, "from", "me") }, {}, nil, 10 * DAY) },
        { need = {}, bank = { [1] = 0 }, bags = { [1] = 0 } })
    test.assertEqual(0, rows[1].craft, "a From row has no Craft count")
    local groups = addon.SupplyGroups.Build(rows, nil, creditRows(rows, 6))
    test.assertEqual("", groupSummary(groups), "all six are in the letter")
    test.assertEqual(0, addon.SupplyGroups.Count(groups), "and the badge says so")
end)

test.test("the Craft button offers own Kit work before a deeper Supply-only intermediate", function()
    local crafter = {
        Offer = function(_, itemID, wanted)
            return { count = wanted }
        end,
        OfferForItems = function()
            return nil
        end,
        Craft = function() end,
    }
    local view = supplyWithCrafter(crafter)
    view.supplyPlan = {}
    local own = { status = "known", crafts = 3, ownCrafts = 3, depth = 0 }
    view.summary = {
        stillNeed = {
            { itemID = 100, name = "Mystic", need = 3, have = 0, craft = own },
            -- Listed only for the alts' crafts.
            { itemID = 140, name = "Dye", need = 2, have = 0, supplyOnly = true,
                craft = { status = "known", crafts = 2, ownCrafts = 0, depth = 2 } },
        },
        crafts = { [100] = own, [110] = { status = "known", crafts = 2, ownCrafts = 0, depth = 1 } },
    }
    test.assertEqual("Craft 3 Thing 100", view:CraftSpec().label, "own work first")
    crafter.Offer = function(_, itemID, wanted)
        return itemID ~= 100 and { count = wanted } or nil
    end
    test.assertEqual("Craft 2 Thing 140", view:CraftSpec().label, "then Supply-only work, deepest first")
end)

test.test("Supply-only crafts leave the bag stock the credited plan sends to an alt", function()
    local reserved = {}
    local crafter = {
        Offer = function(_, itemID, wanted, held)
            reserved[itemID] = held or false
            return nil
        end,
        OfferForItems = function(_, itemID, items, held)
            reserved[itemID] = held or false
            return nil
        end,
        Craft = function() end,
    }
    local view = supplyWithCrafter(crafter)
    local build = addon.SupplyGroups.Build
    addon.SupplyGroups.Build = function()
        return { { kind = "craft", label = "Craft", rows = {
            { itemID = 2, name = "Two", count = 3, forWhom = "", eligible = true } } } }
    end
    local ok, err = pcall(function()
        -- Another alt needs 3 of item 7 straight from the bags (none banked).
        view.supplyPlan = { { itemID = 7, spare = 3, bank = 0, bags = 3,
            alts = { { key = "paladin", name = "Paladin", need = 3 } } } }
        view.summary = { stillNeed = {
            { itemID = 100, name = "Mystic", need = 1, have = 0,
                craft = { status = "known", crafts = 1, ownCrafts = 1, depth = 0 } } },
            crafts = { [110] = { status = "known", crafts = 2, ownCrafts = 0, depth = 1 } } }
        view:CraftSpec()
        test.assertEqual(3, reserved[2] and reserved[2][7], "the finished Supply craft leaves Paladin's 3")
        test.assertEqual(3, reserved[110] and reserved[110][7], "so does a Supply-only intermediate")
        test.assertEqual(false, reserved[100], "own work comes first and may use them")
    end)
    addon.SupplyGroups.Build = build
    test.assertTrue(ok, tostring(err))
end)

test.test("Supply cards grow to fit a wrapped detail, and the next card starts below", function()
    local state, database = supplyWorld({})
    table.insert(database.characters.druid.characterList, carry(2, 1, "craft", "aria"))
    routed(database.characters.druid)
    Support.LogIn(addon, database, "druid")
    local view = kitCheck(state)
    local supply = view.supplySwitch.buttons.supply
    supply.scripts.OnClick(supply, "LeftButton")
    -- Rows 2 and 3 are both in the Craft group.
    local first = view.supplyRows[2]
    first.name.GetStringHeight = function()
        return 14
    end
    first.detail.GetStringHeight = function()
        return 39
    end
    view:Refresh()
    local tall = 8 + 14 + 3 + 39 + 8
    test.assertEqual(tall, first.height, "three wrapped detail lines fit the card")
    local top = -view.supplyRows[3].points[1][5]
    local firstTop = -first.points[1][5]
    test.assertEqual(firstTop + tall + addon.KitCheck.ROW_GAP, top, "the next card starts below the tall one")
    test.assertEqual(addon.KitCheck.ROW_HEIGHT, view.supplyRows[3].height, "a one-line card keeps the usual height")
end)

test.test("the keep amount for the bank is held back from what Supply offers", function()
    local alts = { alt("druid", "Druid", { carry(1, 10, "craft", "me") }, {}, nil, 10 * DAY) }
    local function rowWith(keep)
        return SupplyPlan.Build({
            currentKey = "me",
            requests = requestsOf(alts),
            ownNeed = function()
                return 2
            end,
            ownStorage = function()
                return keep
            end,
            ownStock = function()
                return 10, 5, 0
            end,
            now = 10 * DAY,
        })[1]
    end
    test.assertEqual(2, rowWith(0).reserve)
    test.assertEqual(0, rowWith(0).keep)
    local held = rowWith(6)
    test.assertEqual(2, held.reserve, "the bags hold back only the own need; the keep amount stays in the bank")
    test.assertEqual(7, held.spare, "3 spare in the bags + 4 the bank holds over keep")
    test.assertEqual(3, SupplyPlan.Sends({ held })[1].items[1].count, "bags 5 less the own need 2")
end)

test.test("Supply never withdraws the kept bank stock: spare bags supply the alts", function()
    local alts = { alt("druid", "Druid", { carry(1, 30, "from", "me") }, {}, nil, 10 * DAY) }
    local function rowFor(bank, bags)
        return SupplyPlan.Build({
            currentKey = "me",
            requests = requestsOf(alts),
            ownNeed = function()
                return 0
            end,
            ownStorage = function()
                return 20
            end,
            ownStock = function()
                return bank, bags, 0
            end,
            now = 10 * DAY,
        })[1]
    end
    local row = rowFor(20, 30)
    test.assertEqual(30, row.spare)
    test.assertEqual(0, #SupplyPlan.Withdrawals({ row }), "the kept 20 stay in the bank")
    test.assertEqual(30, SupplyPlan.Sends({ row })[1].items[1].count, "the bags supply the 30")
    test.assertEqual(30, SupplyPlan.BagsHeld({ row })[1], "the kept bank stock gives the sends nothing")
    row = rowFor(25, 10)
    test.assertEqual(5, SupplyPlan.Withdrawals({ row })[1].count, "only the 5 over keep come out")
end)

test.test("Craft for storage counts crafts, like the Kit's own button, and leaves the reagents the Kit carries", function()
    local state, database = supplyWorld(nil)
    table.insert(database.characters.aria.characterList, carry(5, 3))
    state:AddStorage(1)
    state:SetStorageKeep(1, 10)
    test.assertTrue(state:SetSource(1, "craft", "aria", "Aria"))
    local asked
    local crafter = {
        OfferForItems = function(_, itemID, items, reserved)
            asked = { itemID = itemID, items = items, reserved = reserved }
            return { text = "Craft 2", count = 2 }, 2
        end,
        Craft = function() end,
    }
    local environment = FakeFrames.install({
        C_Item = {
            GetItemInfo = function(itemID)
                return "Thing " .. itemID, nil, 1, 1, 1, "", "", 20, "", "icon"
            end,
            RequestLoadItemDataByID = function() end,
        },
    })
    local view = addon.KitCheck.Create({ environment = environment, state = state, crafter = crafter,
        itemInfo = addon.ItemInfo.Create(environment) })
    view:Build(environment.CreateFrame("Frame"))
    local spec = view:StorageCraftSpec()
    test.assertEqual("Craft 2 Thing 1 for storage", spec.label, "the label counts crafts")
    test.assertEqual(9, asked.items, "keep 10 less the 1 banked")
    test.assertTrue(asked.reserved ~= nil, "the Kit's reagents are reserved")
    test.assertEqual(3, asked.reserved[5], "the Kit carries 3 of item 5")
end)

test.test("Craft for storage leaves out what is already in the mail to the bank", function()
    local state, database = supplyWorld(nil)
    database.characters.thrall = addon.Persistence.NewCharacter("Thrall")
    state:AddStorage(1)
    state:SetStorageKeep(1, 10)
    test.assertTrue(state:SetSource(1, "craft", "aria", "Aria"))
    database.characters.aria.incoming = { { itemID = 1, count = 6, from = "thrall", sentAt = 1 } }
    local asked
    local crafter = {
        OfferForItems = function(_, itemID, items)
            asked = items
            return { text = "Craft 3", count = 3 }, 3
        end,
        Craft = function() end,
    }
    local environment = FakeFrames.install({
        C_Item = {
            GetItemInfo = function(itemID)
                return "Thing " .. itemID, nil, 1, 1, 1, "", "", 20, "", "icon"
            end,
            RequestLoadItemDataByID = function() end,
        },
    })
    local view = addon.KitCheck.Create({ environment = environment, state = state, crafter = crafter,
        itemInfo = addon.ItemInfo.Create(environment) })
    view:Build(environment.CreateFrame("Frame"))
    test.assertTrue(view:StorageCraftSpec() ~= nil)
    test.assertEqual(3, asked, "keep 10 less the 1 banked less the 6 in the mail")
    database.characters.aria.incoming[1].count = 9
    asked = nil
    test.assertEqual(nil, view:StorageCraftSpec(), "all in the mail: no craft offered")
    test.assertEqual(nil, asked)
end)

local function supplyRowFor(state, itemID)
    local _, row
    for _, row in ipairs(state:Supply(200)) do
        if row.itemID == itemID then
            return row
        end
    end
    return nil
end

test.test("an alt's storage shortfall sourced From this character is supplied, once its bank is seen", function()
    local state, database = supplyWorld({})
    local druid = database.characters.druid
    druid.storage = { [7] = 10 }
    addon.CharacterRoutes.SetSource(druid, 7, "from", "aria")
    Support.LogIn(addon, database, "druid")
    state:SetCounts({ [7] = 20 })
    test.assertEqual(nil, supplyRowFor(state, 7), "the druid's bank never seen: no storage request")

    druid.bank = { seenAt = 100, counts = { [7] = 4 } }
    Support.LogIn(addon, database, "druid")
    local found = supplyRowFor(state, 7)
    test.assertTrue(found ~= nil, "a supplier row for the druid's storage")
    test.assertEqual(6, found.need, "keep 10 less the 4 banked")
    test.assertEqual("from", found.kind)
end)

test.test("an alt's keep amount adds to its list need for the same item", function()
    local state, database = supplyWorld({ [1] = 2 })
    local druid = database.characters.druid
    druid.storage = { [1] = 5 }
    druid.bank = { seenAt = 100, counts = { [1] = 1 } }
    Support.LogIn(addon, database, "druid")
    state:SetCounts({ [1] = 1 })
    test.assertEqual(8, state:Supply(200)[1].need, "carry 6 + keep 5, less 2 bags and 1 bank")
end)

test.test("Supply reads requests only: another character's saved lists, bags and bank change nothing", function()
    local state, database = supplyWorld({ [1] = 2 })
    state:SetCounts({ [1] = 1 })
    local before = state:Supply(200)
    test.assertEqual(4, before[1].need)
    local druid = database.characters.druid
    druid.characterList = { carry(1, 60, "craft", "aria") }
    routed(druid)
    druid.bags = { seenAt = 100, counts = { [1] = 50 } }
    druid.bank = { seenAt = 100, counts = { [1] = 50 } }
    test.assertEqual(4, state:Supply(200)[1].need, "only what the druid asked for counts")
    druid.requests = {}
    test.assertEqual(0, #state:Supply(200), "no request, no Supply row")
end)

test.test("a request for a character's bank says so, on the row and in the alt text", function()
    local rows = SupplyPlan.Build({
        currentKey = "me",
        requests = { { key = "druid", name = "Druid", items = {
            [1] = { count = 12, kind = "from", storage = 5, at = 10 * DAY - 60 },
            [2] = { count = 4, kind = "from", storage = 4, at = 10 * DAY - 60 } } } },
        ownNeed = function()
            return 0
        end,
        ownStock = function()
            return 0, 0, 0
        end,
        now = 10 * DAY,
    })
    test.assertEqual("Druid asked for 12 (5 for their bank)", SupplyPlan.AltText(rows[1].alts[1], 10 * DAY))
    test.assertEqual("Druid asked for 4 for their bank", SupplyPlan.AltText(rows[2].alts[1], 10 * DAY))
    local groups = addon.SupplyGroups.Build(rows)
    local detail = addon.KitCheck.SupplyDetail(groups[1].rows[1], nil, 10 * DAY)
    test.assertTrue(detail:find("Druid (for their bank)", 1, true) ~= nil, detail)
end)

test.test("the Kit check says what is in the mail, under its own group when it covers the whole need", function()
    local state, database = supplyWorld(nil)
    table.insert(database.characters.aria.characterList, carry(1, 20))
    state:SetSource(1, "from", "druid", "Druid")
    state:SetCounts({ [1] = 5 })
    local text = addon.KitCheck.MailText({ count = 20, from = { "Alfred", "Bram" } })
    test.assertEqual("20 in the mail from Alfred, Bram · check your mail", text)

    local function rowTexts(count)
        database.characters.aria.incoming = { { itemID = 1, count = count, from = "druid", sentAt = 100 } }
        state:SetCounts({ [1] = 5 })
        local view = kitCheck(state)
        local shown = table.concat(FakeFrames.visibleTexts(view.environment, view.page), "\n")
        return shown, view
    end
    test.assertEqual("20 in mail", addon.KitCheck.MailPill({ count = 20, from = { "Alfred", "Bram" } }))
    local shown, view = rowTexts(15)
    test.assertTrue(shown:find("In the mail", 1, true) ~= nil, shown)
    test.assertTrue(shown:find("15 in mail", 1, true) ~= nil, shown)
    test.assertTrue(shown:find("check your mail", 1, true) == nil, "the full line waits for the tooltip")
    local pill = view.rows[1].bank
    test.assertTrue(pill.width <= addon.KitCheck.HINT_MAX_WIDTH, "the pill never runs into the count column")
    local tooltip = {}
    view.environment.GameTooltip = { SetOwner = function() end, Show = function() end,
        SetText = function(_, text)
            tooltip.text = text
        end }
    pill.scripts.OnEnter(pill)
    test.assertEqual("15 in the mail from Druid · check your mail", tooltip.text)
    shown = rowTexts(4)
    test.assertTrue(shown:find("In the mail", 1, true) == nil, "part covered: it stays under its source")
    test.assertTrue(shown:find("4 in mail", 1, true) ~= nil, shown)
    test.assertTrue(shown:find("From Druid", 1, true) ~= nil, shown)
end)

test.test("a remainder row after the bank part sits under In the mail when the mail covers it", function()
    local state, database = supplyWorld(nil)
    table.insert(database.characters.aria.characterList, carry(1, 20))
    state:SetSource(1, "from", "druid", "Druid")
    database.characters.aria.incoming = { { itemID = 1, count = 9, from = "druid", sentAt = 100 } }
    state:SetCounts({ [1] = 5 })
    local environment = FakeFrames.install({
        C_Item = {
            GetItemInfo = function(itemID)
                return "Thing " .. itemID, nil, 1, 1, 1, "", "", 20, "", "icon"
            end,
            RequestLoadItemDataByID = function() end,
        },
    })
    local view = addon.KitCheck.Create({ environment = environment, state = state,
        itemInfo = addon.ItemInfo.Create(environment), now = function()
            return 200
        end,
        bankHint = function(_, shortfall)
            return "(6 in bank)", nil, shortfall <= 6, 6
        end })
    view:Build(environment.CreateFrame("Frame"))
    local shown = table.concat(FakeFrames.visibleTexts(view.environment, view.page), "\n")
    test.assertTrue(shown:find("In the mail", 1, true) ~= nil, "5 carried + 6 banked + 9 mailed cover 20: " .. shown)
    test.assertTrue(shown:find("9 in mail", 1, true) ~= nil, shown)
end)

test.test("a For Storage row shows what is in the mail for the bank as a pill", function()
    local state, database = supplyWorld(nil)
    local record = database.characters.aria
    record.bank = { seenAt = 1, counts = { [1] = 2 } }
    state:AddStorage(1)
    state:SetStorageKeep(1, 10)
    state:SetSource(1, "from", "druid", "Druid")
    state:SetCounts({})
    record.incoming = { { itemID = 1, count = 6, from = "druid", sentAt = 100 } }
    state:Changed()
    local view = kitCheck(state)
    local shown = table.concat(FakeFrames.visibleTexts(view.environment, view.page), "\n")
    test.assertTrue(shown:find("6 in mail", 1, true) ~= nil, shown)
    local pill = view.rows[1].bank
    local tooltip = {}
    view.environment.GameTooltip = { SetOwner = function() end, Show = function() end,
        SetText = function(_, text)
            tooltip.text = text
        end }
    pill.scripts.OnEnter(pill)
    test.assertEqual("6 in the mail from Druid · check your mail", tooltip.text)
end)
