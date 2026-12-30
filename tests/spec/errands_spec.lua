local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon(
    "Core/Profiles.lua",
    "Core/Ignores.lua",
    "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua",
    "Core/SettingsModel.lua",
    "Core/Requirement.lua",
    "Core/ListEditing.lua",
    "Core/EditableList.lua",
    "Core/CarrySummary.lua",
    "Core/ActiveRequirements.lua",
    "Core/CarryState.lua",
    "Core/SupplyPlan.lua",
    "Core/SupplyGroups.lua",
    "Core/BankSnapshot.lua",
    "Core/StorageList.lua", "Core/SupplyRequests.lua",
    "Core/CharacterSnapshot.lua",
    "Core/PlaceJobs.lua",
    "Core/ErrandPlan.lua",
    "Adapters/Theme.lua",
    "Adapters/ItemInfo.lua",
    "Adapters/ItemTooltip.lua",
    "Adapters/ListsMenu.lua",
    "Adapters/KitCheck.lua",
    "Adapters/ErrandRunner.lua",
    "Adapters/Errands.lua"
)

-- A fake container API: `sides.bags` and `sides.bank` map "bag:slot" to {
-- itemID, count }. Moves happen when the spec runs the timers, as the
-- server would answer.
local function fakeApi(options)
    options = options or {}
    local api = {
        sides = { bags = {}, bank = {} },
        sizes = { bags = { [0] = 4 }, bank = { [-1] = 4 } },
        timers = {},
        combat = false,
        cursor = false,
        available = true,
        merchant = true,
        mail = true,
        letter = {},
        attachmentSlots = 12,
        selling = false,
        goods = {},
        money = 0,
        prices = {},
        calls = {},
    }
    local function find(bag, slot)
        local key = bag .. ":" .. slot
        local side
        for side, slots in pairs(api.sides) do
            if slots[key] ~= nil or (api.sizes[side][bag] ~= nil) then
                return side, key
            end
        end
    end
    function api:Available()
        return self.available, "C_Container"
    end
    function api:Read(bag, slot)
        local side, key = find(bag, slot)
        local item = side and self.sides[side][key]
        if item == nil then
            return nil
        end
        return item.itemID, item.count, item.locked == true
    end
    function api:Slots(side)
        local slots = {}
        local key, item
        for key, item in pairs(self.sides[side]) do
            local bag, slot = string.match(key, "^(%-?%d+):(%d+)$")
            table.insert(slots, { bag = tonumber(bag), slot = tonumber(slot), itemID = item.itemID, count = item.count })
        end
        table.sort(slots, function(a, b)
            return a.slot < b.slot
        end)
        return slots
    end
    function api:PartialStack(side, itemID)
        if self.maxStack == nil then
            return nil
        end
        local slots = self:Slots(side)
        local index
        for index = 1, #slots do
            if slots[index].itemID == itemID and slots[index].count < self.maxStack then
                return slots[index].bag, slots[index].slot, self.maxStack - slots[index].count
            end
        end
    end
    function api:EmptySlot(side)
        local bag, size
        for bag, size in pairs(self.sizes[side]) do
            local slot
            for slot = 1, size do
                if self.sides[side][bag .. ":" .. slot] == nil then
                    return bag, slot
                end
            end
        end
    end
    local function other(side)
        return side == "bags" and "bank" or "bags"
    end
    function api:Use(bag, slot)
        table.insert(self.calls, "use " .. bag .. ":" .. slot)
        local side, key = find(bag, slot)
        local item = self.sides[side][key]
        item.locked = true
        local toBag, toSlot = self:EmptySlot(other(side))
        if self.selling then
            table.insert(self.timers, function()
                self.sides[side][key] = nil
            end)
            return
        end
        table.insert(self.timers, function()
            item.locked = false
            if toBag ~= nil and not options.refuse then
                self.sides[side][key] = nil
                self.sides[other(side)][toBag .. ":" .. toSlot] = { itemID = item.itemID, count = item.count }
            end
        end)
    end
    function api:Split(bag, slot, count)
        table.insert(self.calls, "split " .. bag .. ":" .. slot .. "×" .. count)
        self.held = { bag = bag, slot = slot, count = count }
    end
    function api:Place(bag, slot)
        table.insert(self.calls, "place " .. bag .. ":" .. slot)
        local held = self.held
        self.held = nil
        local fromSide, fromKey = find(held.bag, held.slot)
        local toSide = find(bag, slot)
        table.insert(self.timers, function()
            local item = self.sides[fromSide][fromKey]
            item.count = item.count - held.count
            local target = self.sides[toSide][bag .. ":" .. slot]
            if target ~= nil and target.itemID == item.itemID then
                target.count = target.count + held.count
            else
                self.sides[toSide][bag .. ":" .. slot] = { itemID = item.itemID, count = held.count }
            end
        end)
    end
    function api:MerchantAvailable()
        return self.merchant
    end
    function api:Goods()
        return self.goods
    end
    function api:Money()
        return self.money
    end
    function api:SellPrice(itemID)
        return self.prices[itemID] or 0
    end
    function api:CountItem(itemID)
        local total = 0
        local _, item
        for _, item in pairs(self.sides.bags) do
            if item.itemID == itemID then
                total = total + item.count
            end
        end
        return total
    end
    function api:Buy(index, count)
        table.insert(self.calls, "buy " .. index .. "×" .. count)
        local itemID
        local id, good
        for id, good in pairs(self.goods) do
            if good.index == index then
                itemID = id
            end
        end
        local bag, slot = self:EmptySlot("bags")
        table.insert(self.timers, function()
            if bag ~= nil then
                self.sides.bags[bag .. ":" .. slot] = { itemID = itemID, count = count }
            end
        end)
    end
    function api:MerchantItem(index)
        local id, good
        for id, good in pairs(self.goods) do
            if good.index == index then
                return id, good.price
            end
        end
    end
    function api:Attachments()
        return self.attachmentSlots
    end
    function api:LetterItems()
        local items = {}
        local index
        for index = 1, self.attachmentSlots do
            local held = self.letter[index]
            if held ~= nil then
                items[held.itemID] = (items[held.itemID] or 0) + held.count
            end
        end
        return items
    end
    function api:Attached(index)
        return self.letter[index] ~= nil
    end
    function api:Recipient()
        return self.recipient or ""
    end
    function api:MailAvailable()
        return self.mail
    end
    function api:FreeAttachment()
        local index
        for index = 1, self.attachmentSlots do
            if self.letter[index] == nil then
                return index
            end
        end
    end
    function api:FreeAttachments()
        local free, index = 0, nil
        for index = 1, self.attachmentSlots do
            if self.letter[index] == nil then
                free = free + 1
            end
        end
        return free
    end
    function api:Pickup(bag, slot)
        table.insert(self.calls, "pickup " .. bag .. ":" .. slot)
        local item = self.sides.bags[bag .. ":" .. slot]
        self.held = { bag = bag, slot = slot, count = item.count }
        self.cursor = true
    end
    function api:Attach(index)
        table.insert(self.calls, "attach " .. index)
        local held = self.held
        self.held = nil
        local key = held.bag .. ":" .. held.slot
        local item = self.sides.bags[key]
        self.cursor = self.refuseAttach == true
        if self.refuseAttach then
            return
        end
        self.letter[index] = { itemID = item.itemID, count = held.count }
        item.count = item.count - held.count
        if item.count <= 0 then
            self.sides.bags[key] = nil
        end
    end
    function api:SetRecipient(name)
        table.insert(self.calls, "to " .. name)
        self.recipient = name
    end
    function api:CursorHasItem()
        return self.cursor
    end
    function api:ClearCursor()
        self.cursor = false
    end
    function api:InCombat()
        return self.combat
    end
    function api:After(_, callback)
        table.insert(self.timers, callback)
    end
    -- Runs the waiting timers in order (new ones too) until none are left.
    function api:RunTimers()
        while #self.timers > 0 do
            table.remove(self.timers, 1)()
        end
    end
    -- Runs only the timers waiting now.
    function api:Tick()
        local pending = self.timers
        self.timers = {}
        local index
        for index = 1, #pending do
            pending[index]()
        end
    end
    return api
end

local function newRunner(api, place)
    local where = { place = place or "bank" }
    local runner = addon.ErrandRunner.Create({ api = api, place = function()
        return where.place
    end })
    return runner, where
end

test.test("the runner moves one stack at a time, reporting progress, then finishes", function()
    local api = fakeApi()
    api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    api.sides.bags["0:2"] = { itemID = 1, count = 20 }
    local runner = newRunner(api)
    local seen = {}
    runner:OnChange(function(state)
        table.insert(seen, state.status .. " " .. state.done .. "/" .. state.total)
    end)

    runner:Run("stash", "bank", "bank", {
        { itemID = 1, bag = 0, slot = 1, count = 5, split = false },
        { itemID = 1, bag = 0, slot = 2, count = 7, split = true },
    }, 12)
    test.assertEqual("use 0:1", table.concat(api.calls, ","), "one move, then it waits for the server")
    api:RunTimers()

    test.assertEqual("use 0:1,split 0:2×7,place -1:2", table.concat(api.calls, ","))
    test.assertEqual("running 0/12,running 5/12,running 12/12,done 12/12", table.concat(seen, ","))
    test.assertEqual(13, api.sides.bags["0:2"].count, "exactly 7 split off")
    test.assertEqual(7, api.sides.bank["-1:2"].count)
end)

test.test("it waits while the slot is locked", function()
    local api = fakeApi()
    api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    local runner = newRunner(api)
    runner:Run("stash", "bank", "bank", { { itemID = 1, bag = 0, slot = 1, count = 5, split = false } }, 5)
    local release = table.remove(api.timers, 1)
    api:Tick()
    test.assertTrue(runner:IsRunning(), "still locked: still waiting")
    release()
    api:RunTimers()
    test.assertEqual("done", runner:State().status)
end)

local function stopsWhen(setup, reason)
    local api = fakeApi()
    api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    api.sides.bags["0:2"] = { itemID = 1, count = 3 }
    local runner, where = newRunner(api)
    runner:Run("stash", "bank", "bank", {
        { itemID = 1, bag = 0, slot = 1, count = 5, split = false },
        { itemID = 1, bag = 0, slot = 2, count = 3, split = false },
    }, 8)
    setup(api, where)
    api:RunTimers()
    test.assertEqual("stopped", runner:State().status, reason)
    test.assertEqual(reason, runner:State().reason)
    test.assertEqual(5, runner:State().done, "the first move was done")
    test.assertEqual(1, #api.calls, "nothing more was touched")
end

test.test("a run stops cleanly when combat starts", function()
    stopsWhen(function(api)
        api.combat = true
    end, "combat")
end)

test.test("a run stops cleanly when the window closes", function()
    stopsWhen(function(_, where)
        where.place = nil
    end, "closed")
end)

test.test("a run stops cleanly when the cursor holds something", function()
    stopsWhen(function(api)
        api.cursor = true
    end, "cursor")
end)

test.test("a run stops cleanly when the bags change outside it", function()
    stopsWhen(function(api)
        api.sides.bags["0:2"].count = 2
    end, "bags changed")
end)

test.test("a full bank does what fits and stops as full", function()
    local api = fakeApi()
    api.sizes.bank = { [-1] = 1 }
    api.sides.bank["-1:1"] = { itemID = 9, count = 1 }
    api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    local runner = newRunner(api)
    runner:Run("stash", "bank", "bank", { { itemID = 1, bag = 0, slot = 1, count = 2, split = true } }, 2)
    test.assertEqual("full", runner:State().status, "no empty bank slot for a split")

    local refusing = fakeApi({ refuse = true })
    refusing.sides.bags["0:1"] = { itemID = 1, count = 5 }
    local other = newRunner(refusing)
    other:Run("stash", "bank", "bank", { { itemID = 1, bag = 0, slot = 1, count = 5, split = false } }, 5)
    refusing:RunTimers()
    test.assertEqual("full", other:State().status, "nothing moved: the bank had no room")
end)

-- A Kit check over a character list with the errands controller.
local function errandWorld(base, saved)
    local environment = FakeFrames.install({
        C_Item = {
            GetItemInfo = function(itemID)
                return "Thing " .. itemID, nil, 1, 1, 1, "", "", 20, "", "icon"
            end,
            RequestLoadItemDataByID = function() end,
        },
    })
    local settings = addon.SettingsModel.Create(saved or {})
    local itemInfo = addon.ItemInfo.Create(environment)
    local state = addon.CarryState.Create({ base = base, nameOf = function(itemID)
        return "Thing " .. itemID
    end })
    -- Sources and dispositions belong to the character: the rows' picks
    -- move onto its record.
    local record = { displayName = "Aria", linkedLists = {}, ignores = {},
        profiles = { { id = "custom", name = "Custom", lists = {} } }, selectedProfile = "custom" }
    state.Character = function()
        return record
    end
    local index
    for index = 1, #(base or {}) do
        local row = base[index]
        if row.source ~= nil then
            addon.CharacterRoutes.SetSource(record, row.itemID, row.source)
        end
        if row.action ~= nil then
            addon.CharacterRoutes.SetAction(record, row.itemID, row.action)
        end
        addon.CharacterRoutes.StripRow(row)
    end
    local api = fakeApi()
    local places = { listeners = {} }
    function places:Place()
        return self.place
    end
    function places:OnChange(listener)
        table.insert(self.listeners, listener)
    end
    function places:Set(place)
        self.place = place
        local index
        for index = 1, #self.listeners do
            self.listeners[index](place)
        end
    end
    local runner = addon.ErrandRunner.Create({ api = api, place = function()
        return places:Place()
    end })
    local errands = addon.Errands.Create({ settings = settings, state = state, places = places, runner = runner,
        api = api })
    local kitCheck = addon.KitCheck.Create({ environment = environment, state = state, itemInfo = itemInfo,
        errands = errands })
    local parent = environment.CreateFrame("Frame")
    kitCheck:Build(parent)
    return { api = api, places = places, state = state, settings = settings, errands = errands,
        kitCheck = kitCheck, runner = runner }
end

local function buttonLabels(world)
    local labels = {}
    local index
    for index = 1, #world.kitCheck.errandButtons do
        local button = world.kitCheck.errandButtons[index]
        if button:IsShown() then
            table.insert(labels, button.label.text .. (button.primary and "*" or ""))
        end
    end
    return table.concat(labels, ",")
end

local function carry(itemID, count)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = false, anyRank = false }
end

test.test("at the bank the Kit check shows Stash and Take, each only with work, the first as the main action", function()
    local world = errandWorld({ carry(1, 20), carry(2, 10) })
    world.api.sides.bags["0:1"] = { itemID = 1, count = 20 }
    world.api.sides.bags["0:2"] = { itemID = 1, count = 6 }
    world.api.sides.bank["-1:1"] = { itemID = 2, count = 30 }
    world.state:SetCounts({ [1] = 26 })
    test.assertEqual("", buttonLabels(world), "no window open: no buttons")
    test.assertEqual(0, world.kitCheck.errandHeight)

    world.places:Set("bank")
    test.assertEqual("Stash 6*,Take 10", buttonLabels(world))
    test.assertEqual(addon.KitCheck.ERRAND_HEIGHT, world.kitCheck.errandHeight)

    world.places:Set("merchant")
    test.assertEqual("", buttonLabels(world), "nothing to sell or buy at this merchant")
end)

test.test("clicking Stash runs it with progress on the button, and the buttons follow", function()
    local world = errandWorld({ carry(1, 20) })
    world.api.sides.bags["0:1"] = { itemID = 1, count = 20 }
    world.api.sides.bags["0:2"] = { itemID = 1, count = 6 }
    world.state:SetCounts({ [1] = 26 })
    world.places:Set("bank")
    local button = world.kitCheck.errandButtons[1]
    button.scripts.OnClick(button, "LeftButton")
    test.assertEqual("Stashing… 0 / 6*", buttonLabels(world))
    world.api:RunTimers()
    world.state:SetCounts({ [1] = 20 })
    test.assertEqual("", buttonLabels(world), "nothing left to stash")
end)

-- Supply at the bank: the alts' letters (CodeRabbit round 2 on PR #114).
local function supplyRow(itemID, need, bank, bags)
    return { itemID = itemID, name = "Item " .. itemID, need = need, bank = bank, bags = bags, have = bank + bags,
        ownNeed = 0, reserve = 0, spare = bank + bags, craft = 0, kind = "from", alts = {} }
end

test.test("a Supply withdrawal waits for settled counts, like any shortfall", function()
    local world = errandWorld({ carry(1, 1) })
    world.api.sides.bags["0:1"] = { itemID = 1, count = 1 }
    world.api.sides.bags["0:2"] = { itemID = 9, count = 5 }
    world.api.sides.bank["-1:1"] = { itemID = 9, count = 10 }
    local rows = { supplyRow(9, 5, 10, 0) }
    world.state.Supply = function()
        return rows
    end
    world.state:SetCounts({ [1] = 1 })
    world.places:Set("bank")
    test.assertEqual("", buttonLabels(world), "the saved counts lag the bags: nothing withdrawn yet")
    rows = { supplyRow(9, 5, 10, 5) }
    world.state:SetCounts({ [1] = 1, [9] = 5 })
    test.assertEqual("", buttonLabels(world), "settled: the bags already hold the alt's 5")
end)

test.test("stock in the bags for the Supply letters is never stashed; only the rest is", function()
    local world = errandWorld({ { itemID = 9, mode = "limit", count = 0, action = "bank" } })
    world.api.sides.bags["0:1"] = { itemID = 9, count = 8 }
    world.state.Supply = function()
        return { supplyRow(9, 5, 0, 8) }
    end
    world.state:SetCounts({ [9] = 8 })
    world.places:Set("bank")
    test.assertEqual("Stash 3*", buttonLabels(world), "5 stay for the alt's letter")
end)

test.test("a full bank says so, and the next click plans again", function()
    local world = errandWorld({ carry(1, 20) })
    world.api.sizes.bank = { [-1] = 1 }
    world.api.sides.bank["-1:1"] = { itemID = 9, count = 1 }
    world.api.sides.bags["0:1"] = { itemID = 1, count = 22 }
    world.state:SetCounts({ [1] = 22 })
    world.places:Set("bank")
    world.errands:Start("stash")
    test.assertEqual("Bank full · 2 left*", buttonLabels(world))
    world.api.sides.bank["-1:1"] = nil
    world.errands:Start("stash")
    world.api:RunTimers()
    test.assertEqual(20, world.api.sides.bags["0:1"].count)
end)

test.test("the setting hides the buttons, and so does a client without the container calls", function()
    local world = errandWorld({ carry(2, 10) }, { errands = false })
    world.api.sides.bank["-1:1"] = { itemID = 2, count = 30 }
    world.places:Set("bank")
    test.assertEqual("", buttonLabels(world))
    world.settings:Set("errands", true)
    test.assertEqual("Take 10*", buttonLabels(world))
    world.api.available = false
    world.state:Changed()
    test.assertEqual("", buttonLabels(world), "glow only")
    test.assertContains(world.errands:ProbeLines()[1], "missing (glow only)")
end)

-- Merchant errands.

local function vendorRow(itemID, count, source)
    local row = carry(itemID, count)
    row.source = source
    return row
end

local function limitRow(itemID, count, action)
    return { itemID = itemID, mode = "limit", count = count, allowExtras = false, anyRank = false, action = action }
end

test.test("the plan sells Vendor extras and skips items worth nothing", function()
    local plan = addon.ErrandPlan.Merchant({
        extras = {
            { itemID = 1, extra = 3, action = "vendor" },
            { itemID = 2, extra = 2, action = "vendor" },
            { itemID = 3, extra = 4, action = "bank" },
        },
        bagSlots = { { bag = 0, slot = 1, itemID = 1, count = 5 }, { bag = 0, slot = 2, itemID = 2, count = 2 },
            { bag = 0, slot = 3, itemID = 3, count = 4 } },
        sellPrice = function(itemID)
            return itemID == 2 and 0 or 50
        end,
    })
    test.assertEqual(3, plan.sell.count, "item 2 has no sell price; item 3 goes to the bank")
    test.assertEqual(1, #plan.sell.moves)
    test.assertTrue(plan.sell.moves[1].split, "3 split off the 5")
end)

test.test("a 10 shortfall with 8 in the bank buys only the 2 left", function()
    local plan = addon.ErrandPlan.Merchant({
        shortfalls = { { itemID = 1, shortfall = 10, source = "vendor", inBank = 8 } },
        goods = { [1] = { index = 1, price = 100, bundle = 1, maxStack = 20 } },
        money = 100000,
    })
    test.assertEqual(2, plan.buy.count)
end)

test.test("the plan buys Vendor shortfalls less the bank, in whole bundles, never Craft rows", function()
    local plan = addon.ErrandPlan.Merchant({
        shortfalls = {
            { itemID = 1, shortfall = 10, source = "vendor", inBank = 4 },
            { itemID = 2, shortfall = 7, source = "vendor" },
            { itemID = 3, shortfall = 5, source = "craft" },
            { itemID = 4, shortfall = 5, source = "craftedOn" },
            { itemID = 5, shortfall = 5, source = "vendor" },
        },
        goods = {
            [1] = { index = 1, price = 100, bundle = 1, maxStack = 20 },
            [2] = { index = 2, price = 250, bundle = 5, maxStack = 20 },
            [3] = { index = 3, price = 10, bundle = 1 },
            [4] = { index = 4, price = 10, bundle = 1 },
        },
        money = 100000,
    })
    test.assertEqual(16, plan.buy.count, "6 of item 1 (4 in the bank) and two bundles of 5 of item 2")
    test.assertEqual(600 + 500, plan.buy.cost)
    test.assertEqual(0, plan.buy.left)
    test.assertEqual("Buy 16 · 11s", addon.ErrandPlan.BuyLabel(plan.buy))
    local moves = {}
    local index
    for index = 1, #plan.buy.moves do
        table.insert(moves, plan.buy.moves[index].index .. "×" .. plan.buy.moves[index].count)
    end
    test.assertEqual("1×6,2×10", table.concat(moves, ","))
end)

test.test("short of money it buys what fits from the top and says what's left", function()
    local plan = addon.ErrandPlan.Merchant({
        shortfalls = {
            { itemID = 1, shortfall = 3, source = "vendor" },
            { itemID = 2, shortfall = 4, source = "vendor" },
        },
        goods = {
            [1] = { index = 1, price = 10000, bundle = 1 },
            [2] = { index = 2, price = 5000, bundle = 1 },
        },
        money = 42000,
    })
    test.assertEqual(5, plan.buy.count, "3 of the first (3g), then 2 of the second (1g)")
    test.assertEqual(2, plan.buy.left)
    test.assertEqual("Buy 5 · 4g · 2 left", addon.ErrandPlan.BuyLabel(plan.buy))
    test.assertEqual("2g 40s", addon.ErrandPlan.Money(24000))
    test.assertEqual("35s 2c", addon.ErrandPlan.Money(3502))
end)

test.test("at a merchant the Kit check offers Sell and Buy, and they run", function()
    local world = errandWorld({ limitRow(1, 2, "vendor"), vendorRow(2, 6, "vendor") })
    world.api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    world.api.prices[1] = 30
    world.api.goods[2] = { index = 3, price = 200, bundle = 1, maxStack = 20 }
    world.api.money = 50000
    world.state:SetCounts({ [1] = 5 })
    world.places:Set("merchant")
    test.assertEqual("Sell 3*,Buy 6 · 12s", buttonLabels(world))

    world.api.selling = true
    world.errands:Start("sell")
    world.api:RunTimers()
    test.assertEqual("done", world.runner:State().status)
    test.assertEqual(2, world.api:CountItem(1), "3 split off and sold")

    world.api.selling = false
    world.errands:Start("buy")
    world.api:RunTimers()
    test.assertEqual("done", world.runner:State().status)
    test.assertEqual(6, world.api:CountItem(2))
    test.assertContains(table.concat(world.api.calls, ","), "buy 3×6")
end)

test.test("merchant buttons need the merchant calls: glow only without them", function()
    local world = errandWorld({ vendorRow(2, 6, "vendor") })
    world.api.goods[2] = { index = 1, price = 1, bundle = 1 }
    world.api.money = 100
    world.api.merchant = false
    world.places:Set("merchant")
    test.assertEqual("", buttonLabels(world))
end)

test.test("a refused purchase ends the run as full", function()
    local api = fakeApi()
    api.sizes.bags = { [0] = 0 }
    api.goods[2] = { index = 1, price = 1, bundle = 1 }
    local runner = newRunner(api, "merchant")
    runner:Run("buy", "merchant", "bags", { { itemID = 2, buy = true, index = 1, count = 4 } }, 4)
    api:RunTimers()
    test.assertEqual("full", runner:State().status)
end)

-- Mailbox errands.

test.test("the mail plan groups Mail extras by recipient, 12 stacks to a letter", function()
    local slots = {}
    local slot
    for slot = 1, 15 do
        table.insert(slots, { bag = 0, slot = slot, itemID = 1, count = 1 })
    end
    table.insert(slots, { bag = 1, slot = 1, itemID = 2, count = 10 })
    table.insert(slots, { bag = 1, slot = 2, itemID = 3, count = 4 })
    local letters = addon.ErrandPlan.Mail({
        extras = {
            { itemID = 1, extra = 15, action = "mail", recipient = "thrall", recipientName = "Thrall-Realm" },
            { itemID = 2, extra = 4, action = "mail", recipient = "brin", recipientName = "Brin-Realm" },
            { itemID = 3, extra = 4, action = "bank" },
        },
        bagSlots = slots,
    })
    test.assertEqual(2, #letters, "one per recipient; Bank extras never mailed")
    test.assertEqual("brin", letters[1].recipient, "by name")
    test.assertEqual(1, #letters[1].moves)
    test.assertTrue(letters[1].moves[1].split, "4 split off the 10")
    test.assertEqual(12, #letters[2].moves, "a letter takes 12 stacks")
    test.assertEqual(12, letters[2].count)
    test.assertEqual(3, letters[2].left, "the rest waits for the next letter")
    letters[2].current = "Aria-Realm"
    test.assertEqual("Attach for Thrall · 3 left", addon.ErrandPlan.AttachLabel(letters[2]))
end)

test.test("recipient names: Forever as they are, Retail without our own realm", function()
    test.assertEqual("Brin Hollowmere", addon.ErrandPlan.Recipient("Brin Hollowmere", "Aria Dawn"))
    test.assertEqual("Thrall", addon.ErrandPlan.Recipient("Thrall-Realm", "Aria-Realm"))
    test.assertEqual("Thrall-Other", addon.ErrandPlan.Recipient("Thrall-Other", "Aria-Realm"))
end)

-- A controller at the mailbox over stub jobs.
local function mailWorld(leaveBehind, supply)
    local api = fakeApi()
    local state = { characterName = "Aria-Realm", listeners = {} }
    function state:Jobs()
        return { leaveBehind = leaveBehind, stillNeed = {} }
    end
    function state:Supply()
        return supply or {}
    end
    function state:OnChange(listener)
        table.insert(self.listeners, listener)
    end
    local places = { place = "mailbox" }
    function places:Place()
        return self.place
    end
    function places:OnChange() end
    local settings = addon.SettingsModel.Create({})
    local runner = newRunner(api, "mailbox")
    local errands = addon.Errands.Create({ settings = settings, state = state, places = places, runner = runner,
        api = api })
    return api, errands, runner
end

local function labels(errands)
    local result = {}
    local buttons = errands:Buttons()
    local index
    for index = 1, #buttons do
        table.insert(result, buttons[index].label .. (buttons[index].primary and "*" or ""))
    end
    return table.concat(result, ",")
end

test.test("at the mailbox: one Attach button per recipient; it fills the name and attaches, never sends", function()
    local api, errands, runner = mailWorld({
        { itemID = 1, extra = 2, action = "mail", recipient = "thrall", recipientName = "Thrall-Realm" },
        { itemID = 2, extra = 5, action = "mail", recipient = "brin", recipientName = "Brin-Other" },
        { itemID = 3, extra = 1, action = "vendor" },
    })
    api.sides.bags["0:1"] = { itemID = 1, count = 2 }
    api.sides.bags["0:2"] = { itemID = 2, count = 8 }
    api.sides.bags["0:3"] = { itemID = 3, count = 1 }
    test.assertEqual("Attach for Brin-Other*,Attach for Thrall", labels(errands))

    errands:Start("attach:thrall")
    api:RunTimers()
    test.assertEqual("done", runner:State().status)
    test.assertEqual("to Thrall,pickup 0:1,attach 1", table.concat(api.calls, ","))
    test.assertEqual(2, api.letter[1].count)
    test.assertEqual(nil, string.find(table.concat(api.calls, ","), "send"), "EDC never sends")
end)

test.test("a full letter says so, and mail buttons need the mail calls", function()
    local api, errands, runner = mailWorld({
        { itemID = 1, extra = 2, action = "mail", recipient = "thrall", recipientName = "Thrall-Realm" },
    })
    api.sides.bags["0:1"] = { itemID = 1, count = 2 }
    api.attachmentSlots = 0
    test.assertEqual("Letter full · 2 left*", labels(errands))
    test.assertFalse(errands:Start("attach:thrall"), "nothing fits")

    api.attachmentSlots = 12
    api.refuseAttach = true
    errands:Start("attach:thrall")
    api:RunTimers()
    test.assertEqual("full", runner:State().status, "the letter took nothing")
    test.assertFalse(api.cursor, "the cursor is cleared")

    api.mail = false
    test.assertEqual("", labels(errands), "glow only")
end)

test.test("Supply sends get an Attach button per alt, with exact counts split off", function()
    local api, errands, runner = mailWorld({}, {
        { itemID = 5, bags = 20, ownNeed = 5, alts = { { key = "druid", name = "Druid-Realm", need = 4 } } },
    })
    api.sides.bags["0:1"] = { itemID = 5, count = 20 }
    test.assertEqual("Attach for Druid*", labels(errands))
    errands:Start("attach:druid")
    api:RunTimers()
    test.assertEqual("done", runner:State().status)
    test.assertEqual(4, api.letter[1].count, "exactly what the druid needs")
    test.assertEqual(16, api.sides.bags["0:1"].count, "the rest stays, own kit included")
end)

test.test("CreditLetter lowers the recipient's need and keeps the rest of its fields (kind included)", function()
    local supply = {
        { itemID = 5, bags = 20, need = 6, alts = { { key = "druid", name = "Druid-Realm", need = 6, kind = "craft",
            seenAt = 7 } } },
    }
    local api, errands = mailWorld({}, supply)
    api.letter[1] = { itemID = 5, count = 4 }
    api.recipient = "Druid"
    local alt = errands:CreditLetter(supply)[1].alts[1]
    test.assertEqual(2, alt.need, "4 already in the letter")
    test.assertEqual("craft", alt.kind, "still a Craft alt, so its Craft count follows")
    test.assertEqual(7, alt.seenAt)
    test.assertEqual(6, supply[1].alts[1].need, "the plan's row is untouched")
end)

test.test("Attach for another character waits while the letter holds someone else's items", function()
    local api, errands = mailWorld({
        { itemID = 1, extra = 2, action = "mail", recipient = "thrall", recipientName = "Thrall-Realm" },
        { itemID = 2, extra = 3, action = "mail", recipient = "brin", recipientName = "Brin-Realm" },
    })
    api.sides.bags["0:1"] = { itemID = 1, count = 2 }
    api.sides.bags["0:2"] = { itemID = 2, count = 3 }
    errands:Start("attach:thrall")
    api:RunTimers()
    test.assertEqual("Thrall", api.recipient)
    test.assertEqual("Attach for Brin · the open letter is for someone else*", labels(errands))
    test.assertFalse(errands:Start("attach:brin"), "Thrall's letter keeps only Thrall's items")
    test.assertEqual("Thrall", api.recipient)
end)

test.test("Mail extras and Supply for one alt share the bags, never taking the own kit's part", function()
    local api, errands, runner = mailWorld(
        { { itemID = 5, extra = 15, action = "mail", recipient = "druid", recipientName = "Druid-Realm" } },
        { { itemID = 5, bags = 20, ownNeed = 5, reserve = 5,
            alts = { { key = "druid", name = "Druid-Realm", need = 4 } } } })
    api.sides.bags["0:1"] = { itemID = 5, count = 20 }
    errands:Start("attach:druid")
    api:RunTimers()
    test.assertEqual("done", runner:State().status)
    test.assertEqual(5, api.sides.bags["0:1"].count, "15 attached; the 5 for the own kit stay")
end)

test.test("a buy stops when the merchant slot no longer offers the planned item and price", function()
    local api = fakeApi()
    api.goods[2] = { index = 1, price = 50, bundle = 1 }
    local runner = newRunner(api, "merchant")
    runner:Run("buy", "merchant", "bags", { { itemID = 2, buy = true, index = 1, count = 4, price = 40 } }, 4)
    test.assertEqual("stopped", runner:State().status)
    test.assertEqual("merchant changed", runner:State().reason)
end)

test.test("a window closed and opened again mid-run stops it", function()
    local api = fakeApi()
    api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    api.sides.bags["0:2"] = { itemID = 1, count = 3 }
    local session = 1
    local runner = addon.ErrandRunner.Create({ api = api, place = function()
        return "bank"
    end, session = function()
        return session
    end })
    runner:Run("stash", "bank", "bank", {
        { itemID = 1, bag = 0, slot = 1, count = 5, split = false },
        { itemID = 1, bag = 0, slot = 2, count = 3, split = false },
    }, 8)
    session = 3
    api:RunTimers()
    test.assertEqual("closed", runner:State().reason)
end)

test.test("many errand buttons wrap onto more rows, and past three rows they scroll", function()
    local environment = FakeFrames.install({
        C_Item = { GetItemInfo = function() end, RequestLoadItemDataByID = function() end },
    })
    local buttons = {}
    local index
    for index = 1, 6 do
        table.insert(buttons, { job = "attach:" .. index, label = "Attach for Character" .. index,
            primary = index == 1, onClick = function() end })
    end
    local errands = { OnChange = function() end, Buttons = function()
        return buttons
    end }
    local state = addon.CarryState.Create({ base = { carry(1, 1) } })
    local view = addon.KitCheck.Create({ environment = environment, state = state,
        itemInfo = addon.ItemInfo.Create(environment), errands = errands })
    view:Build(environment.CreateFrame("Frame"))
    local KitCheck = addon.KitCheck
    local lines = 0
    for index = 1, 6 do
        lines = math.max(lines, view.errandButtons[index].line)
    end
    test.assertTrue(lines >= 3, "six buttons need more rows than the strip shows")
    local step = KitCheck.ERRAND_BUTTON_HEIGHT + KitCheck.ERRAND_GAP
    test.assertEqual(KitCheck.ERRAND_HEIGHT + (KitCheck.ERRAND_MAX_LINES - 1) * step, view.errandHeight,
        "only the viewport counts")
    test.assertEqual(KitCheck.ERRAND_BUTTON_HEIGHT + lines * step, view.errandStrip.scroll.contentHeight,
        "the rest scrolls")
end)

test.test("Attach for one alt plans its letter against the bags as they are, whichever is clicked first", function()
    local api, errands, runner = mailWorld({
        { itemID = 5, extra = 5, action = "mail", recipient = "aria", recipientName = "Aria-Realm" },
        { itemID = 5, extra = 15, action = "mail", recipient = "brin", recipientName = "Brin-Realm" },
    })
    api.sides.bags["0:1"] = { itemID = 5, count = 20 }
    errands:Start("attach:brin")
    api:RunTimers()
    test.assertEqual("done", runner:State().status)
    test.assertEqual(5, api.sides.bags["0:1"].count, "15 attached for Brin, Aria's 5 still there")
end)

test.test("a letter typed to Name-Realm on that realm counts as the same recipient", function()
    local api, errands = mailWorld({
        { itemID = 1, extra = 2, action = "mail", recipient = "thrall", recipientName = "Thrall-Realm" },
    })
    api.sides.bags["0:1"] = { itemID = 1, count = 2 }
    api.recipient = "Thrall-Realm"
    api.letter[1] = { itemID = 9, count = 1 }
    test.assertFalse(errands:LetterBelongsElsewhere("Thrall"))
    api.recipient = "Brin-Realm"
    test.assertTrue(errands:LetterBelongsElsewhere("Thrall"), "a different character still waits")
end)

test.test("an extra worked out from counts the bags have since left behind waits for the next scan", function()
    local world = errandWorld({ limitRow(1, 4, "vendor") })
    world.api.sides.bags["0:1"] = { itemID = 1, count = 10 }
    world.api.prices[1] = 30
    world.api.money = 0
    world.state:SetCounts({ [1] = 10 })
    world.places:Set("merchant")
    test.assertEqual("Sell 6*", buttonLabels(world))
    world.api.sides.bags["0:1"].count = 8
    test.assertFalse(world.errands:Start("sell"), "the saved 10 aren't in the bags any more")
    world.state:SetCounts({ [1] = 8 })
    world.api.selling = true
    world.errands:Start("sell")
    world.api:RunTimers()
    test.assertEqual(4, world.api:CountItem(1), "the 4 the kit keeps stay")
end)

test.test("a split stops when its stack no longer holds what was planned", function()
    local api = fakeApi()
    api.sides.bags["0:1"] = { itemID = 1, count = 8 }
    local runner = newRunner(api, "bank")
    runner:Run("stash", "bank", "bank", { { itemID = 1, bag = 0, slot = 1, count = 6, split = true, stackCount = 10 } }, 6)
    test.assertEqual("bags changed", runner:State().reason)
end)

test.test("Buy spends only on a click that saw the quote: a changed quote redraws first", function()
    local world = errandWorld({ vendorRow(2, 6, "vendor") })
    world.api.goods[2] = { index = 1, price = 1000, bundle = 1, maxStack = 20 }
    world.api.money = 3000
    world.places:Set("merchant")
    test.assertEqual("Buy 3 · 30s · 3 left*", buttonLabels(world))
    world.api.money = 100000
    test.assertFalse(world.errands:Start("buy"), "more money since: no spending on the old quote")
    test.assertEqual(0, world.api:CountItem(2))
    world.errands:Buttons()
    test.assertTrue(world.errands:Start("buy") ~= false, "the redrawn quote can be clicked")
end)

test.test("Attach again for the same alt: the open letter counts toward its Supply need, not toward Mail extras", function()
    local api, errands = mailWorld(
        { { itemID = 6, extra = 6, action = "mail", recipient = "druid", recipientName = "Druid-Realm" } },
        { { itemID = 5, bags = 7, reserve = 2, alts = { { key = "druid", name = "Druid-Realm", need = 10 } } } })
    api.sides.bags["0:1"] = { itemID = 5, count = 7 }
    api.sides.bags["0:2"] = { itemID = 6, count = 10 }
    api.letter[1] = { itemID = 5, count = 5 }
    api.letter[2] = { itemID = 6, count = 4 }
    api.recipient = "Druid"
    local letters = errands:Plan()
    test.assertEqual(5 + 6, letters[1].count,
        "the 5 still owed of the 10 (5 already attached) and all 6 Mail extras the bags still hold")
end)

test.test("an attachment slow to show is waited for before calling the letter full", function()
    local api = fakeApi()
    api.sides.bags["0:1"] = { itemID = 1, count = 2 }
    local shows = 0
    local attached = api.Attached
    function api:Attached(index)
        shows = shows + 1
        return shows > 2 and attached(self, index)
    end
    local runner = newRunner(api, "mailbox")
    runner:Run("attach", "mailbox", "mail", { { itemID = 1, bag = 0, slot = 1, count = 2, split = false } }, 2)
    api:RunTimers()
    test.assertEqual("done", runner:State().status)
end)

test.test("after Buy ends as full, freeing room lets the next click finish it", function()
    local world = errandWorld({ vendorRow(2, 6, "vendor") })
    world.api.goods[2] = { index = 1, price = 10, bundle = 1, maxStack = 3 }
    world.api.money = 100000
    world.api.sizes.bags = { [0] = 1 }
    world.places:Set("merchant")
    world.errands:Start("buy")
    world.api:RunTimers()
    test.assertEqual("full", world.runner:State().status)
    test.assertEqual(3, world.api:CountItem(2), "one stack fit")
    world.state:SetCounts({ [2] = 3 })
    world.api.sizes.bags = { [0] = 16 }
    world.errands:Buttons()
    world.errands:Start("buy")
    world.api:RunTimers()
    test.assertEqual("done", world.runner:State().status)
    test.assertEqual(6, world.api:CountItem(2))
end)

test.test("an outgoing move stops when another stack of the item shrank since planning", function()
    local world = errandWorld({ limitRow(1, 4, "vendor") })
    world.api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    world.api.sides.bags["0:2"] = { itemID = 1, count = 5 }
    world.api.prices[1] = 30
    world.state:SetCounts({ [1] = 10 })
    world.places:Set("merchant")
    world.api.selling = true
    world.errands:Start("sell")
    world.api.sides.bags["0:2"].count = 2
    world.api:RunTimers()
    test.assertEqual("bags changed", world.runner:State().reason)
    test.assertEqual(2, world.api.sides.bags["0:2"].count, "nothing more is taken from what the kit keeps")
end)

test.test("Take waits for the next scan when the bags already hold what was short", function()
    local world = errandWorld({ carry(1, 5) })
    world.api.sides.bank["-1:1"] = { itemID = 1, count = 5 }
    world.errands.bankCount = function()
        return 5
    end
    world.state:SetCounts({})
    world.api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    world.places:Set("bank")
    test.assertFalse(world.errands:Start("take"), "the bags hold the 5 the saved counts lack")
end)

test.test("after Buy ends as full, the button shows what the next click spends", function()
    local world = errandWorld({ vendorRow(2, 6, "vendor") })
    world.api.goods[2] = { index = 1, price = 10, bundle = 1, maxStack = 3 }
    world.api.money = 100000
    world.api.sizes.bags = { [0] = 1 }
    world.places:Set("merchant")
    world.errands:Start("buy")
    world.api:RunTimers()
    world.state:SetCounts({ [2] = 3 })
    test.assertContains(buttonLabels(world), "Buy 3 · 30c")
end)

test.test("character pickers show a page at a time, with More › for the rest", function()
    local characters = {}
    local index
    for index = 1, 30 do
        table.insert(characters, { key = "c" .. index, name = string.format("Char %02d", index), current = index == 1 })
    end
    local page = addon.RouteMenus.Characters(characters, "Bank", nil, function() end)
    test.assertEqual(addon.RouteMenus.PAGE + 1, #page)
    test.assertEqual("Bank (me)", page[1][1])
    test.assertEqual("More ›", page[#page][1])
    local second = page[#page].submenu()
    test.assertEqual("Char 13", second[1][1])
    local third = second[#second].submenu()
    test.assertEqual("Char 30", third[#third][1], "the last page ends with the last character")
end)

test.test("a move whose own stack is unchanged still stops when the bags fall below its floor", function()
    local api = fakeApi()
    api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    api.sides.bags["0:2"] = { itemID = 1, count = 3 }
    local runner = newRunner(api, "bank")
    runner:Run("stash", "bank", "bank",
        { { itemID = 1, bag = 0, slot = 1, count = 2, split = true, stackCount = 5, floor = 8 } }, 2)
    test.assertEqual("bags changed", runner:State().reason, "8 planned to stay; only 6 would")
    test.assertEqual(5, api.sides.bags["0:1"].count)
end)

test.test("outgoing errands get floors: the live total less what the run moves so far", function()
    local world = errandWorld({ limitRow(1, 4, "bank") })
    world.api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    world.api.sides.bags["0:2"] = { itemID = 1, count = 5 }
    world.state:SetCounts({ [1] = 10 })
    world.places:Set("bank")
    world.errands:Start("stash")
    local floors = {}
    local index
    for index = 1, #world.runner.moves do
        table.insert(floors, world.runner.moves[index].floor)
    end
    test.assertEqual(4, floors[#floors], "the last move leaves the 4 the kit keeps")
end)

test.test("Attach never readdresses a letter the player started for someone else, even an empty one", function()
    local api, errands = mailWorld({
        { itemID = 1, extra = 2, action = "mail", recipient = "thrall", recipientName = "Thrall-Realm" },
    })
    api.sides.bags["0:1"] = { itemID = 1, count = 2 }
    api.recipient = "Brin"
    test.assertFalse(errands:Start("attach:thrall"))
    test.assertEqual("Brin", api.recipient)
    test.assertEqual("Attach for Thrall · the open letter is for someone else*", labels(errands))
end)

test.test("Attach leaves the address alone when the run can't start (cursor busy)", function()
    local api, errands = mailWorld({
        { itemID = 1, extra = 2, action = "mail", recipient = "thrall", recipientName = "Thrall-Realm" },
    })
    api.sides.bags["0:1"] = { itemID = 1, count = 2 }
    api.recipient = ""
    api.cursor = true
    test.assertFalse(errands:Start("attach:thrall"))
    test.assertEqual("", api.recipient)
end)

test.test("the delayed sale of a split stack stops if the kit's part left the bags meanwhile", function()
    local api = fakeApi()
    api.sides.bags["0:1"] = { itemID = 1, count = 20 }
    api.selling = true
    local runner = newRunner(api, "merchant")
    runner:Run("sell", "merchant", "sell",
        { { itemID = 1, bag = 0, slot = 1, count = 10, split = true, stackCount = 20, floor = 10 } }, 10)
    table.remove(api.timers, 1)()
    api.sides.bags["0:1"] = nil
    api:RunTimers()
    test.assertEqual("bags changed", runner:State().reason)
    test.assertEqual(10, api:CountItem(1), "the split-off 10 stay")
end)

test.test("a letter typed in lower case to the same character counts as theirs", function()
    local api, errands = mailWorld({
        { itemID = 1, extra = 2, action = "mail", recipient = "thrall", recipientName = "Thrall-Realm" },
    })
    api.sides.bags["0:1"] = { itemID = 1, count = 2 }
    api.recipient = "thrall"
    test.assertFalse(errands:LetterBelongsElsewhere("Thrall"))
    test.assertEqual("Attach for Thrall*", labels(errands))
end)

test.test("an incoming move stops when the bags already hold more than the plan expected", function()
    local api = fakeApi()
    api.sides.bank["-1:1"] = { itemID = 1, count = 5 }
    api.sides.bags["0:1"] = { itemID = 1, count = 3 }
    local runner = newRunner(api, "bank")
    runner:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 5, split = false, ceiling = 0 } }, 5)
    test.assertEqual("bags changed", runner:State().reason)
    test.assertEqual(5, api.sides.bank["-1:1"].count, "nothing taken")
end)

test.test("a run stops when the kit changes under it (another Mission profile picked)", function()
    local world = errandWorld({ limitRow(1, 4, "bank") })
    world.api.sides.bags["0:1"] = { itemID = 1, count = 5 }
    world.api.sides.bags["0:2"] = { itemID = 1, count = 5 }
    world.state:SetCounts({ [1] = 10 })
    world.places:Set("bank")
    world.errands:Start("stash")
    local requirements = world.state:Requirements()
    local original = world.state.Requirements
    function world.state:Requirements()
        local changed = {}
        local key, value
        for key, value in pairs(requirements) do
            changed[key] = value
        end
        changed[1] = { itemID = 1, min = 10, max = 10 }
        return changed
    end
    world.api:RunTimers()
    world.state.Requirements = original
    test.assertEqual("kit changed", world.runner:State().reason)
end)

test.test("an open letter typed in lower case still counts toward that alt's Supply need", function()
    local api, errands = mailWorld({},
        { { itemID = 5, bags = 12, reserve = 2, alts = { { key = "thrall", name = "Thrall-Realm", need = 10 } } } })
    api.sides.bags["0:1"] = { itemID = 5, count = 12 }
    api.letter[1] = { itemID = 5, count = 5 }
    api.recipient = "thrall"
    local letters = errands:Plan()
    test.assertEqual(5, letters[1].count, "5 attached, 5 still owed, not 10 more")
end)

test.test("Attach addresses the letter to the full saved name; the button keeps the shown name", function()
    local api, errands = mailWorld({
        { itemID = 1, extra = 2, action = "mail", recipient = "thrall", recipientName = "Thrall" },
    })
    function errands.state:MailName(key)
        return key == "thrall" and "Thrall Box" or nil
    end
    api.sides.bags["0:1"] = { itemID = 1, count = 2 }
    test.assertEqual("Attach for Thrall*", labels(errands))

    errands:Start("attach:thrall")
    test.assertEqual("Thrall Box", api.recipient)
end)

test.test("a letter already addressed to the full name is that character's", function()
    local api, errands = mailWorld({
        { itemID = 1, extra = 2, action = "mail", recipient = "thrall", recipientName = "Thrall" },
    })
    function errands.state:MailName(key)
        return key == "thrall" and "Thrall Box" or nil
    end
    api.sides.bags["0:1"] = { itemID = 1, count = 2 }
    api.recipient = "thrall box"
    test.assertEqual("Attach for Thrall*", labels(errands), "not \"for someone else\"")
    api.recipient = "Thrall"
    test.assertContains(labels(errands), "someone else", "just the first name could be another Thrall")
end)

test.test("at a merchant a storage shortfall has its own Buy for storage button, apart from the red Buy", function()
    local world = errandWorld({ vendorRow(2, 6, "vendor") })
    local record = world.state:Character()
    addon.CharacterRoutes.SetSource(record, 3, "vendor")
    record.storage = { [3] = 10 }
    record.bank = { seenAt = 1, counts = { [3] = 4 } }
    world.api.goods[2] = { index = 1, price = 100, bundle = 1, maxStack = 20 }
    world.api.goods[3] = { index = 2, price = 100, bundle = 1, maxStack = 20 }
    world.api.money = 100000
    world.places:Set("merchant")
    test.assertEqual("Buy 6 · 6s*", buttonLabels(world), "the Kit tab has no storage button")
    world.kitCheck:SelectTab("storage")
    test.assertEqual("Buy 6 for storage · 6s", buttonLabels(world), "the Storage tab has only the storage buy")
    world.errands:Start("buyStorage")
    world.api:RunTimers()
    test.assertEqual("done", world.runner:State().status)
    test.assertEqual(6, world.api:CountItem(3))
    test.assertEqual(0, world.api:CountItem(2), "the need buy is untouched")
end)

test.test("Buy for storage waits for settled counts, like any shortfall", function()
    local world = errandWorld({ vendorRow(2, 6, "vendor") })
    local record = world.state:Character()
    addon.CharacterRoutes.SetSource(record, 3, "vendor")
    record.storage = { [3] = 10 }
    record.bank = { seenAt = 1, counts = { [3] = 4 } }
    world.api.goods[2] = { index = 1, price = 100, bundle = 1, maxStack = 20 }
    world.api.goods[3] = { index = 2, price = 100, bundle = 1, maxStack = 20 }
    world.api.money = 100000
    world.api.sides.bags["0:1"] = { itemID = 3, count = 6 }
    world.places:Set("merchant")
    test.assertEqual("Buy 6 · 6s*", buttonLabels(world), "the saved counts lag the bags: no storage buy yet")
    world.state:SetCounts({ [3] = 6 })
    test.assertEqual("Buy 6 · 6s*", buttonLabels(world), "settled: the bags hold the 6 the bank lacks")
end)

test.test("the bank's overage take leaves what the Supply withdrawal takes, so the keep amount stays", function()
    local world = errandWorld({ carry(1, 1) })
    world.api.sides.bags["0:1"] = { itemID = 1, count = 1 }
    world.api.sides.bank["-1:1"] = { itemID = 9, count = 25 }
    local record = world.state:Character()
    record.storage = { [9] = 10 }
    record.bank = { seenAt = 1, counts = { [9] = 25 } }
    addon.CharacterRoutes.SetAction(record, 9, "vendor")
    local row = supplyRow(9, 5, 25, 0)
    row.keep = 10
    world.state.Supply = function()
        return { row }
    end
    world.state:SetCounts({ [1] = 1 })
    world.places:Set("bank")
    world.errands:Start("take")
    world.api:RunTimers()
    test.assertEqual(5, world.api:CountItem(9), "the Supply withdrawal is the Kit's Take")
    world.state:SetCounts({ [1] = 1, [9] = 5 })
    world.errands:Start("takeStorage")
    world.api:RunTimers()
    test.assertEqual(15, world.api:CountItem(9), "15 over keep: 5 for the alt and 10 to sell, not 20")
end)

test.test("bank overage has its own Take on the Storage tab at the bank, apart from the Kit's Take (#178)", function()
    local world = errandWorld({ carry(1, 1) })
    world.api.sides.bags["0:1"] = { itemID = 1, count = 1 }
    world.api.sides.bank["-1:1"] = { itemID = 9, count = 25 }
    local record = world.state:Character()
    record.storage = { [9] = 10 }
    record.bank = { seenAt = 1, counts = { [9] = 25 } }
    addon.CharacterRoutes.SetAction(record, 9, "vendor")
    world.state:SetCounts({ [1] = 1 })
    world.places:Set("bank")
    test.assertEqual("", buttonLabels(world), "the Kit tab has nothing to take")
    world.kitCheck:SelectTab("storage")
    test.assertEqual("Take 15", buttonLabels(world), "not the accent button: it can be skipped")
    world.errands:Start("takeStorage")
    world.api:RunTimers()
    test.assertEqual(15, world.api:CountItem(9))
end)

test.test("a split move tops up a partial stack with room before using an empty slot", function()
    local api = fakeApi()
    api.maxStack = 20
    api.sides.bags["0:1"] = { itemID = 1, count = 17 }
    api.sides.bank["-1:1"] = { itemID = 1, count = 40 }
    local runner = newRunner(api, "bank")
    runner:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 3, split = true } }, 3)
    api:RunTimers()
    test.assertEqual("done", runner:State().status)
    test.assertEqual(20, api.sides.bags["0:1"].count, "the 17 is topped up to 20")
    test.assertEqual(37, api.sides.bank["-1:1"].count)
    test.assertEqual("split -1:1×3,place 0:1", table.concat(api.calls, ","))
end)

test.test("room smaller than the move: fill it, then the rest to the next partial stack or an empty slot", function()
    local api = fakeApi()
    api.maxStack = 20
    api.sides.bags["0:1"] = { itemID = 1, count = 18 }
    api.sides.bags["0:2"] = { itemID = 1, count = 15 }
    api.sides.bank["-1:1"] = { itemID = 1, count = 40 }
    local runner = newRunner(api, "bank")
    runner:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 9, split = true } }, 9)
    api:RunTimers()
    api:RunTimers()
    api:RunTimers()
    test.assertEqual("done", runner:State().status)
    test.assertEqual(9, runner:State().done)
    test.assertEqual(20, api.sides.bags["0:1"].count, "filled with exactly the room (2)")
    test.assertEqual(20, api.sides.bags["0:2"].count, "next partial stack gets 5")
    test.assertEqual(2, api.sides.bags["0:3"].count, "the last 2 go to an empty slot")
    test.assertEqual(31, api.sides.bank["-1:1"].count)
end)

test.test("no partial stack, or an unknown max stack size, uses an empty slot as before; a full side is full", function()
    local api = fakeApi()
    api.maxStack = 20
    api.sides.bank["-1:1"] = { itemID = 1, count = 40 }
    local runner = newRunner(api, "bank")
    runner:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 3, split = true } }, 3)
    api:RunTimers()
    test.assertEqual("done", runner:State().status)
    test.assertEqual(3, api.sides.bags["0:1"].count)

    local unknown = fakeApi()
    unknown.sides.bags["0:1"] = { itemID = 1, count = 17 }
    unknown.sides.bank["-1:1"] = { itemID = 1, count = 40 }
    local second = newRunner(unknown, "bank")
    second:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 3, split = true } }, 3)
    unknown:RunTimers()
    test.assertEqual(17, unknown.sides.bags["0:1"].count, "max unknown: today's empty slot")
    test.assertEqual(3, unknown.sides.bags["0:2"].count)

    local full = fakeApi()
    full.maxStack = 20
    full.sizes.bags = { [0] = 1 }
    full.sides.bags["0:1"] = { itemID = 9, count = 1 }
    full.sides.bank["-1:1"] = { itemID = 1, count = 40 }
    local third = newRunner(full, "bank")
    third:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 3, split = true } }, 3)
    test.assertEqual("full", third:State().status)
end)

test.test("a two-step fill with no empty slot for the rest is full, counting the piece that went", function()
    local api = fakeApi()
    api.maxStack = 20
    api.sizes.bags = { [0] = 1 }
    api.sides.bags["0:1"] = { itemID = 1, count = 18 }
    api.sides.bank["-1:1"] = { itemID = 1, count = 40 }
    local runner = newRunner(api, "bank")
    runner:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 5, split = true } }, 5)
    api:RunTimers()
    test.assertEqual("full", runner:State().status)
    test.assertEqual(2, runner:State().done, "the 2 that topped up the stack went")
    test.assertEqual(20, api.sides.bags["0:1"].count)
    test.assertEqual(38, api.sides.bank["-1:1"].count)
end)

test.test("between the pieces of a two-step fill the runner still stops when the window closes or the stack changed", function()
    local api = fakeApi()
    api.maxStack = 20
    api.sides.bags["0:1"] = { itemID = 1, count = 18 }
    api.sides.bank["-1:1"] = { itemID = 1, count = 40 }
    local runner, where = newRunner(api, "bank")
    runner:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 5, split = true } }, 5)
    table.insert(api.timers, 2, function()
        where.place = nil
    end)
    api:RunTimers()
    test.assertEqual("stopped", runner:State().status)
    test.assertEqual("closed", runner:State().reason)
    test.assertEqual(2, runner:State().done)
    test.assertEqual(nil, api.sides.bags["0:2"], "the rest was not split off")

    local changed = fakeApi()
    changed.maxStack = 20
    changed.sides.bags["0:1"] = { itemID = 1, count = 18 }
    changed.sides.bank["-1:1"] = { itemID = 1, count = 40 }
    local second = newRunner(changed, "bank")
    second:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 5, split = true } }, 5)
    table.insert(changed.timers, 2, function()
        changed.sides.bank["-1:1"].count = 3
    end)
    changed:RunTimers()
    test.assertEqual("stopped", second:State().status)
    test.assertEqual("bags changed", second:State().reason)
    test.assertEqual(2, second:State().done)
end)

-- PR #164 review: the early exits of a two-step fill count the pieces that
-- went, and the incoming ceiling is checked again between the pieces.

local function twoStepApi()
    local api = fakeApi()
    api.maxStack = 20
    api.sides.bags["0:1"] = { itemID = 1, count = 18 }
    api.sides.bank["-1:1"] = { itemID = 1, count = 40 }
    return api
end

test.test("a later piece that moves nothing finishes full, counting the piece that went", function()
    local api = twoStepApi()
    local place, placed = api.Place, 0
    function api:Place(bag, slot)
        placed = placed + 1
        if placed == 1 then
            return place(self, bag, slot)
        end
        -- The second piece goes nowhere: the source stack keeps its count.
        table.insert(self.calls, "place " .. bag .. ":" .. slot)
        self.held = nil
    end
    local runner = newRunner(api, "bank")
    runner:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 5, split = true } }, 5)
    api:RunTimers()
    test.assertEqual("full", runner:State().status)
    test.assertEqual(2, runner:State().done, "the 2 that topped up the stack went")
end)

test.test("a later piece whose stack stays locked stops on the server, counting the piece that went", function()
    local api = twoStepApi()
    local place, placed = api.Place, 0
    function api:Place(bag, slot)
        placed = placed + 1
        if placed == 1 then
            return place(self, bag, slot)
        end
        table.insert(self.calls, "place " .. bag .. ":" .. slot)
        self.held = nil
        self.sides.bank["-1:1"].locked = true
    end
    local runner = newRunner(api, "bank")
    runner:Run("take", "bank", "bags", { { itemID = 1, bag = -1, slot = 1, count = 5, split = true } }, 5)
    api:RunTimers()
    test.assertEqual("stopped", runner:State().status)
    test.assertEqual("server", runner:State().reason)
    test.assertEqual(2, runner:State().done)
end)

test.test("between the pieces of a Take, bags already past the ceiling stop the run", function()
    local api = twoStepApi()
    local runner = newRunner(api, "bank")
    runner:Run("take", "bank", "bags",
        { { itemID = 1, bag = -1, slot = 1, count = 5, split = true, ceiling = 18 } }, 5)
    -- After the first piece (2), 3 more arrive from elsewhere: 23 > 18 + 2.
    table.insert(api.timers, 2, function()
        api.sides.bags["0:3"] = { itemID = 1, count = 3 }
    end)
    api:RunTimers()
    test.assertEqual("stopped", runner:State().status)
    test.assertEqual("bags changed", runner:State().reason)
    test.assertEqual(2, runner:State().done)
    test.assertEqual(38, api.sides.bank["-1:1"].count, "the rest was not withdrawn")

    -- The runner's own pieces don't trip the ceiling.
    local own = twoStepApi()
    local second = newRunner(own, "bank")
    second:Run("take", "bank", "bags",
        { { itemID = 1, bag = -1, slot = 1, count = 5, split = true, ceiling = 18 } }, 5)
    own:RunTimers()
    test.assertEqual("done", second:State().status)
    test.assertEqual(5, second:State().done)
end)
