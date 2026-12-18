local _, addon = ...

-- Counts what the character carries: the backpack, the bag slots, the
-- reagent bag, and what it's wearing (a fishing pole in hand still counts).
-- Never the bank. Rescans when the bags or the equipment change.
--
-- Worn items: equipment slots 1-19 through GetInventoryItemID("player",
-- slot), one each, plus Retail's profession tool and gear slots when the
-- client defines their INVSLOT_ constants. Slot 0 (Forever's ammo) is left
-- out: that ammo is still in the bags and already counted. Slots 20-23 are
-- Forever's bag slots, not gear, so only the named constants are read past
-- 19. Worn items join the slots list under the pseudo bag EQUIPPED, so the
-- outlines keep them first; no bag button matches it.
--
-- APIs, confirmed on both clients by the #9 probes (docs/client-api.md):
-- C_Container on Forever (16001) and Retail, bags 0-4 plus the reagent bag at
-- Enum.BagIndex.ReagentBag (5). The legacy globals are kept as a runtime
-- fallback in case a Forever build drops C_Container.
local BagScanner = {
    -- BAG_UPDATE_DELAYED can come in bursts (looting, selling); one rescan
    -- covers a burst.
    THROTTLE_SECONDS = 0.2,
    EQUIPPED = -100,
    FIRST_GEAR = 1,
    LAST_GEAR = 19,
    PROFESSION_SLOTS = {
        "INVSLOT_PROF0TOOL", "INVSLOT_PROF0GEAR0", "INVSLOT_PROF0GEAR1",
        "INVSLOT_PROF1TOOL", "INVSLOT_PROF1GEAR0", "INVSLOT_PROF1GEAR1",
        "INVSLOT_COOKINGTOOL", "INVSLOT_COOKINGGEAR0",
        "INVSLOT_FISHINGTOOL", "INVSLOT_FISHINGGEAR0", "INVSLOT_FISHINGGEAR1",
    },
}
addon.BagScanner = BagScanner

local Scanner = {}
Scanner.__index = Scanner

function BagScanner.Create(environment)
    return setmetatable({ environment = environment, listeners = {}, counts = {}, slots = {} }, Scanner)
end

local function namespace(environment, name)
    local value = environment[name]
    return type(value) == "table" and value or nil
end

-- The bag IDs that count: 0 (backpack), the bag slots, the reagent bag.
function Scanner:Bags()
    local environment = self.environment
    local bagSlots = tonumber(environment.NUM_BAG_SLOTS) or 4
    local bags = {}
    local bag
    for bag = 0, bagSlots do
        table.insert(bags, bag)
    end
    local enum = namespace(environment, "Enum")
    local reagent = enum ~= nil and type(enum.BagIndex) == "table" and enum.BagIndex.ReagentBag or nil
    if reagent == nil and environment.NUM_REAGENTBAG_SLOTS ~= nil then
        reagent = bagSlots + 1
    end
    if reagent ~= nil then
        table.insert(bags, reagent)
    end
    return bags
end

-- The equipment slots that hold gear: 1-19, then any profession slots the
-- client names.
function Scanner:GearSlots()
    local slots = {}
    local slot
    for slot = BagScanner.FIRST_GEAR, BagScanner.LAST_GEAR do
        table.insert(slots, slot)
    end
    local index
    for index = 1, #BagScanner.PROFESSION_SLOTS do
        local value = tonumber(self.environment[BagScanner.PROFESSION_SLOTS[index]])
        if value ~= nil and value > BagScanner.LAST_GEAR then
            table.insert(slots, value)
        end
    end
    return slots
end

-- Slot count and a reader for one slot's { itemID, count }, from
-- C_Container or the legacy globals.
function Scanner:Api()
    local environment = self.environment
    local container = namespace(environment, "C_Container")
    if container ~= nil and type(container.GetContainerNumSlots) == "function" then
        return container.GetContainerNumSlots, function(bag, slot)
            local ok, info = pcall(container.GetContainerItemInfo, bag, slot)
            if ok and type(info) == "table" and type(info.itemID) == "number" then
                return info.itemID, info.stackCount or 1
            end
        end
    end
    if type(environment.GetContainerNumSlots) == "function" then
        return environment.GetContainerNumSlots, function(bag, slot)
            local ok, _, count, _, _, _, _, _, _, _, itemID = pcall(environment.GetContainerItemInfo, bag, slot)
            if ok and itemID == nil and type(environment.GetContainerItemID) == "function" then
                itemID = environment.GetContainerItemID(bag, slot)
            end
            if ok and type(itemID) == "number" then
                return itemID, count or 1
            end
        end
    end
    return nil
end

-- Counts every carried item. Returns counts (itemID -> total) and slots (a
-- list of { bag, slot, itemID, count }, for the bag outlines in PRD #5).
-- Locked items (being moved) still count.
function Scanner:Scan()
    local counts, slots = {}, {}
    local numSlots, readSlot = self:Api()
    if numSlots ~= nil then
        local bags = self:Bags()
        local index
        for index = 1, #bags do
            local bag = bags[index]
            local ok, total = pcall(numSlots, bag)
            if ok and type(total) == "number" then
                local slot
                for slot = 1, total do
                    local itemID, count = readSlot(bag, slot)
                    if itemID ~= nil then
                        counts[itemID] = (counts[itemID] or 0) + count
                        table.insert(slots, { bag = bag, slot = slot, itemID = itemID, count = count })
                    end
                end
            end
        end
    end
    local getItem = self.environment.GetInventoryItemID
    if type(getItem) == "function" then
        local gear = self:GearSlots()
        local index
        for index = 1, #gear do
            local ok, itemID = pcall(getItem, "player", gear[index])
            if ok and type(itemID) == "number" then
                counts[itemID] = (counts[itemID] or 0) + 1
                table.insert(slots, { bag = BagScanner.EQUIPPED, slot = gear[index], itemID = itemID, count = 1 })
            end
        end
    end
    self.counts, self.slots = counts, slots
    return counts, slots
end

-- listener(counts, slots) after every rescan.
function Scanner:OnChange(listener)
    table.insert(self.listeners, listener)
end

function Scanner:Rescan()
    self.pending = false
    local counts, slots = self:Scan()
    local index
    for index = 1, #self.listeners do
        pcall(self.listeners[index], counts, slots)
    end
end

-- Rescans after a burst of bag events; at once where C_Timer is missing.
function Scanner:Schedule()
    if self.pending then
        return
    end
    local timer = namespace(self.environment, "C_Timer")
    if timer ~= nil and type(timer.After) == "function" then
        self.pending = true
        timer.After(BagScanner.THROTTLE_SECONDS, function()
            self:Rescan()
        end)
    else
        self:Rescan()
    end
end

-- Listens for bag changes and scans once now.
function Scanner:Start()
    if self.frame == nil and type(self.environment.CreateFrame) == "function" then
        local frame = self.environment.CreateFrame("Frame")
        frame:SetScript("OnEvent", function()
            self:Schedule()
        end)
        frame:RegisterEvent("BAG_UPDATE_DELAYED")
        -- Putting a fishing pole on or taking it off.
        frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        self.frame = frame
    end
    self:Rescan()
end
