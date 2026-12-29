local _, addon = ...

-- The game-facing `/edc probe` topics: bags, rest, auras, bagframes, tooltip,
-- bank, errands, item and tradeskill. Each one only reads what the running client offers, so the owner can
-- paste the output into the Forever API issue (#9) and later slices can pick
-- the right API. Every game call is guarded: a missing API is reported as
-- "missing", never raised.
local Probes = {}
addon.Probes = Probes

local unpack = unpack or table.unpack

-- Calls environment[name] (or a function value) and returns every result, or
-- nothing when it is missing or errors.
local function call(fn, ...)
    if type(fn) ~= "function" then
        return
    end
    local results = { pcall(fn, ...) }
    if not results[1] then
        return
    end
    return unpack(results, 2, table.maxn(results))
end

local function method(object, name, ...)
    if type(object) ~= "table" or type(object[name]) ~= "function" then
        return
    end
    return call(object[name], object, ...)
end

local function has(value)
    return value ~= nil and "yes" or "missing"
end

local function text(value)
    if value == nil then
        return "nil"
    end
    return tostring(value)
end

local function namespace(environment, name)
    local value = environment[name]
    return type(value) == "table" and value or nil
end

-- Whether the client knows an event: C_EventUtils where it exists, else
-- "unknown" (registering on a frame to find out would change state).
local function eventKnown(environment, event)
    local utils = namespace(environment, "C_EventUtils")
    if utils == nil or type(utils.IsEventValid) ~= "function" then
        return "unknown"
    end
    local ok, valid = pcall(utils.IsEventValid, event)
    if not ok then
        return "unknown"
    end
    return valid and "yes" or "no"
end

local function eventLine(environment, events)
    local parts = {}
    local index
    for index = 1, #events do
        table.insert(parts, events[index] .. "=" .. eventKnown(environment, events[index]))
    end
    return "Events: " .. table.concat(parts, ", ")
end

-- Container access through C_Container, else the legacy globals. Returns
-- the source used, the slot count, and an item table for one slot.
local function containerApi(environment)
    local container = namespace(environment, "C_Container")
    if container ~= nil and type(container.GetContainerNumSlots) == "function" then
        return {
            source = "C_Container",
            numSlots = function(bag)
                return call(container.GetContainerNumSlots, bag)
            end,
            item = function(bag, slot)
                if type(container.GetContainerItemInfo) ~= "function" then
                    return nil, "C_Container.GetContainerItemInfo is missing"
                end
                local ok, info = pcall(container.GetContainerItemInfo, bag, slot)
                if not ok then
                    return nil, "GetContainerItemInfo failed: " .. tostring(info)
                end
                if type(info) ~= "table" then
                    return nil
                end
                return {
                    itemID = info.itemID,
                    count = info.stackCount,
                    quality = info.quality,
                    link = info.hyperlink,
                    fields = info,
                }
            end,
        }
    end
    if type(environment.GetContainerNumSlots) == "function" then
        return {
            source = "legacy globals",
            numSlots = function(bag)
                return call(environment.GetContainerNumSlots, bag)
            end,
            item = function(bag, slot)
                if type(environment.GetContainerItemInfo) ~= "function" then
                    return nil, "GetContainerItemInfo is missing"
                end
                local results = { pcall(environment.GetContainerItemInfo, bag, slot) }
                if not results[1] then
                    return nil, "GetContainerItemInfo failed: " .. tostring(results[2])
                end
                local count, quality, link, itemID = results[3], results[5], results[8], results[11]
                if count == nil and link == nil then
                    return nil
                end
                if itemID == nil and type(environment.GetContainerItemID) == "function" then
                    itemID = call(environment.GetContainerItemID, bag, slot)
                end
                return { itemID = itemID, count = count, quality = quality, link = link }
            end,
        }
    end
    return nil
end

local function sortedKeys(record)
    local keys = {}
    local key
    for key in pairs(record) do
        table.insert(keys, tostring(key))
    end
    table.sort(keys)
    return keys
end

-- One line per container: its slot count, how many hold items, and the first
-- item found.
local function containerLines(api, bags)
    local lines = {}
    local firstFields
    local index
    for index = 1, #bags do
        local bag = bags[index]
        local slots = api.numSlots(bag.id)
        local line = bag.label .. " (" .. text(bag.id) .. "): " .. text(slots) .. " slots"
        if type(slots) == "number" and slots > 0 then
            -- A slot whose read failed isn't counted as empty: the line says
            -- the occupancy is unavailable instead.
            local used, first, failure = 0, nil, nil
            local slot
            for slot = 1, slots do
                local item, problem = api.item(bag.id, slot)
                failure = failure or problem
                if item ~= nil then
                    used = used + 1
                    first = first or item
                    firstFields = firstFields or item.fields
                end
            end
            if failure ~= nil then
                line = line .. ", occupancy unavailable (" .. failure .. ")"
            else
                line = line .. ", " .. used .. " used"
            end
            if first ~= nil then
                line = line .. "; first: " .. text(first.link) .. " x" .. text(first.count) ..
                    " (itemID " .. text(first.itemID) .. ", quality " .. text(first.quality) .. ")"
            end
        end
        table.insert(lines, line)
    end
    if firstFields ~= nil then
        table.insert(lines, "Item info fields: " .. table.concat(sortedKeys(firstFields), ", "))
    end
    return lines
end

local function enumValue(environment, enumName, key)
    local enum = namespace(environment, "Enum")
    if enum == nil or type(enum[enumName]) ~= "table" then
        return nil
    end
    return enum[enumName][key]
end

-- The player's bags: backpack, the bag slots, and the reagent bag.
local function playerBags(environment)
    local bagSlots = tonumber(environment.NUM_BAG_SLOTS) or 4
    local bags = { { id = 0, label = "Backpack" } }
    local index
    for index = 1, bagSlots do
        table.insert(bags, { id = index, label = "Bag " .. index })
    end
    local reagent = enumValue(environment, "BagIndex", "ReagentBag")
    if reagent == nil and environment.NUM_REAGENTBAG_SLOTS ~= nil then
        reagent = bagSlots + 1
    end
    if reagent ~= nil then
        table.insert(bags, { id = reagent, label = "Reagent bag" })
    end
    return bags, bagSlots, reagent
end

-- Item details for the item on the cursor, the first one the probe can
-- describe in full.
-- GetItemInfo, GetItemCount and the quality rank for one item, by ID or
-- link. The rank calls work from the ID alone, so an item the character
-- doesn't own can be checked too.
local function itemDetailLines(environment, item)
    local lines = {}
    local itemNamespace = namespace(environment, "C_Item")
    local getInfo = (itemNamespace ~= nil and itemNamespace.GetItemInfo) or environment.GetItemInfo
    local name, _, quality, _, _, itemType, subType, stackSize, _, icon, _, classID, subClassID = call(getInfo, item)
    table.insert(lines, "  GetItemInfo (" .. ((itemNamespace ~= nil and itemNamespace.GetItemInfo) and "C_Item" or "global") ..
        "): name " .. text(name) .. ", quality " .. text(quality) .. ", type " .. text(itemType) .. "/" .. text(subType) ..
        ", classID " .. text(classID) .. "/" .. text(subClassID) .. ", max stack " .. text(stackSize) .. ", icon " .. text(icon))
    if name == nil then
        table.insert(lines, "  (The client may not have this item cached yet; run it again in a second.)")
    end
    local getCount = (itemNamespace ~= nil and itemNamespace.GetItemCount) or environment.GetItemCount
    table.insert(lines, "  GetItemCount: bags " .. text(call(getCount, item)) ..
        ", with bank " .. text(call(getCount, item, true)) ..
        ", with bank and reagent bank " .. text(call(getCount, item, true, false, true)))
    local tradeSkill = namespace(environment, "C_TradeSkillUI")
    if tradeSkill ~= nil then
        table.insert(lines, "  Reagent quality: " ..
            text(call(tradeSkill.GetItemReagentQualityByItemInfo, item)) ..
            ", crafted quality: " .. text(call(tradeSkill.GetItemCraftedQualityByItemInfo, item)))
    else
        table.insert(lines, "  C_TradeSkillUI: missing (no quality ranks)")
    end
    return lines
end

-- The item on the cursor, the first one the probe can describe in full.
local function cursorItemLines(environment)
    local kind, itemID, link = call(environment.GetCursorInfo)
    if kind ~= "item" then
        return { "Cursor: " .. text(kind) .. " (pick up an item from a bag and run this again for item details)" }
    end
    local lines = { "Cursor: item " .. text(itemID) .. " " .. text(link) }
    local details = itemDetailLines(environment, link or itemID)
    local index
    for index = 1, #details do
        table.insert(lines, details[index])
    end
    return lines
end

-- `probe item <id> [id...]`: the same details for items by ID or link.
function Probes.Item(environment, arguments)
    local items = {}
    local link
    for link in string.gmatch(arguments or "", "|H.-|h.-|h") do
        table.insert(items, link)
    end
    if #items == 0 then
        local id
        for id in string.gmatch(arguments or "", "%d+") do
            table.insert(items, tonumber(id))
        end
    end
    if #items == 0 then
        return { "Give one or more item IDs or shift-click item links, such as: probe item 210930 210931 210932" }
    end
    local lines = {}
    local index
    for index = 1, #items do
        table.insert(lines, "Item " .. text(items[index]) .. ":")
        local details = itemDetailLines(environment, items[index])
        local detail
        for detail = 1, #details do
            table.insert(lines, details[detail])
        end
    end
    return lines
end

function Probes.Bags(environment)
    local api = containerApi(environment)
    local bags, bagSlots, reagent = playerBags(environment)
    local lines = {
        "Container API: " .. (api ~= nil and api.source or "missing"),
        "NUM_BAG_SLOTS: " .. text(environment.NUM_BAG_SLOTS) .. " (using " .. bagSlots .. ")" ..
            ", NUM_REAGENTBAG_SLOTS: " .. text(environment.NUM_REAGENTBAG_SLOTS) ..
            ", Enum.BagIndex.ReagentBag: " .. text(enumValue(environment, "BagIndex", "ReagentBag")) ..
            " (using " .. text(reagent) .. ")",
    }
    if api ~= nil then
        local more = containerLines(api, bags)
        local index
        for index = 1, #more do
            table.insert(lines, more[index])
        end
    end
    local cursor = cursorItemLines(environment)
    local index
    for index = 1, #cursor do
        table.insert(lines, cursor[index])
    end
    table.insert(lines, eventLine(environment, { "BAG_UPDATE", "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED" }))
    return lines
end

function Probes.Rest(environment)
    local inInstance, instanceType = call(environment.IsInInstance)
    local lines = {
        "IsResting: " .. (type(environment.IsResting) == "function" and text(call(environment.IsResting)) or "missing"),
        "Zone: " .. text(call(environment.GetRealZoneText) or call(environment.GetZoneText)) ..
            ", subzone: " .. text(call(environment.GetSubZoneText)) ..
            ", bind location: " .. text(call(environment.GetBindLocation)),
        "In instance: " .. text(inInstance) .. " (" .. text(instanceType) .. ")",
        "In combat: UnitAffectingCombat " .. text(call(environment.UnitAffectingCombat, "player")) ..
            ", InCombatLockdown " .. text(call(environment.InCombatLockdown)),
        eventLine(environment, { "PLAYER_UPDATE_RESTING", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA",
            "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED" }),
    }
    -- The launcher button's state, once the interface has started.
    local launcher = addon.launcher
    if type(launcher) == "table" and type(launcher.ProbeLines) == "function" then
        local ok, extra = pcall(launcher.ProbeLines, launcher)
        if ok and type(extra) == "table" then
            local index
            for index = 1, #extra do
                table.insert(lines, extra[index])
            end
        end
    end
    return lines
end

-- The player's buffs: name, spell ID, icon and duration, through
-- C_UnitAuras where it exists, else UnitBuff or UnitAura. Finds what marks
-- a state no other API shows (like resting in a sleeping bag).
local AURA_LIMIT = 40

local function auraLine(index, name, spellId, icon, duration, source)
    return string.format("%d. %s (spell %s, icon %s, duration %s, from %s)", index, text(name), text(spellId),
        text(icon), (duration == nil or duration == 0) and "none" or text(duration), text(source))
end

function Probes.Auras(environment)
    local lines = {}
    local unitAuras = namespace(environment, "C_UnitAuras")
    local byIndex = unitAuras ~= nil and type(unitAuras.GetAuraDataByIndex) == "function" and unitAuras.GetAuraDataByIndex
    local legacy = type(environment.UnitBuff) == "function" and environment.UnitBuff or nil
    local legacyName = "UnitBuff"
    if legacy == nil and type(environment.UnitAura) == "function" then
        legacy, legacyName = environment.UnitAura, "UnitAura"
    end
    local found = 0
    local index
    if byIndex then
        table.insert(lines, "Aura API: C_UnitAuras.GetAuraDataByIndex")
        for index = 1, AURA_LIMIT do
            local aura = call(byIndex, "player", index, "HELPFUL")
            if type(aura) ~= "table" then
                break
            end
            found = found + 1
            table.insert(lines, auraLine(index, aura.name, aura.spellId, aura.icon, aura.duration, aura.sourceUnit))
        end
    elseif legacy ~= nil then
        table.insert(lines, "Aura API: " .. legacyName)
        for index = 1, AURA_LIMIT do
            local name, icon, _, _, duration, _, source, _, _, spellId = call(legacy, "player", index, "HELPFUL")
            if name == nil then
                break
            end
            found = found + 1
            table.insert(lines, auraLine(index, name, spellId, icon, duration, source))
        end
    else
        table.insert(lines, "Aura API: missing")
    end
    if found == 0 then
        table.insert(lines, "No buffs found.")
    end
    table.insert(lines, "IsResting: " .. (type(environment.IsResting) == "function" and text(call(environment.IsResting)) or "missing"))
    return lines
end

local function frameName(frame)
    return text(method(frame, "GetName"))
end

-- Up to `limit` item buttons of a bag frame, whichever way the client
-- exposes them.
local function itemButtons(environment, frame, limit)
    local buttons = {}
    if type(frame) ~= "table" then
        return buttons, "none"
    end
    if type(frame.EnumerateValidItems) == "function" then
        local ok, iterator, state, start = pcall(frame.EnumerateValidItems, frame)
        if ok and type(iterator) == "function" then
            for first, second in iterator, state, start do
                local button = type(second) == "table" and second or first
                table.insert(buttons, button)
                if #buttons >= limit then
                    break
                end
            end
            return buttons, "EnumerateValidItems"
        end
    end
    if type(frame.Items) == "table" then
        local index
        for index = 1, math.min(#frame.Items, limit) do
            table.insert(buttons, frame.Items[index])
        end
        return buttons, "Items"
    end
    local name = method(frame, "GetName")
    if type(name) == "string" then
        local index = 1
        while index <= limit and type(environment[name .. "Item" .. index]) == "table" do
            table.insert(buttons, environment[name .. "Item" .. index])
            index = index + 1
        end
        return buttons, "named " .. name .. "ItemN"
    end
    return buttons, "none"
end

local function buttonLine(button)
    local bag = method(button, "GetBagID")
    local parent = method(button, "GetParent")
    if bag == nil then
        bag = method(parent, "GetID")
    end
    return "    " .. frameName(button) .. ": bag " .. text(bag) .. ", slot " .. text(method(button, "GetID")) ..
        ", IconBorder " .. has(type(button) == "table" and button.IconBorder or nil) ..
        ", size " .. text(method(button, "GetWidth")) .. "x" .. text(method(button, "GetHeight"))
end

local BAG_ADDONS = { "Bagnon", "Baganator", "AdiBags", "ArkInventory", "BetterBags", "Combuctor", "OneBag3" }

function Probes.BagFrames(environment)
    local lines = {}
    local combined = environment.ContainerFrameCombinedBags
    table.insert(lines, "ContainerFrameCombinedBags: " ..
        (type(combined) == "table" and ("present, shown " .. text(method(combined, "IsShown"))) or "missing") ..
        ", ContainerFrameContainer: " .. has(environment.ContainerFrameContainer))
    local frames = {}
    if type(combined) == "table" and method(combined, "IsShown") then
        table.insert(frames, combined)
    end
    local index
    for index = 1, 13 do
        local frame = environment["ContainerFrame" .. index]
        if type(frame) == "table" and method(frame, "IsShown") then
            table.insert(frames, frame)
        end
    end
    if #frames == 0 then
        table.insert(lines, "No bag frame is open (open all bags and run this again).")
    end
    for index = 1, #frames do
        local frame = frames[index]
        local buttons, how = itemButtons(environment, frame, 3)
        table.insert(lines, "Open: " .. frameName(frame) .. " (ID " .. text(method(frame, "GetID")) ..
            "), buttons via " .. how .. ", first " .. #buttons .. ":")
        local buttonIndex
        for buttonIndex = 1, #buttons do
            table.insert(lines, buttonLine(buttons[buttonIndex]))
        end
    end
    local addons = namespace(environment, "C_AddOns")
    local isLoaded = (addons ~= nil and addons.IsAddOnLoaded) or environment.IsAddOnLoaded
    local loaded = {}
    for index = 1, #BAG_ADDONS do
        if call(isLoaded, BAG_ADDONS[index]) then
            table.insert(loaded, BAG_ADDONS[index])
        end
    end
    table.insert(lines, "Bag add-ons loaded: " .. (#loaded > 0 and table.concat(loaded, ", ") or "none"))
    return lines
end

function Probes.Tooltip(environment)
    local tooltip = environment.GameTooltip
    if type(tooltip) ~= "table" then
        return { "GameTooltip: missing" }
    end
    local name, link = method(tooltip, "GetItem")
    local owner = method(tooltip, "GetOwner")
    local lines = {
        "GameTooltip shown: " .. text(method(tooltip, "IsShown")) .. ", owner " .. frameName(owner) ..
            ", lines " .. text(method(tooltip, "NumLines")),
        "GetItem: " .. text(name) .. " " .. text(link),
    }
    local processor = namespace(environment, "TooltipDataProcessor")
    table.insert(lines, "TooltipDataProcessor: " .. has(processor) ..
        (processor ~= nil and (", AddTooltipPostCall " .. has(processor.AddTooltipPostCall)) or "") ..
        ", Enum.TooltipDataType.Item: " .. text(enumValue(environment, "TooltipDataType", "Item")))
    local scriptOk, hasScript = false, nil
    if type(tooltip.HasScript) == "function" then
        scriptOk, hasScript = pcall(tooltip.HasScript, tooltip, "OnTooltipSetItem")
    end
    table.insert(lines, "OnTooltipSetItem script: " .. (scriptOk and text(hasScript) or "unknown") ..
        ", GetTooltipData: " .. has(tooltip.GetTooltipData) ..
        ", hooksecurefunc: " .. has(environment.hooksecurefunc))
    local data = method(tooltip, "GetTooltipData")
    if type(data) == "table" then
        table.insert(lines, "Tooltip data: type " .. text(data.type) .. ", id " .. text(data.id) ..
            ", fields " .. table.concat(sortedKeys(data), ", "))
    end
    if name == nil then
        table.insert(lines, "(Hover an item in a bag, then press Enter and run this, so the tooltip is still up.)")
    end
    return lines
end

function Probes.Bank(environment)
    local bankFrame = environment.BankFrame
    local bank = namespace(environment, "C_Bank")
    local lines = {
        "BankFrame: " .. (type(bankFrame) == "table" and ("present, shown " .. text(method(bankFrame, "IsShown"))) or "missing") ..
            ", C_Bank: " .. has(bank),
        "BANK_CONTAINER: " .. text(environment.BANK_CONTAINER) ..
            ", NUM_BANKBAGSLOTS: " .. text(environment.NUM_BANKBAGSLOTS) ..
            ", REAGENTBANK_CONTAINER: " .. text(environment.REAGENTBANK_CONTAINER) ..
            ", Enum.BagIndex.Bank: " .. text(enumValue(environment, "BagIndex", "Bank")) ..
            ", CharacterBankTab_1: " .. text(enumValue(environment, "BagIndex", "CharacterBankTab_1")),
        eventLine(environment, { "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
            "PLAYERBANKBAGSLOTS_CHANGED", "PLAYERREAGENTBANKSLOTS_CHANGED" }),
    }
    local api = containerApi(environment)
    if api == nil then
        table.insert(lines, "Container API: missing")
        return lines
    end
    local bags = {}
    local bankContainer = environment.BANK_CONTAINER or enumValue(environment, "BagIndex", "Bank")
    if bankContainer ~= nil then
        table.insert(bags, { id = bankContainer, label = "Bank" })
    end
    local bagSlots = tonumber(environment.NUM_BAG_SLOTS) or 4
    local index
    for index = 1, tonumber(environment.NUM_BANKBAGSLOTS) or 0 do
        table.insert(bags, { id = bagSlots + index + ((environment.NUM_REAGENTBAG_SLOTS ~= nil) and 1 or 0),
            label = "Bank bag " .. index })
    end
    for index = 1, 6 do
        local tab = enumValue(environment, "BagIndex", "CharacterBankTab_" .. index)
        if tab ~= nil then
            table.insert(bags, { id = tab, label = "Bank tab " .. index })
        end
    end
    if environment.REAGENTBANK_CONTAINER ~= nil then
        table.insert(bags, { id = environment.REAGENTBANK_CONTAINER, label = "Reagent bank" })
    end
    if #bags == 0 then
        table.insert(lines, "No bank containers known.")
    end
    local more = containerLines(api, bags)
    for index = 1, #more do
        table.insert(lines, more[index])
    end
    if not method(bankFrame, "IsShown") then
        table.insert(lines, "(Open the bank and run this again; most clients only report bank slots while it is open.)")
    end
    return lines
end

-- The calls errands use: containers (bank), merchant and mail.
function Probes.Errands(environment)
    local containers = namespace(environment, "C_Container") or {}
    local function either(name)
        if type(containers[name]) == "function" then
            return "C_Container"
        end
        return type(environment[name]) == "function" and "global" or "missing"
    end
    local merchant = namespace(environment, "C_MerchantFrame")
    local mail = namespace(environment, "C_Mail")
    return {
        "Container: GetContainerItemInfo " .. either("GetContainerItemInfo")
            .. ", UseContainerItem " .. either("UseContainerItem")
            .. ", SplitContainerItem " .. either("SplitContainerItem")
            .. ", PickupContainerItem " .. either("PickupContainerItem")
            .. ", GetContainerNumFreeSlots " .. either("GetContainerNumFreeSlots"),
        "Merchant: GetMerchantNumItems " .. has(environment.GetMerchantNumItems)
            .. ", GetMerchantItemID " .. has(environment.GetMerchantItemID)
            .. ", GetMerchantItemInfo " .. has(environment.GetMerchantItemInfo)
            .. ", BuyMerchantItem " .. has(environment.BuyMerchantItem)
            .. ", GetMerchantItemMaxStack " .. has(environment.GetMerchantItemMaxStack)
            .. ", C_MerchantFrame " .. has(merchant),
        "Mail: ClickSendMailItemButton " .. has(environment.ClickSendMailItemButton)
            .. ", SendMailNameEditBox " .. has(environment.SendMailNameEditBox)
            .. ", ATTACHMENTS_MAX_SEND " .. text(environment.ATTACHMENTS_MAX_SEND)
            .. ", C_Mail " .. has(mail),
        "Money: GetMoney " .. has(environment.GetMoney) .. ", cursor: GetCursorInfo "
            .. has(environment.GetCursorInfo) .. ", ClearCursor " .. has(environment.ClearCursor),
        eventLine(environment, { "BANKFRAME_OPENED", "MERCHANT_SHOW", "MAIL_SHOW", "AUCTION_HOUSE_SHOW",
            "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" }),
    }
end

-- The mail calls supply requests rely on: whether SendMail, hooksecurefunc
-- and the send events exist on this client, and the inbox calls and events
-- the in-the-mail check reads when the mailbox opens.
function Probes.Mail(environment)
    return {
        "Mail send: SendMail " .. has(environment.SendMail) .. ", hooksecurefunc " .. has(environment.hooksecurefunc)
            .. ", GetSendMailItem " .. has(environment.GetSendMailItem),
        eventLine(environment, { "MAIL_SEND_SUCCESS", "MAIL_FAILED", "MAIL_CLOSED" }),
        "Mail inbox: GetInboxNumItems " .. has(environment.GetInboxNumItems) .. ", GetInboxHeaderInfo "
            .. has(environment.GetInboxHeaderInfo) .. ", GetInboxItem " .. has(environment.GetInboxItem)
            .. ", GetInboxItemLink " .. has(environment.GetInboxItemLink) .. ", ATTACHMENTS_MAX_RECEIVE "
            .. tostring(environment.ATTACHMENTS_MAX_RECEIVE),
        eventLine(environment, { "MAIL_SHOW", "MAIL_INBOX_UPDATE" }),
    }
end

-- The trade-skill reader: which C_TradeSkillUI calls exist, the events, the
-- character's professions, and (with a profession window open) a few recipes.
local TRADESKILL_CALLS = { "GetAllRecipeIDs", "GetRecipeInfo", "GetRecipeSchematic", "GetBaseProfessionInfo",
    "GetChildProfessionInfo", "IsTradeSkillLinked", "IsTradeSkillGuild", "GetRecipeRequirements" }
local RECIPE_DUMP_LIMIT = 3

-- What GetRecipeRequirements returns for a recipe, field by field, so the
-- shape (and whether entries are typed) can be confirmed on each client.
local function requirementLine(api, id)
    if type(api.GetRecipeRequirements) ~= "function" then
        return "  Requirements: GetRecipeRequirements missing"
    end
    local ok, raw = pcall(api.GetRecipeRequirements, id)
    if not ok then
        return "  Requirements: call failed"
    end
    if type(raw) ~= "table" then
        return "  Requirements: returned " .. text(raw)
    end
    if #raw == 0 then
        return "  Requirements: none"
    end
    local parts = {}
    local index
    for index = 1, #raw do
        local entry = raw[index]
        if type(entry) == "table" then
            local fields, keys = {}, {}
            local key
            for key in pairs(entry) do
                table.insert(keys, key)
            end
            -- Sort and show by name; read with the original key (a number
            -- stays a number).
            table.sort(keys, function(a, b)
                return tostring(a) < tostring(b)
            end)
            for _, key in ipairs(keys) do
                table.insert(fields, tostring(key) .. "=" .. text(entry[key]))
            end
            table.insert(parts, "{" .. table.concat(fields, ", ") .. "}")
        else
            table.insert(parts, text(entry))
        end
    end
    return "  Requirements: " .. table.concat(parts, " ")
end

local function recipeLines(api, ids)
    local lines = {}
    local index
    for index = 1, math.min(RECIPE_DUMP_LIMIT, #ids) do
        local id = ids[index]
        local info = call(api.GetRecipeInfo, id)
        info = type(info) == "table" and info or {}
        local schematic = call(api.GetRecipeSchematic, id, false)
        schematic = type(schematic) == "table" and schematic or {}
        table.insert(lines, "Recipe " .. index .. ": " .. text(info.name) .. " (id " .. text(id) .. ", learned "
            .. text(info.learned) .. ", output item " .. text(schematic.outputItemID) .. ", quantityMin "
            .. text(schematic.quantityMin) .. ", quantityMax " .. text(schematic.quantityMax) .. ")")
        table.insert(lines, requirementLine(api, id))
        local slots = type(schematic.reagentSlotSchematics) == "table" and schematic.reagentSlotSchematics or {}
        local slotIndex
        for slotIndex = 1, #slots do
            local slot = slots[slotIndex]
            local itemIDs = {}
            local reagents = type(slot.reagents) == "table" and slot.reagents or {}
            local reagentIndex
            for reagentIndex = 1, #reagents do
                table.insert(itemIDs, text(reagents[reagentIndex].itemID))
            end
            table.insert(lines, "  Slot " .. slotIndex .. ": type " .. text(slot.reagentType) .. ", quantity "
                .. text(slot.quantityRequired) .. ", items " .. (#itemIDs > 0 and table.concat(itemIDs, "/") or "none")
                .. (#itemIDs > 1 and " (more than one: quality ranks)" or ""))
        end
    end
    return lines
end

-- Craft availability: the modern craft call and the legacy craft globals.
local function craftCallLines(environment, api)
    return {
        "Craft call: C_TradeSkillUI.CraftRecipe " .. has(type(api.CraftRecipe) == "function" and true or nil)
            .. ", DoTradeSkill " .. has(type(environment.DoTradeSkill) == "function" and true or nil)
            .. ", DoCraft " .. has(type(environment.DoCraft) == "function" and true or nil),
    }
end

-- numAvailable / craftable for the first learned recipe of the open profession (else the first recipe).
local function craftableLine(api, ids)
    local pick = ids[1]
    local index
    for index = 1, #ids do
        local info = call(api.GetRecipeInfo, ids[index])
        if type(info) == "table" and info.learned then
            pick = ids[index]
            break
        end
    end
    local info = call(api.GetRecipeInfo, pick)
    if type(info) ~= "table" then
        return "Craftable fields: no recipe info for id " .. text(pick)
    end
    return "Craftable fields (recipe " .. text(info.name) .. ", id " .. text(pick) .. "): numAvailable "
        .. text(info.numAvailable) .. ", craftable " .. text(info.craftable)
end

function Probes.TradeSkill(environment)
    local api = namespace(environment, "C_TradeSkillUI")
    if api == nil then
        return { "C_TradeSkillUI: missing (recipes are unavailable on this client)",
            craftCallLines(environment, {})[1] }
    end
    local present, missing = {}, {}
    local index
    for index = 1, #TRADESKILL_CALLS do
        local name = TRADESKILL_CALLS[index]
        table.insert(type(api[name]) == "function" and present or missing, name)
    end
    local lines = {
        "C_TradeSkillUI: present",
        "Calls present: " .. (#present > 0 and table.concat(present, ", ") or "none"),
        "Calls missing: " .. (#missing > 0 and table.concat(missing, ", ") or "none"),
        eventLine(environment, { "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
            "TRADE_SKILL_CLOSE", "NEW_RECIPE_LEARNED", "SKILL_LINES_CHANGED" }),
    }
    local readable = type(api.GetAllRecipeIDs) == "function" and type(api.GetRecipeInfo) == "function"
        and type(api.GetRecipeSchematic) == "function"
    table.insert(lines, "Recipes readable: " .. (readable and "yes" or "no (unavailable)"))
    local craftLines = craftCallLines(environment, api)
    table.insert(lines, craftLines[1])

    local professions = {}
    local first, second, archaeology, fishing, cooking = call(environment.GetProfessions)
    local indexes = { first, second, archaeology, fishing, cooking }
    for index = 1, 5 do
        if indexes[index] ~= nil then
            local name = call(environment.GetProfessionInfo, indexes[index])
            table.insert(professions, text(name))
        end
    end
    table.insert(lines, "Professions: " .. (#professions > 0 and table.concat(professions, ", ") or "none found"))

    local base = call(api.GetBaseProfessionInfo)
    local child = call(api.GetChildProfessionInfo)
    if type(base) == "table" or type(child) == "table" then
        base = type(base) == "table" and base or {}
        child = type(child) == "table" and child or {}
        table.insert(lines, "Open profession: " .. text(base.professionName or child.professionName) .. " (id "
            .. text(base.professionID or child.professionID) .. ")")
    end
    if not readable then
        return lines
    end
    local ids = call(api.GetAllRecipeIDs)
    if type(ids) ~= "table" or #ids == 0 then
        table.insert(lines, "(Open a profession window and run this again to dump recipes.)")
        return lines
    end
    local learned = 0
    for index = 1, #ids do
        local info = call(api.GetRecipeInfo, ids[index])
        if type(info) == "table" and info.learned then
            learned = learned + 1
        end
    end
    table.insert(lines, "Recipe IDs: " .. #ids .. " total, " .. learned .. " learned")
    table.insert(lines, craftableLine(api, ids))
    local more = recipeLines(api, ids)
    for index = 1, #more do
        table.insert(lines, more[index])
    end
    return lines
end

-- Adds what an EDC part reports about itself (its ProbeLines) to `lines`.
function Probes.With(lines, part)
    if type(part) == "table" and type(part.ProbeLines) == "function" then
        local more = part:ProbeLines()
        local index
        for index = 1, #more do
            table.insert(lines, more[index])
        end
    end
    return lines
end

-- Registers every topic above with a probe registry.
function Probes.RegisterAll(probe, environment)
    probe:Register("bags", "bag and reagent-bag APIs, and the item on the cursor", function()
        return Probes.Bags(environment)
    end)
    probe:Register("rest", "resting, zone and combat state", function()
        return Probes.Rest(environment)
    end)
    probe:Register("auras", "your buffs, with spell IDs and icons", function()
        return Probes.Auras(environment)
    end)
    probe:Register("bagframes", "the open bag windows and their item buttons", function()
        return Probes.With(Probes.BagFrames(environment), addon.bagOverlay)
    end)
    probe:Register("tooltip", "the item tooltip and its hooks", function()
        return Probes.With(Probes.Tooltip(environment), addon.tooltipHook)
    end)
    probe:Register("bank", "bank containers and events", function()
        return Probes.With(Probes.Bank(environment), addon.bankWatcher)
    end)
    probe:Register("errands", "the container, merchant and mail calls errands use", function()
        return Probes.With(Probes.Errands(environment), addon.errands)
    end)
    probe:Register("mail", "the mail send hooks and inbox calls supply requests use",
        function()
            return Probes.With(Probes.Mail(environment), addon.mailWatcher)
        end)
    probe:Register("tradeskill", "the trade-skill API, your professions and a few recipes", function()
        return Probes.With(Probes.TradeSkill(environment), addon.recipeScanner)
    end)
    probe:Register("item", "an item's details and quality rank by ID, owned or not", function(arguments)
        return Probes.Item(environment, arguments)
    end)
end
