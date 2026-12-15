local _, addon = ...

-- Records this character's bank (BankSnapshot) when it opens and while it's
-- open. Containers, best guesses checked with /edc probe bank:
--   main slots   BANK_CONTAINER (-1), else Enum.BagIndex.Bank
--   bank bags    NUM_BAG_SLOTS + 1 .. + NUM_BANKBAGSLOTS (one further on
--                when there's a reagent bag slot)
--   Retail tabs  Enum.BagIndex.CharacterBankTab_1..6, where present
--   reagents     REAGENTBANK_CONTAINER (-3), where present
-- Slots are read the way BagScanner reads bags (C_Container, else the old
-- globals). Saves use time() so the age survives logging out.
local BankSnapshot = addon.BankSnapshot

local BankWatcher = {
    EVENTS = { "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "PLAYERBANKBAGSLOTS_CHANGED",
        "PLAYERREAGENTBANKSLOTS_CHANGED", "BAG_UPDATE" },
    DELAY = 0.2,
}
addon.BankWatcher = BankWatcher

local Watcher = {}
Watcher.__index = Watcher

-- options: environment, bank (the character's saved bank table),
-- onChange (function, after each record), now (function -> seconds)
function BankWatcher.Create(options)
    return setmetatable({
        environment = options.environment,
        bank = options.bank,
        onChange = options.onChange or function() end,
        now = options.now or function()
            return 0
        end,
        reader = addon.BagScanner.Create(options.environment),
        open = false,
        events = {},
    }, Watcher)
end

local function enumBag(environment, name)
    local enum = environment.Enum
    return type(enum) == "table" and type(enum.BagIndex) == "table" and enum.BagIndex[name] or nil
end

function Watcher:Containers()
    local environment = self.environment
    local bags = {}
    local main = environment.BANK_CONTAINER or enumBag(environment, "Bank")
    if main ~= nil then
        table.insert(bags, main)
    end
    local bagSlots = tonumber(environment.NUM_BAG_SLOTS) or 4
    local offset = environment.NUM_REAGENTBAG_SLOTS ~= nil and 1 or 0
    local index
    for index = 1, tonumber(environment.NUM_BANKBAGSLOTS) or 0 do
        table.insert(bags, bagSlots + offset + index)
    end
    for index = 1, 6 do
        local tab = enumBag(environment, "CharacterBankTab_" .. index)
        if tab ~= nil then
            table.insert(bags, tab)
        end
    end
    if environment.REAGENTBANK_CONTAINER ~= nil then
        table.insert(bags, environment.REAGENTBANK_CONTAINER)
    end
    return bags
end

-- Counts the bank now and saves it.
function Watcher:Record()
    local numSlots, readSlot = self.reader:Api()
    if numSlots == nil then
        return false
    end
    local counts = {}
    local bags = self:Containers()
    local index
    for index = 1, #bags do
        local ok, total = pcall(numSlots, bags[index])
        if ok and type(total) == "number" then
            local slot
            for slot = 1, total do
                local itemID, count = readSlot(bags[index], slot)
                if itemID ~= nil then
                    counts[itemID] = (counts[itemID] or 0) + count
                end
            end
        end
    end
    BankSnapshot.Record(self.bank, counts, self.now())
    self.onChange()
    return true
end

function Watcher:Schedule()
    if self.scheduled then
        return
    end
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        self.scheduled = true
        timer.After(BankWatcher.DELAY, function()
            self.scheduled = false
            if self.open then
                self:Record()
            end
        end)
    else
        self:Record()
    end
end

function Watcher:OnEvent(event)
    self.events[event] = (self.events[event] or 0) + 1
    if event == "BANKFRAME_OPENED" then
        self.open = true
        self:Record()
    elseif event == "BANKFRAME_CLOSED" then
        self.open = false
    elseif self.open then
        self:Schedule()
    end
end

function Watcher:Start()
    local frame = self.environment.CreateFrame("Frame")
    local index
    for index = 1, #BankWatcher.EVENTS do
        pcall(frame.RegisterEvent, frame, BankWatcher.EVENTS[index])
    end
    frame:SetScript("OnEvent", function(_, event)
        self:OnEvent(event)
    end)
    self.frame = frame
end

-- `/edc probe bank`: what EDC saw.
function Watcher:ProbeLines()
    local seen = {}
    local event, count
    for event, count in pairs(self.events) do
        table.insert(seen, event .. " ×" .. count)
    end
    table.sort(seen)
    local items = 0
    for _ in pairs(self.bank.counts or {}) do
        items = items + 1
    end
    return {
        "EDC bank: open " .. tostring(self.open) .. ", containers " .. table.concat(self:Containers(), ", ")
            .. ", items saved " .. items .. ", " .. (BankSnapshot.AgeText(self.bank, self.now()) or "never seen"),
        "EDC bank events: " .. (#seen > 0 and table.concat(seen, ", ") or "none yet"),
    }
end
