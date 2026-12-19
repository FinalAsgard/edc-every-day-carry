local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon(
    "Core/Profiles.lua",
    "Core/Ignores.lua",
    "Core/RowRoutes.lua", "Core/RouteMenus.lua",
    "Core/Persistence.lua",
    "Core/SettingsModel.lua",
    "Core/Requirement.lua",
    "Core/OutlineAllocation.lua",
    "Core/TooltipLine.lua",
    "Core/BankSnapshot.lua",
    "Core/CharacterSnapshot.lua",
    "Adapters/Theme.lua",
    "Adapters/BagScanner.lua",
    "Adapters/BagOverlay.lua",
    "Adapters/TooltipHook.lua",
    "Adapters/BankWatcher.lua"
)
local BankSnapshot = addon.BankSnapshot

local function stubState(requirements, counts)
    return {
        counts = counts or {},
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
