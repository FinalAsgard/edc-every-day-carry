local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon(
    "Core/Profiles.lua",
    "Core/Ignores.lua",
    "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua",
    "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua",
    "Core/SettingsModel.lua",
    "Core/Requirement.lua",
    "Core/OutlineAllocation.lua",
    "Core/TooltipLine.lua",
    "Core/BankSnapshot.lua",
    "Core/CharacterSnapshot.lua",
    "Core/PlaceJobs.lua",
    "Adapters/Theme.lua",
    "Adapters/BagScanner.lua",
    "Adapters/PlaceWatcher.lua",
    "Adapters/BagOverlay.lua",
    "Adapters/TooltipHook.lua",
    "Adapters/BankWatcher.lua"
)
local BankSnapshot = addon.BankSnapshot

local function stubState(requirements, counts, supplyItems)
    return {
        counts = counts or {},
        SupplyPulseItems = function(_, place)
            return place == "bank" and supplyItems or {}
        end,
        Requirements = function()
            return requirements
        end,
        OnChange = function() end,
    }
end

-- A bag frame of `n` buttons in bag `bag`, as Retail exposes them.
local function bagFrame(environment, bag, n)
    local frame = environment.CreateFrame("Frame")
    frame.Items = {}
    local slot
    for slot = 1, n do
        local button = environment.CreateFrame("Button", nil, frame)
        local id = slot
        button.GetID = function()
            return id
        end
        button.GetBagID = function()
            return bag
        end
        frame.Items[slot] = button
    end
    frame:Show()
    return frame
end

local function overlayWorld()
    local environment = FakeFrames.install({})
    environment.ContainerFrame1 = bagFrame(environment, 0, 4)
    local settings = addon.SettingsModel.Create({})
    local scanner = {
        slots = {
            { bag = 0, slot = 1, itemID = 1, count = 20 },
            { bag = 0, slot = 2, itemID = 1, count = 5 },
            { bag = 0, slot = 3, itemID = 2, count = 3 },
            { bag = 0, slot = 4, itemID = 9, count = 1 },
        },
        OnChange = function() end,
    }
    local overlay = addon.BagOverlay.Create({
        environment = environment,
        settings = settings,
        state = stubState({ [1] = { min = 20, max = 20 }, [2] = { min = 10, max = 10 } }),
        scanner = scanner,
    })
    overlay:Start()
    return { environment = environment, overlay = overlay, settings = settings,
        buttons = environment.ContainerFrame1.Items }
end

local function shownOverlay(button)
    return button.edcOverlay ~= nil and button.edcOverlay:IsShown()
end

test.test("bag buttons get gold, red and blue outlines with − and + markers; untracked none", function()
    local world = overlayWorld()
    local buttons = world.buttons
    test.assertTrue(shownOverlay(buttons[1]), "kept stack")
    test.assertEqual(nil, buttons[1].edcOverlay.marker.text ~= "" and buttons[1].edcOverlay.marker.text or nil)
    test.assertEqual("−", buttons[2].edcOverlay.marker.text, "the excess 5")
    test.assertEqual("+", buttons[3].edcOverlay.marker.text, "short")
    test.assertFalse(shownOverlay(buttons[4]), "untracked: no outline")
end)

test.test("Corner markers off hides the markers; Bag outlines off hides everything", function()
    local world = overlayWorld()
    world.settings:Set("cornerMarkers", false)
    world.overlay:Refresh()
    test.assertTrue(shownOverlay(world.buttons[2]))
    test.assertFalse(world.buttons[2].edcOverlay.marker:IsShown())
    world.settings:Set("bagOutlines", false)
    world.overlay:Refresh()
    test.assertFalse(shownOverlay(world.buttons[1]))
    test.assertFalse(shownOverlay(world.buttons[2]))
    test.assertContains(world.overlay:ProbeLines()[1], "setting false")
end)

test.test("the tooltip hook uses TooltipDataProcessor when present and adds the line", function()
    local postCall
    local environment = FakeFrames.install({
        Enum = { TooltipDataType = { Item = 0 } },
        TooltipDataProcessor = {
            AddTooltipPostCall = function(_, callback)
                postCall = callback
            end,
        },
    })
    local hook = addon.TooltipHook.Create({
        environment = environment,
        state = stubState({ [7] = { min = 20, max = 20, minSource = "Base" } }, { [7] = 5 }),
        bankCount = function()
            return 40
        end,
    })
    hook:Start()
    local added = {}
    local tooltip = { AddLine = function(_, line)
        table.insert(added, line)
    end }
    postCall(tooltip, { id = 7 })
    postCall(tooltip, { id = 8 })
    test.assertEqual(1, #added, "untracked items get no line")
    test.assertEqual("EDC: 5 / 20 · 15 short (Base) · 40 in bank", added[1])
    test.assertContains(hook:ProbeLines()[1], "TooltipDataProcessor")
end)

test.test("without the processor it hooks OnTooltipSetItem and reads the link", function()
    local scripts = {}
    local environment = FakeFrames.install({})
    environment.GameTooltip = {
        HookScript = function(_, name, fn)
            scripts[name] = fn
        end,
    }
    local hook = addon.TooltipHook.Create({
        environment = environment,
        state = stubState({ [7] = { min = 0, max = 5, maxSource = "Raid" } }, { [7] = 2 }),
    })
    hook:Start()
    local added = {}
    scripts.OnTooltipSetItem({
        GetItem = function()
            return "Thing", "|cff|Hitem:7::::|h[Thing]|h|r"
        end,
        AddLine = function(_, line)
            table.insert(added, line)
        end,
        Show = function() end,
    })
    test.assertEqual("EDC: Limit 5 (Raid)", added[1])
    test.assertEqual("OnTooltipSetItem", hook.how)
end)

test.test("BankSnapshot: no snapshot, zero, partial, covering, re-recording, age", function()
    local bank = {}
    test.assertEqual(nil, BankSnapshot.Hint(bank, 1, 10), "never seen: no hint")
    test.assertEqual(nil, BankSnapshot.Count(bank, 1))
    BankSnapshot.Record(bank, { [1] = 4, [2] = 30, [3] = 0 }, 1000)
    test.assertEqual(0, BankSnapshot.Count(bank, 3))
    test.assertEqual(nil, BankSnapshot.Hint(bank, 3, 10), "zero: no hint")
    test.assertEqual("(4 in bank)", BankSnapshot.Hint(bank, 1, 10))
    test.assertEqual("(30 in bank ✓)", BankSnapshot.Hint(bank, 2, 10))
    BankSnapshot.Record(bank, { [1] = 12 }, 2000)
    test.assertEqual("(12 in bank ✓)", BankSnapshot.Hint(bank, 1, 10))
    test.assertEqual(nil, BankSnapshot.Hint(bank, 2, 10), "re-recording replaces the old counts")
    test.assertEqual("Bank seen just now", BankSnapshot.AgeText(bank, 2030))
    test.assertEqual("Bank seen 5 min ago", BankSnapshot.AgeText(bank, 2300))
    test.assertEqual("Bank seen 3 h ago", BankSnapshot.AgeText(bank, 2000 + 3 * 3600))
    test.assertEqual("Bank seen 2 days ago", BankSnapshot.AgeText(bank, 2000 + 2 * 86400))
end)

test.test("BankWatcher records on opening and while open, never when closed", function()
    local slots = { [-1] = { { itemID = 1, stackCount = 20 } }, [6] = { { itemID = 1, stackCount = 5 } },
        [-3] = { { itemID = 2, stackCount = 7 } } }
    local environment = FakeFrames.install({
        BANK_CONTAINER = -1,
        REAGENTBANK_CONTAINER = -3,
        NUM_BAG_SLOTS = 4,
        NUM_BANKBAGSLOTS = 1,
        NUM_REAGENTBAG_SLOTS = 1,
        C_Container = {
            GetContainerNumSlots = function(bag)
                return slots[bag] and #slots[bag] or 0
            end,
            GetContainerItemInfo = function(bag, slot)
                return slots[bag] and slots[bag][slot] or nil
            end,
        },
    })
    local bank, changes = {}, 0
    local clock = 500
    local watcher = addon.BankWatcher.Create({ environment = environment, bank = bank, now = function()
        return clock
    end, onChange = function()
        changes = changes + 1
    end })
    watcher:OnEvent("PLAYERBANKSLOTS_CHANGED")
    test.assertFalse(BankSnapshot.Seen(bank), "closed: nothing recorded")
    watcher:OnEvent("BANKFRAME_OPENED")
    test.assertEqual(25, BankSnapshot.Count(bank, 1), "main slots and the bank bag")
    test.assertEqual(7, BankSnapshot.Count(bank, 2), "reagent bank")
    test.assertEqual(500, bank.seenAt)
    slots[-1][1].stackCount = 10
    clock = 600
    watcher:OnEvent("PLAYERBANKSLOTS_CHANGED")
    test.assertEqual(15, BankSnapshot.Count(bank, 1), "changes while open update it")
    watcher:OnEvent("BANKFRAME_CLOSED")
    slots[-1][1].stackCount = 1
    watcher:OnEvent("BAG_UPDATE")
    test.assertEqual(15, BankSnapshot.Count(bank, 1))
    test.assertEqual(2, changes)
    test.assertContains(watcher:ProbeLines()[1], "containers -1, 6, -3")
end)

test.test("in the bank, stacks of items you need more of get the gold outline", function()
    local bankSlots = { { itemID = 1, stackCount = 10 }, { itemID = 3, stackCount = 5 }, { itemID = 2, stackCount = 4 } }
    local environment = FakeFrames.install({
        BANK_CONTAINER = -1,
        C_Container = {
            GetContainerNumSlots = function()
                return 0
            end,
            GetContainerItemInfo = function(bag, slot)
                return bag == -1 and bankSlots[slot] or nil
            end,
        },
    })
    environment.BankFrame = environment.CreateFrame("Frame")
    environment.BankFrame:Show()
    local slot
    for slot = 1, 3 do
        local button = environment.CreateFrame("Button", nil, environment.BankFrame)
        local id = slot
        button.GetID = function()
            return id
        end
        environment["BankFrameItem" .. slot] = button
    end
    local overlay = addon.BagOverlay.Create({
        environment = environment,
        settings = addon.SettingsModel.Create({}),
        -- Item 1 short (5 of 20), item 2 on target, item 3 untracked.
        state = stubState({ [1] = { min = 20, max = 20 }, [2] = { min = 2, max = 2 } }, { [1] = 5, [2] = 2 }),
        scanner = addon.BagScanner.Create(environment),
    })
    overlay:Start()
    test.assertTrue(shownOverlay(environment.BankFrameItem1), "needed: outlined")
    test.assertEqual(">", environment.BankFrameItem1.edcOverlay.marker.text, "move it over")
    local gold, color = addon.Theme.COLORS.outlineGold, environment.BankFrameItem1.edcOverlay.edges[1].color
    local part
    for part = 1, 3 do
        test.assertEqual(gold[part], color[part], "gold, every part: something to change")
    end
    test.assertFalse(shownOverlay(environment.BankFrameItem2), "untracked")
    test.assertFalse(shownOverlay(environment.BankFrameItem3), "already on target")
    test.assertContains(overlay:ProbeLines()[1], "bank stacks outlined 1")
end)

test.test("a pool-style enumerator (button, true), as Retail's bank panel gives, works", function()
    local environment = FakeFrames.install({})
    local panel = environment.CreateFrame("Frame")
    local pooled = { environment.CreateFrame("Button", nil, panel), environment.CreateFrame("Button", nil, panel) }
    panel.EnumerateValidItems = function()
        local index = 0
        return function()
            index = index + 1
            if pooled[index] ~= nil then
                return pooled[index], true
            end
        end
    end
    local overlay = addon.BagOverlay.Create({
        environment = environment,
        settings = addon.SettingsModel.Create({}),
        state = stubState({}),
        scanner = { OnChange = function() end },
    })
    local buttons = overlay:Buttons(panel)
    test.assertEqual(2, #buttons)
    test.assertTrue(buttons[1] == pooled[1])
end)

test.test("outlines are drawn only while the button or window is on screen", function()
    local world = overlayWorld()
    local present = false
    world.overlay.active = function()
        return present
    end
    world.overlay:Refresh()
    test.assertFalse(shownOverlay(world.buttons[1]), "no button, no window: no outlines")
    test.assertFalse(shownOverlay(world.buttons[2]))
    present = true
    world.overlay:Refresh()
    test.assertTrue(shownOverlay(world.buttons[1]), "ready stacks too, while the button shows")
    test.assertTrue(shownOverlay(world.buttons[2]))
end)

test.test("CharacterSnapshot: record, unseen counts zero, age text, stock and the source line", function()
    local CharacterSnapshot = addon.CharacterSnapshot
    local bags = {}
    test.assertFalse(CharacterSnapshot.Seen(bags))
    test.assertEqual(0, CharacterSnapshot.Count(bags, 1), "never seen: zero")
    test.assertEqual(nil, CharacterSnapshot.AgeText(bags, 5000))

    CharacterSnapshot.Record(bags, { [1] = 10, [2] = 0 }, 1000)
    test.assertTrue(CharacterSnapshot.Seen(bags))
    test.assertEqual(10, CharacterSnapshot.Count(bags, 1))
    test.assertEqual(0, CharacterSnapshot.Count(bags, 2))
    test.assertEqual(0, CharacterSnapshot.Count(bags, 3))
    test.assertEqual("Seen 1 h ago", CharacterSnapshot.AgeText(bags, 4600))
    test.assertEqual("Bank seen 1 h ago", BankSnapshot.AgeText({ seenAt = 1000, counts = {} }, 4600),
        "the same format as the bank's")

    CharacterSnapshot.Record(bags, { [3] = 4 }, 2000)
    test.assertEqual(0, CharacterSnapshot.Count(bags, 1), "re-recording replaces the snapshot")

    local record = { bank = {}, bags = bags }
    BankSnapshot.Record(record.bank, { [3] = 2 }, 2000)
    local inBank, onHand = CharacterSnapshot.Stock(record, 3)
    test.assertEqual(2, inBank)
    test.assertEqual(4, onHand)
    inBank, onHand = CharacterSnapshot.Stock(nil, 3)
    test.assertEqual(0, inBank, "a character with no record counts zero")
    test.assertEqual(0, onHand)
    test.assertEqual("Thrall · 2 in bank, 10 on hand", CharacterSnapshot.SourceText("Thrall", 2, 10))
end)

-- A stand-in PlaceWatcher: `place` is the open town window.
local function stubPlaces(place)
    local places = { place = place, listeners = {} }
    function places:Place()
        return self.place
    end
    function places:OnChange(listener)
        table.insert(self.listeners, listener)
    end
    function places:Set(value)
        self.place = value
        local index
        for index = 1, #self.listeners do
            self.listeners[index](value)
        end
    end
    return places
end

test.test("the place watcher tracks each town window opening and closing, one at a time", function()
    local environment = FakeFrames.install({})
    local watcher = addon.PlaceWatcher.Create(environment)
    local seen = {}
    watcher:OnChange(function(place, previous)
        table.insert(seen, tostring(previous) .. ">" .. tostring(place))
    end)
    watcher:Start()
    local frame = watcher.frame
    local function fire(event, ...)
        frame.scripts.OnEvent(frame, event, ...)
    end

    fire("BANKFRAME_OPENED")
    test.assertEqual("bank", watcher:Place())
    fire("MERCHANT_CLOSED")
    test.assertEqual("bank", watcher:Place(), "closing another window changes nothing")
    fire("BANKFRAME_CLOSED")
    test.assertEqual(nil, watcher:Place())
    fire("MERCHANT_SHOW")
    fire("MERCHANT_CLOSED")
    fire("MAIL_SHOW")
    fire("MAIL_CLOSED")
    fire("AUCTION_HOUSE_SHOW")
    test.assertEqual("auction", watcher:Place())
    fire("AUCTION_HOUSE_CLOSED")
    test.assertEqual("nil>bank,bank>nil,nil>merchant,merchant>nil,nil>mailbox,mailbox>nil,nil>auction,auction>nil",
        table.concat(seen, ","))
    test.assertTrue(frame.events.BANKFRAME_OPENED, "registered")
end)

test.test("on Retail the interaction manager's events name the place too", function()
    local environment = FakeFrames.install({
        Enum = { PlayerInteractionType = { Banker = 8, Merchant = 5, MailInfo = 17, Auctioneer = 21 } },
    })
    local watcher = addon.PlaceWatcher.Create(environment)
    watcher:Start()
    watcher:OnEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 17)
    test.assertEqual("mailbox", watcher:Place())
    watcher:OnEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 99)
    test.assertEqual("mailbox", watcher:Place(), "an interaction EDC doesn't follow changes nothing")
    watcher:OnEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17)
    test.assertEqual(nil, watcher:Place())
end)

test.test("the place watcher knows what the open merchant sells", function()
    local environment = FakeFrames.install({
        GetMerchantNumItems = function()
            return 2
        end,
        GetMerchantItemID = function(index)
            return ({ 100, 200 })[index]
        end,
    })
    local watcher = addon.PlaceWatcher.Create(environment)
    test.assertFalse(watcher:Sells(100), "no merchant open")
    watcher:OnEvent("MERCHANT_SHOW")
    test.assertTrue(watcher:Sells(200))
    test.assertFalse(watcher:Sells(300))
end)

-- An overlay world where item 1's extra (bag 0 slot 2) has action
-- `action` and the open window is `place`.
local function pulseWorld(place, action)
    local world = overlayWorld()
    local places = stubPlaces(place)
    local state = stubState({ [1] = { min = 20, max = 20 }, [2] = { min = 10, max = 10 } })
    state.PulseItems = function(_, at)
        return addon.PlaceJobs.PulseItems(at, { [1] = {} }, function()
            return action
        end)
    end
    local overlay = addon.BagOverlay.Create({
        environment = world.environment,
        settings = world.settings,
        state = state,
        scanner = world.overlay.scanner,
        places = places,
    })
    overlay:Start()
    world.overlay, world.places = overlay, places
    return world
end

test.test("the red extras pulse while the window that handles them is open, and stop when it closes", function()
    local world = pulseWorld("merchant", "vendor")
    local extra = world.buttons[2].edcOverlay
    test.assertTrue(world.overlay.pulsing[extra], "Vendor extras pulse at a merchant")
    test.assertEqual(nil, world.overlay.pulsing[world.buttons[1].edcOverlay], "the kept stack doesn't")
    world.overlay:Pulse(1.2)
    test.assertEqual(addon.BagOverlay.PULSE_MIN, extra:GetAlpha(), "half a breath in: faintest")
    world.overlay:Pulse(1.2)
    test.assertEqual(addon.BagOverlay.PULSE_MAX, extra:GetAlpha(), "a full 2.4 s breath")
    test.assertContains(world.overlay:ProbeLines()[1], "place merchant, pulsing 1")

    world.places:Set(nil)
    world.overlay:Refresh()
    test.assertEqual(nil, world.overlay.pulsing[extra])
    test.assertEqual(1, extra:GetAlpha(), "back to a plain red outline")
end)

test.test("extras for another window, and Craft or Destroy extras, never pulse", function()
    test.assertEqual(nil, next(pulseWorld("bank", "vendor").overlay.pulsing), "Vendor extras wait for a merchant")
    test.assertEqual(nil, next(pulseWorld("bank", "craft").overlay.pulsing))
    test.assertEqual(nil, next(pulseWorld("merchant", "destroy").overlay.pulsing))
    local bank = pulseWorld("bank", "bank")
    test.assertTrue(bank.overlay.pulsing[bank.buttons[2].edcOverlay], "Bank extras pulse at the bank")
    local mail = pulseWorld("mailbox", "mail")
    test.assertTrue(mail.overlay.pulsing[mail.buttons[2].edcOverlay])
    local ah = pulseWorld("auction", "ah")
    test.assertTrue(ah.overlay.pulsing[ah.buttons[2].edcOverlay], "AH extras glow at the Auction House")
end)

test.test("at the bank, the bank's stacks of short items pulse inside the bank frame", function()
    local bankSlots = { { itemID = 1, stackCount = 10 } }
    local environment = FakeFrames.install({
        BANK_CONTAINER = -1,
        C_Container = {
            GetContainerNumSlots = function()
                return 0
            end,
            GetContainerItemInfo = function(bag, slot)
                return bag == -1 and bankSlots[slot] or nil
            end,
        },
    })
    environment.BankFrame = environment.CreateFrame("Frame")
    environment.BankFrame:Show()
    local button = environment.CreateFrame("Button", nil, environment.BankFrame)
    button.GetID = function()
        return 1
    end
    environment.BankFrameItem1 = button
    local places = stubPlaces("bank")
    local state = stubState({ [1] = { min = 20, max = 20 } }, { [1] = 5 })
    state.PulseItems = function()
        return {}
    end
    local overlay = addon.BagOverlay.Create({
        environment = environment,
        settings = addon.SettingsModel.Create({}),
        state = state,
        scanner = addon.BagScanner.Create(environment),
        places = places,
    })
    overlay:Start()
    test.assertTrue(shownOverlay(button))
    test.assertTrue(overlay.pulsing[button.edcOverlay], "short and in the bank: it pulses")
end)

-- A bank with item 1 in slot 1; item 1 isn't short (nothing required), so
-- only Supply can make it glow. `supplyItems`: what the state reports.
local function supplyBank(place, supplyItems)
    local environment = FakeFrames.install({
        BANK_CONTAINER = -1,
        C_Container = {
            GetContainerNumSlots = function()
                return 0
            end,
            GetContainerItemInfo = function(bag, slot)
                return bag == -1 and slot == 1 and { itemID = 1, stackCount = 10 } or nil
            end,
        },
    })
    environment.BankFrame = environment.CreateFrame("Frame")
    environment.BankFrame:Show()
    local button = environment.CreateFrame("Button", nil, environment.BankFrame)
    button.GetID = function()
        return 1
    end
    environment.BankFrameItem1 = button
    local state = stubState({}, {}, supplyItems)
    state.PulseItems = function()
        return {}
    end
    local overlay = addon.BagOverlay.Create({
        environment = environment,
        settings = addon.SettingsModel.Create({}),
        state = state,
        scanner = addon.BagScanner.Create(environment),
        places = stubPlaces(place),
    })
    overlay:Start()
    return overlay, button
end

test.test("at the bank, a stack Supply will withdraw glows and pulses like a short item", function()
    local overlay, button = supplyBank("bank", { [1] = true })
    test.assertTrue(shownOverlay(button), "the Supply item's bank stack is outlined")
    test.assertTrue(overlay.pulsing[button.edcOverlay], "and it pulses")
    test.assertEqual(1, overlay.bankOutlined)
end)

test.test("a bank stack Supply doesn't need stays plain", function()
    local overlay, button = supplyBank("bank", { [2] = true })
    test.assertFalse(shownOverlay(button))
    test.assertEqual(nil, overlay.pulsing[button.edcOverlay])
    test.assertEqual(0, overlay.bankOutlined)
end)

test.test("Supply withdrawals don't glow bank stacks when the bank isn't the open window", function()
    local overlay, button = supplyBank("mailbox", { [1] = true })
    test.assertFalse(shownOverlay(button))
    test.assertEqual(0, overlay.bankOutlined)
end)

test.test("a stored item split across two bank containers is colored by its whole bank count whichever tab is shown", function()
    local contents = {
        [6] = { { itemID = 100, stackCount = 12 } },
        [7] = { { itemID = 100, stackCount = 12 } },
    }
    local environment = FakeFrames.install({
        C_Container = {
            GetContainerNumSlots = function(bag)
                return contents[bag] ~= nil and #contents[bag] or 0
            end,
            GetContainerItemInfo = function(bag, slot)
                return contents[bag] ~= nil and contents[bag][slot] or nil
            end,
        },
    })
    local function tab(bag)
        local panel = bagFrame(environment, bag, 1)
        panel.Items[1].GetBankTabID = function()
            return bag
        end
        return panel
    end
    environment.BankPanel = tab(6)
    local second = tab(7)
    local overlay = addon.BagOverlay.Create({
        environment = environment,
        settings = addon.SettingsModel.Create({}),
        state = {
            counts = {},
            Storage = function()
                return { [100] = 20 }
            end,
            Summary = function()
                return { bankDraws = {} }
            end,
            SupplyPulseItems = function()
                return {}
            end,
            PulseItems = function()
                return {}
            end,
            Requirements = function()
                return {}
            end,
            OnChange = function() end,
        },
        scanner = addon.BagScanner.Create(environment),
        bankContainers = function()
            return { 6, 7 }
        end,
    })
    local function edge(button)
        return button.edcOverlay ~= nil and button.edcOverlay:IsShown() and button.edcOverlay.edges[1].color or nil
    end
    local red = addon.Theme.COLORS.outlineRed
    overlay:Refresh()
    test.assertEqual(nil, edge(environment.BankPanel.Items[1]), "tab 6 holds 12 of 24: not low, and its stack fits the keep amount")
    -- The other tab shown instead: the over-amount stack is the same one.
    environment.BankPanel = second
    overlay:Refresh()
    local color = edge(second.Items[1])
    test.assertTrue(color ~= nil, "tab 7 is outlined")
    local index
    for index = 1, 3 do
        test.assertEqual(red[index], color[index], "red: the bank holds 24 against a keep of 20")
    end
    -- Under the keep amount across both tabs: gold on whichever is shown.
    contents[7][1].stackCount = 4
    overlay:Refresh()
    local gold = addon.Theme.COLORS.outlineGold
    color = edge(second.Items[1])
    for index = 1, 3 do
        test.assertEqual(gold[index], color[index], "16 of 20 across both tabs is gold")
    end
end)

test.test("an item on its way to the bank pulses on every stack, not only the red ones", function()
    local world = pulseWorld("bank", "vendor")
    world.overlay.state.PulseItems = function()
        return { [1] = "stored" }
    end
    world.overlay:Refresh()
    test.assertTrue(world.overlay.pulsing[world.buttons[1].edcOverlay], "the kept stack too")
    test.assertTrue(world.overlay.pulsing[world.buttons[2].edcOverlay])
end)
