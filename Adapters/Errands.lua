local _, addon = ...

-- The errand buttons for the Kit check: which jobs the open town window
-- has (ErrandPlan) and what each button says, and running one when it's
-- clicked (ErrandRunner). The Kit check only draws what Buttons() returns.
--
-- Shown only while the window is open, the setting "Errands at the bank,
-- merchant and mailbox" is on and the container calls exist; otherwise
-- there are no buttons and the glow does the job alone. A button shows
-- only when it has work. While a run goes its button shows progress; a
-- run that stopped on a full bank or full bags says so until the next
-- click, which plans again.
local ErrandPlan = addon.ErrandPlan

local Errands = {
    SETTING = "errands",
    -- Where each job's stacks go.
    DESTINATIONS = { stash = "bank", take = "bags", sell = "sell", buy = "bags" },
    -- The jobs at each place, in button order.
    ORDER = { bank = { "stash", "take" }, merchant = { "sell", "buy" } },
}
addon.Errands = Errands

local Controller = {}
Controller.__index = Controller

-- options: settings, state (CarryState), places (PlaceWatcher), runner
-- (ErrandRunner), api (ErrandRunner.Api or a fake), bankCount (function
-- (itemID) -> this character's banked count, for buying bank-first)
function Errands.Create(options)
    local controller = setmetatable({
        bankCount = options.bankCount,
        settings = options.settings,
        state = options.state,
        places = options.places,
        runner = options.runner,
        api = options.api,
        listeners = {},
    }, Controller)
    local function changed()
        controller:Changed()
    end
    controller.state:OnChange(changed)
    controller.runner:OnChange(changed)
    controller.places:OnChange(function()
        controller.runner:Clear()
        controller:Changed()
    end)
    controller.settings:OnChange(function(key)
        if key == Errands.SETTING then
            controller:Changed()
        end
    end)
    return controller
end

function Controller:OnChange(listener)
    table.insert(self.listeners, listener)
end

function Controller:Changed()
    local index
    for index = 1, #self.listeners do
        pcall(self.listeners[index])
    end
end

-- Whether errand buttons can show at all right now: the setting, the
-- container calls, and at a merchant its calls too.
function Controller:Enabled()
    if self.settings:Get(Errands.SETTING) ~= true or self.api:Available() ~= true then
        return false
    end
    if self.places:Place() == "merchant" then
        return self.api:MerchantAvailable() == true
    end
    return true
end

-- The plan for the open place: { stash, take } (each { moves, count }), or
-- nil where there are no errands.
function Controller:Plan()
    local place = self.places:Place()
    if Errands.ORDER[place] == nil then
        return nil
    end
    local jobs = self.state:Jobs(self.bankCount)
    local extras, shortfalls = {}, {}
    local index
    for index = 1, #jobs.leaveBehind do
        local item = jobs.leaveBehind[index]
        table.insert(extras, { itemID = item.itemID, extra = item.extra, action = item.action })
    end
    for index = 1, #jobs.stillNeed do
        local item = jobs.stillNeed[index]
        table.insert(shortfalls, { itemID = item.itemID, shortfall = item.shortfall, source = item.source,
            inBank = item.inBank })
    end
    if place == "merchant" then
        return ErrandPlan.Merchant({
            extras = extras,
            shortfalls = shortfalls,
            bagSlots = self.api:Slots("bags"),
            sellPrice = function(itemID)
                return self.api:SellPrice(itemID)
            end,
            goods = self.api:Goods(),
            money = self.api:Money(),
        })
    end
    return ErrandPlan.Bank({
        extras = extras,
        shortfalls = shortfalls,
        bagSlots = self.api:Slots("bags"),
        bankSlots = self.api:Slots("bank"),
    })
end

-- The buttons to draw, in order: { job, label, primary, onClick }. The
-- first is the main action.
function Controller:Buttons()
    local buttons = {}
    if not self:Enabled() then
        return buttons
    end
    local plan = self:Plan()
    if plan == nil then
        return buttons
    end
    local run = self.runner:State()
    local order = Errands.ORDER[self.places:Place()]
    local index
    for index = 1, #order do
        local job = order[index]
        local label
        if run ~= nil and run.job == job and run.status == "running" then
            label = ErrandPlan.Progress(job, run.done, run.total)
        elseif plan[job].count > 0 then
            if run ~= nil and run.job == job and run.status == "full" then
                label = ErrandPlan.Full(job, plan[job].count)
            elseif job == "buy" then
                label = ErrandPlan.BuyLabel(plan[job])
            else
                label = ErrandPlan.Label(job, plan[job].count)
            end
        end
        if label ~= nil then
            table.insert(buttons, {
                job = job,
                label = label,
                primary = #buttons == 0,
                onClick = function()
                    self:Start(job)
                end,
            })
        end
    end
    return buttons
end

-- Plans again and runs `job` (the next click finishes a stopped run).
function Controller:Start(job)
    if self.runner:IsRunning() or not self:Enabled() then
        return false
    end
    local plan = self:Plan()
    if plan == nil or plan[job] == nil or plan[job].count == 0 then
        return false
    end
    return self.runner:Run(job, self.places:Place(), Errands.DESTINATIONS[job], plan[job].moves, plan[job].count)
end

-- `/edc probe errands`: the calls found and the last run.
function Controller:ProbeLines()
    local available, how = self.api:Available()
    local run = self.runner:State()
    return {
        "EDC errands: setting " .. tostring(self.settings:Get(Errands.SETTING)) .. ", container calls "
            .. (available and how or "missing (glow only)") .. ", place " .. tostring(self.places:Place() or "none"),
        "EDC last errand: " .. (run ~= nil and (run.job .. " " .. run.status .. " " .. run.done .. " / " .. run.total
            .. (run.reason ~= nil and (" (" .. run.reason .. ")") or "")) or "none yet"),
    }
end
