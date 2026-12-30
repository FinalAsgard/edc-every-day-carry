local test = require("tests.test_helper")

local addon = test.newAddon("Core/Probe.lua", "Adapters/Probes.lua")
local Probes = addon.Probes

-- Probes only read: any write to the client's globals fails the test.
local function readOnly(environment)
    return setmetatable(environment, {
        __newindex = function(_, key)
            error("a probe wrote " .. tostring(key))
        end,
    })
end

local function joined(lines)
    return table.concat(lines, "\n")
end

local function frame(fields)
    fields = fields or {}
    local object = fields
    object.GetName = object.GetName or function()
        return fields.name
    end
    object.IsShown = object.IsShown or function()
        return fields.shown
    end
    object.GetID = object.GetID or function()
        return fields.id
    end
    object.GetWidth = function()
        return 37
    end
    object.GetHeight = function()
        return 37
    end
    return object
end

local function retailBags()
    local items = {
        [0] = { [1] = { itemID = 2136, stackCount = 20, quality = 1, hyperlink = "[Conjured Purified Water]" } },
        [5] = { [2] = { itemID = 190320, stackCount = 5, quality = 2, hyperlink = "[Resonant Crystal]" } },
    }
    return {
        NUM_BAG_SLOTS = 4,
        Enum = { BagIndex = { ReagentBag = 5, Bank = -1 }, TooltipDataType = { Item = 0 } },
        C_Container = {
            GetContainerNumSlots = function(bag)
                return bag == 0 and 16 or (bag == 5 and 32 or 0)
            end,
            GetContainerItemInfo = function(bag, slot)
                return items[bag] and items[bag][slot]
            end,
        },
    }
end

test.test("every probe runs on a client that has none of the APIs", function()
    local environment = readOnly({})
    local name, run
    for name, run in pairs({ Bags = Probes.Bags, Rest = Probes.Rest, Auras = Probes.Auras, BagFrames = Probes.BagFrames,
        Tooltip = Probes.Tooltip, Bank = Probes.Bank,
        TradeSkill = Probes.TradeSkill }) do
        local ok, lines = pcall(run, environment)
        test.assertTrue(ok, name .. " ran: " .. tostring(lines))
        test.assertTrue(#lines > 0, name .. " printed something")
    end
    test.assertContains(joined(Probes.Bags(environment)), "Container API: missing")
    test.assertContains(joined(Probes.Rest(environment)), "IsResting: missing")
    test.assertContains(joined(Probes.Auras(environment)), "Aura API: missing")
    test.assertContains(joined(Probes.Tooltip(environment)), "GameTooltip: missing")
    test.assertContains(joined(Probes.TradeSkill(environment)), "C_TradeSkillUI: missing")
    test.assertContains(joined(Probes.BagFrames(environment)), "No bag frame is open")
end)

test.test("auras lists the player's buffs with spell ID and icon, through either API", function()
    local buffs = {
        { name = "Resting", spellId = 1234, icon = 5678, duration = 0, sourceUnit = "player" },
        { name = "Power Word: Fortitude", spellId = 1243, icon = 135987, duration = 1800, sourceUnit = "party1" },
    }
    local modern = joined(Probes.Auras(readOnly({
        C_UnitAuras = { GetAuraDataByIndex = function(unit, index, filter)
            return unit == "player" and filter == "HELPFUL" and buffs[index] or nil
        end },
        IsResting = function() return true end,
    })))
    test.assertContains(modern, "Aura API: C_UnitAuras.GetAuraDataByIndex")
    test.assertContains(modern, "1. Resting (spell 1234, icon 5678, duration none, from player)")
    test.assertContains(modern, "2. Power Word: Fortitude (spell 1243, icon 135987, duration 1800, from party1)")
    test.assertContains(modern, "IsResting: true")

    local legacy = joined(Probes.Auras(readOnly({
        UnitBuff = function(unit, index)
            local buff = buffs[index]
            if buff == nil then
                return nil
            end
            return buff.name, buff.icon, 0, nil, buff.duration, 0, buff.sourceUnit, false, false, buff.spellId
        end,
    })))
    test.assertContains(legacy, "Aura API: UnitBuff")
    test.assertContains(legacy, "1. Resting (spell 1234, icon 5678")

    local none = joined(Probes.Auras(readOnly({ UnitBuff = function() return nil end })))
    test.assertContains(none, "No buffs found.")
end)

test.test("bags reports C_Container slots, used slots, the reagent bag and the item fields", function()
    local lines = joined(Probes.Bags(readOnly(retailBags())))

    test.assertContains(lines, "Container API: C_Container")
    test.assertContains(lines, "Backpack (0): 16 slots, 1 used; first: [Conjured Purified Water] x20 (itemID 2136, quality 1)")
    test.assertContains(lines, "Bag 1 (1): 0 slots")
    test.assertContains(lines, "Reagent bag (5): 32 slots, 1 used; first: [Resonant Crystal] x5")
    test.assertContains(lines, "Item info fields: hyperlink, itemID, quality, stackCount")
end)

test.test("bags describes the item on the cursor", function()
    local environment = retailBags()
    environment.GetCursorInfo = function()
        return "item", 2136, "[Conjured Purified Water]"
    end
    environment.C_Item = {
        GetItemInfo = function()
            return "Conjured Purified Water", nil, 1, 5, 1, "Consumable", "Food & Drink", 20, "", 132794, 0, 0, 5
        end,
        GetItemCount = function(_, includeBank, _, includeReagentBank)
            if includeReagentBank then
                return 60
            end
            return includeBank and 58 or 20
        end,
    }
    environment.C_TradeSkillUI = {
        GetItemReagentQualityByItemInfo = function()
            return nil
        end,
    }

    local lines = joined(Probes.Bags(readOnly(environment)))

    test.assertContains(lines, "Cursor: item 2136 [Conjured Purified Water]")
    test.assertContains(lines, "GetItemInfo (C_Item): name Conjured Purified Water, quality 1, type Consumable/Food & Drink, classID 0/5, max stack 20")
    test.assertContains(lines, "GetItemCount: bags 20, with bank 58, with bank and reagent bank 60")
    test.assertContains(lines, "Reagent quality: nil, crafted quality: nil")
end)

test.test("bags falls back to the legacy container globals", function()
    local environment = readOnly({
        GetContainerNumSlots = function(bag)
            return bag == 0 and 16 or 0
        end,
        GetContainerItemInfo = function(bag, slot)
            if bag == 0 and slot == 3 then
                return 134400, 4, false, 1, false, false, "[Roasted Quail]", false, false, 8952
            end
        end,
        GetCursorInfo = function()
            return nil
        end,
    })

    local lines = joined(Probes.Bags(environment))

    test.assertContains(lines, "Container API: legacy globals")
    test.assertContains(lines, "Backpack (0): 16 slots, 1 used; first: [Roasted Quail] x4 (itemID 8952, quality 1)")
    test.assertContains(lines, "pick up an item from a bag")
end)

test.test("a slot that can't be read isn't reported as empty", function()
    local missing = retailBags()
    missing.C_Container.GetContainerItemInfo = nil
    test.assertContains(joined(Probes.Bags(readOnly(missing))),
        "Backpack (0): 16 slots, occupancy unavailable (C_Container.GetContainerItemInfo is missing)")

    local failing = retailBags()
    failing.C_Container.GetContainerItemInfo = function()
        error("boom")
    end
    test.assertContains(joined(Probes.Bags(readOnly(failing))), "occupancy unavailable (GetContainerItemInfo failed: ")

    local legacy = readOnly({
        GetContainerNumSlots = function()
            return 8
        end,
    })
    test.assertContains(joined(Probes.Bags(legacy)), "Backpack (0): 8 slots, occupancy unavailable (GetContainerItemInfo is missing)")
end)

test.test("rest reports resting, zone and combat, and which events exist", function()
    local lines = joined(Probes.Rest(readOnly({
        IsResting = function()
            return true
        end,
        GetRealZoneText = function()
            return "Stormwind City"
        end,
        GetSubZoneText = function()
            return "The Gilded Rose"
        end,
        GetBindLocation = function()
            return "Stormwind City"
        end,
        IsInInstance = function()
            return false, "none"
        end,
        UnitAffectingCombat = function()
            return false
        end,
        InCombatLockdown = function()
            return false
        end,
        C_EventUtils = {
            IsEventValid = function(event)
                return event ~= "ZONE_CHANGED"
            end,
        },
    })))

    test.assertContains(lines, "IsResting: true")
    test.assertContains(lines, "Zone: Stormwind City, subzone: The Gilded Rose, bind location: Stormwind City")
    test.assertContains(lines, "In instance: false (none)")
    test.assertContains(lines, "PLAYER_UPDATE_RESTING=yes, ZONE_CHANGED=no")
end)

test.test("events are unknown without C_EventUtils", function()
    test.assertContains(joined(Probes.Rest(readOnly({}))), "PLAYER_UPDATE_RESTING=unknown")
end)

test.test("bagframes lists open bag windows and their item buttons", function()
    local bag = frame({ name = "ContainerFrame1", shown = true, id = 0 })
    local button = frame({ name = "ContainerFrame1Item1", id = 4, IconBorder = {} })
    button.GetParent = function()
        return bag
    end
    local lines = joined(Probes.BagFrames(readOnly({
        ContainerFrame1 = bag,
        ContainerFrame1Item1 = button,
        ContainerFrame2 = frame({ name = "ContainerFrame2", shown = false }),
        C_AddOns = {
            IsAddOnLoaded = function(name)
                return name == "Bagnon"
            end,
        },
    })))

    test.assertContains(lines, "ContainerFrameCombinedBags: missing")
    test.assertContains(lines, "Open: ContainerFrame1 (ID 0), buttons via named ContainerFrame1ItemN, first 1:")
    test.assertContains(lines, "ContainerFrame1Item1: bag 0, slot 4, IconBorder yes, size 37x37")
    test.assertEqual(nil, string.find(lines, "ContainerFrame2", 1, true), "a closed bag is skipped")
    test.assertContains(lines, "Bag add-ons loaded: Bagnon")
end)

test.test("bagframes uses the combined bag's item enumerator", function()
    local button = frame({ name = "ContainerFrame1Item7", id = 2 })
    button.GetBagID = function()
        return 3
    end
    local combined = frame({ name = "ContainerFrameCombinedBags", shown = true })
    combined.EnumerateValidItems = function()
        return ipairs({ button })
    end

    local lines = joined(Probes.BagFrames(readOnly({ ContainerFrameCombinedBags = combined })))

    test.assertContains(lines, "Open: ContainerFrameCombinedBags (ID nil), buttons via EnumerateValidItems, first 1:")
    test.assertContains(lines, "ContainerFrame1Item7: bag 3, slot 2")
end)

test.test("tooltip reports the hovered item and the hook APIs", function()
    local tooltip = frame({ name = "GameTooltip", shown = true })
    tooltip.GetItem = function()
        return "Conjured Water", "[Conjured Water]"
    end
    tooltip.GetOwner = function()
        return frame({ name = "ContainerFrame1Item1" })
    end
    tooltip.NumLines = function()
        return 4
    end
    tooltip.HasScript = function()
        return false
    end
    tooltip.GetTooltipData = function()
        return { type = 0, id = 5350 }
    end

    local lines = joined(Probes.Tooltip(readOnly({
        GameTooltip = tooltip,
        TooltipDataProcessor = { AddTooltipPostCall = function() end },
        Enum = { TooltipDataType = { Item = 0 } },
        hooksecurefunc = function() end,
    })))

    test.assertContains(lines, "GameTooltip shown: true, owner ContainerFrame1Item1, lines 4")
    test.assertContains(lines, "GetItem: Conjured Water [Conjured Water]")
    test.assertContains(lines, "TooltipDataProcessor: yes, AddTooltipPostCall yes, Enum.TooltipDataType.Item: 0")
    test.assertContains(lines, "OnTooltipSetItem script: false, GetTooltipData: yes, hooksecurefunc: yes")
    test.assertContains(lines, "Tooltip data: type 0, id 5350, fields id, type")
end)

test.test("bank reports its containers and asks for the bank to be open", function()
    local environment = retailBags()
    environment.BANK_CONTAINER = -1
    environment.NUM_BANKBAGSLOTS = 1
    environment.NUM_REAGENTBAG_SLOTS = 1
    environment.BankFrame = frame({ name = "BankFrame", shown = false })
    environment.C_Container.GetContainerNumSlots = function(bag)
        return bag == -1 and 28 or (bag == 6 and 20 or 0)
    end

    local lines = joined(Probes.Bank(readOnly(environment)))

    test.assertContains(lines, "BankFrame: present, shown false, C_Bank: missing")
    test.assertContains(lines, "BANK_CONTAINER: -1, NUM_BANKBAGSLOTS: 1")
    test.assertContains(lines, "Bank (-1): 28 slots, 0 used")
    test.assertContains(lines, "Bank bag 1 (6): 20 slots, 0 used")
    test.assertContains(lines, "Open the bank and run this again")
end)

test.test("item reports the quality rank of items the character doesn't own", function()
    local ranks = { [210930] = 1, [210931] = 2, [210932] = 3 }
    local environment = readOnly({
        C_Item = {
            GetItemInfo = function(id)
                return "Bismuth", nil, 1, 1, 1, "Tradeskill", "Metal & Stone", 1000, "", 1, 0, 7, 7
            end,
            GetItemCount = function()
                return 0
            end,
        },
        C_TradeSkillUI = {
            GetItemReagentQualityByItemInfo = function(id)
                return ranks[id]
            end,
        },
    })

    local lines = joined(Probes.Item(environment, " 210930, 210931 210932 "))

    test.assertContains(lines, "Item 210930:\n  GetItemInfo (C_Item): name Bismuth")
    test.assertContains(lines, "Item 210931:")
    test.assertContains(lines, "Reagent quality: 3, crafted quality: nil")
    test.assertContains(lines, "GetItemCount: bags 0")
end)

test.test("item takes shift-clicked links and explains itself with no arguments", function()
    local seen
    local environment = readOnly({
        C_TradeSkillUI = {
            GetItemReagentQualityByItemInfo = function(item)
                seen = item
                return 2
            end,
        },
    })
    local link = "|cff1eff00|Hitem:210931::::::::80|h[Bismuth]|h|r"

    local lines = joined(Probes.Item(environment, link))

    test.assertEqual("|Hitem:210931::::::::80|h[Bismuth]|h", seen)
    test.assertContains(lines, "Reagent quality: 2")
    test.assertContains(lines, "(The client may not have this item cached yet")
    test.assertContains(joined(Probes.Item(environment, "")), "Give one or more item IDs")
end)

test.test("RegisterAll adds the issue's five topics, auras, then item", function()
    local probe = addon.Probe.Create()
    Probes.RegisterAll(probe, readOnly({}))

    test.assertEqual("bags,rest,auras,bagframes,tooltip,bank,errands,mail,tradeskill,item", table.concat(probe.order, ","))
    local lines = probe:Lines("rest")
    test.assertContains(lines[1], "Probe: rest")
    test.assertContains(joined(lines), "IsResting: missing")
    test.assertContains(joined(probe:Lines("ITEM 210930")), "Item 210930:")
end)

test.test("the errands probe lists the container, merchant and mail calls it finds", function()
    local lines = joined(Probes.Errands(readOnly({
        C_Container = { GetContainerItemInfo = function() end, UseContainerItem = function() end },
        SplitContainerItem = function() end,
        GetMerchantNumItems = function() end,
        ATTACHMENTS_MAX_SEND = 12,
    })))
    test.assertContains(lines, "GetContainerItemInfo C_Container")
    test.assertContains(lines, "SplitContainerItem global")
    test.assertContains(lines, "PickupContainerItem missing")
    test.assertContains(lines, "GetMerchantNumItems yes")
    test.assertContains(lines, "BuyMerchantItem missing")
    test.assertContains(lines, "ATTACHMENTS_MAX_SEND 12")
end)

local function tradeSkillEnvironment(overrides)
    local recipes = {
        [11] = { name = "Iron Oven", learned = true },
        [12] = { name = "Roast Boar", learned = false },
    }
    local schematics = {
        [11] = { outputItemID = 500, quantityMin = 1, quantityMax = 2, reagentSlotSchematics = {
            { reagentType = 1, quantityRequired = 3, reagents = { { itemID = 700 } } },
            { reagentType = 1, quantityRequired = 2, reagents = { { itemID = 701 }, { itemID = 702 } } },
        } },
        [12] = { outputItemID = 501, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {} },
    }
    local environment = {
        C_TradeSkillUI = {
            GetAllRecipeIDs = function() return { 11, 12 } end,
            GetRecipeInfo = function(id) return recipes[id] end,
            GetRecipeSchematic = function(id) return schematics[id] end,
            GetBaseProfessionInfo = function() return { professionName = "Cooking", professionID = 185 } end,
        },
        GetProfessions = function() return 1, nil, nil, nil, 2 end,
        GetProfessionInfo = function(index) return index == 1 and "Tailoring" or "Cooking" end,
    }
    local key, value
    for key, value in pairs(overrides or {}) do
        environment[key] = value
    end
    return readOnly(environment)
end

test.test("tradeskill reports the calls, professions, learned counts and a recipe dump", function()
    local lines = joined(Probes.TradeSkill(tradeSkillEnvironment()))

    test.assertContains(lines, "C_TradeSkillUI: present")
    test.assertContains(lines, "Calls present: GetAllRecipeIDs, GetRecipeInfo, GetRecipeSchematic, GetBaseProfessionInfo")
    test.assertContains(lines, "Calls missing: GetChildProfessionInfo, IsTradeSkillLinked, IsTradeSkillGuild")
    test.assertContains(lines, "Recipes readable: yes")
    test.assertContains(lines, "TRADE_SKILL_SHOW=unknown")
    test.assertContains(lines, "Professions: Tailoring, Cooking")
    test.assertContains(lines, "Open profession: Cooking (id 185)")
    test.assertContains(lines, "Recipe IDs: 2 total, 1 learned")
    test.assertContains(lines, "Recipe 1: Iron Oven (id 11, learned true, output item 500, quantityMin 1, quantityMax 2)")
    test.assertContains(lines, "Slot 1: type 1, quantity 3, items 700")
    test.assertContains(lines, "Slot 2: type 1, quantity 2, items 701/702 (more than one: quality ranks)")
    test.assertContains(lines, "Recipe 2: Roast Boar (id 12, learned false")
end)

test.test("tradeskill is unavailable when a schematic call is missing, and asks for an open window", function()
    local environment = tradeSkillEnvironment()
    environment.C_TradeSkillUI.GetRecipeSchematic = nil
    local lines = joined(Probes.TradeSkill(environment))
    test.assertContains(lines, "Recipes readable: no (unavailable)")
    test.assertContains(lines, "Calls missing: GetRecipeSchematic")

    local closed = tradeSkillEnvironment()
    closed.C_TradeSkillUI.GetAllRecipeIDs = function() return {} end
    test.assertContains(joined(Probes.TradeSkill(closed)), "Open a profession window")

    local broken = tradeSkillEnvironment()
    broken.C_TradeSkillUI.GetRecipeInfo = function() error("boom") end
    test.assertContains(joined(Probes.TradeSkill(broken)), "Recipe IDs: 2 total, 0 learned")
end)

test.test("tradeskill reports craft-call availability and numAvailable/craftable", function()
    local bare = joined(Probes.TradeSkill(tradeSkillEnvironment()))
    test.assertContains(bare, "Craft call: C_TradeSkillUI.CraftRecipe missing, DoTradeSkill missing, DoCraft missing")
    test.assertContains(bare, "Craftable fields (recipe Iron Oven, id 11): numAvailable nil, craftable nil")

    local environment = tradeSkillEnvironment({ DoTradeSkill = function() end })
    environment.C_TradeSkillUI.CraftRecipe = function() end
    local lines = joined(Probes.TradeSkill(environment))
    test.assertContains(lines, "Craft call: C_TradeSkillUI.CraftRecipe yes, DoTradeSkill yes, DoCraft missing")
end)

test.test("tradeskill craft fields survive a failing GetRecipeInfo", function()
    local broken = tradeSkillEnvironment()
    broken.C_TradeSkillUI.GetRecipeInfo = function() error("boom") end
    test.assertContains(joined(Probes.TradeSkill(broken)), "Craftable fields: no recipe info")
end)

test.test("tradeskill dumps each sampled recipe's requirements, and reports a missing or failing call", function()
    local environment = tradeSkillEnvironment()
    test.assertContains(joined(Probes.TradeSkill(environment)), "GetRecipeRequirements missing")
    environment = tradeSkillEnvironment()
    environment.C_TradeSkillUI.GetRecipeRequirements = function(id)
        if id == 11 then
            return { { name = "Flint and Tinder", type = "tool" }, { name = "Anvil" } }
        end
        error("boom")
    end
    local lines = joined(Probes.TradeSkill(environment))
    test.assertContains(lines, "Requirements: {name=Flint and Tinder, type=tool} {name=Anvil}")
    test.assertContains(lines, "Requirements: call failed")
end)

test.test("tradeskill requirement fields with numeric keys show their values", function()
    local environment = tradeSkillEnvironment()
    environment.C_TradeSkillUI.GetRecipeRequirements = function()
        return { { [1] = "Hammer", [2] = "tool" } }
    end
    test.assertContains(joined(Probes.TradeSkill(environment)), "Requirements: {1=Hammer, 2=tool}")
end)
