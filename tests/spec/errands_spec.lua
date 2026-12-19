local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon(
    "Core/Profiles.lua",
    "Core/Ignores.lua",
    "Core/RowRoutes.lua", "Core/RouteMenus.lua",
    "Core/SettingsModel.lua",
    "Core/Requirement.lua",
    "Core/ListEditing.lua",
    "Core/EditableList.lua",
    "Core/CarrySummary.lua",
    "Core/ActiveRequirements.lua",
    "Core/CarryState.lua",
    "Core/BankSnapshot.lua",
    "Core/CharacterSnapshot.lua",
    "Core/PlaceJobs.lua",
    "Core/ErrandPlan.lua",
    "Adapters/Theme.lua",
    "Adapters/ItemInfo.lua",
    "Adapters/ItemTooltip.lua",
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
            self.sides[toSide][bag .. ":" .. slot] = { itemID = item.itemID, count = held.count }
        end)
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
    test.assertEqual("", buttonLabels(world), "no bank errands at a merchant")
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
