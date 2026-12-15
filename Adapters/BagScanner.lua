local _, addon = ...

-- Counts what the character carries: the backpack, the bag slots and the
-- reagent bag. Never the bank. Rescans when the bags change.
--
-- APIs, confirmed on both clients by the #9 probes (docs/client-api.md):
-- C_Container on Forever (16001) and Retail, bags 0-4 plus the reagent bag at
-- Enum.BagIndex.ReagentBag (5). The legacy globals are kept as a runtime
-- fallback in case a Forever build drops C_Container.
local BagScanner = {
    -- BAG_UPDATE_DELAYED can come in bursts (looting, selling); one rescan
    -- covers a burst.
    THROTTLE_SECONDS = 0.2,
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
        self.frame = frame
    end
    self:Rescan()
end
