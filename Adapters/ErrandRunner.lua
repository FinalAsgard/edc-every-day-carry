local _, addon = ...

-- Carries out an errand's moves (ErrandPlan) one stack at a time, waiting
-- for the server to unlock each slot before the next. It stops cleanly
-- when combat starts, the window closes, the cursor holds something or the
-- bags change outside the run (a stack isn't what the plan expected); the
-- next click plans again and finishes. A full bank or full bags ends it
-- with what fits done. It never sends mail, never deletes and never
-- touches the Auction House.
--
-- The game calls go through an api (ErrandRunner.Api), so the runner is
-- tested with a fake one. Best guesses for the container calls, detected
-- at runtime: C_Container.UseContainerItem / SplitContainerItem /
-- PickupContainerItem / GetContainerItemInfo, else the old globals of the
-- same names. Without them there are no errand buttons, only the glow.
local ErrandRunner = {
    -- How long to wait for the server before checking a move.
    STEP_SECONDS = 0.2,
    -- How many checks a slot may stay locked before the run gives up.
    MAX_WAITS = 15,
}
addon.ErrandRunner = ErrandRunner

local Runner = {}
Runner.__index = Runner

-- options: api (ErrandRunner.Api or a fake), place (function -> the open
-- town window)
function ErrandRunner.Create(options)
    return setmetatable({ api = options.api, place = options.place, listeners = {} }, Runner)
end

-- listener(state) whenever a run moves on or ends.
function Runner:OnChange(listener)
    table.insert(self.listeners, listener)
end

function Runner:Changed()
    local index
    for index = 1, #self.listeners do
        pcall(self.listeners[index], self.state)
    end
end

-- The current or last run: { job, place, status ("running", "done",
-- "stopped", "full"), done, total, reason }, or nil.
function Runner:State()
    return self.state
end

function Runner:IsRunning()
    return self.state ~= nil and self.state.status == "running"
end

-- Forgets the last run (a new plan or another place).
function Runner:Clear()
    if not self:IsRunning() then
        self.state = nil
    end
end

-- Starts `moves` for `job` at `place`. destination: "bank" or "bags", where
-- split stacks go. Returns false when a run is already going.
function Runner:Run(job, place, destination, moves, total)
    if self:IsRunning() then
        return false
    end
    self.moves, self.destination = moves, destination
    self.state = { job = job, place = place, status = "running", done = 0, total = total, index = 1 }
    self:Changed()
    self:Step()
    return true
end

function Runner:Finish(status, reason)
    self.state.status = status
    self.state.reason = reason
    self:Changed()
end

-- Why the run must stop now, or nil.
function Runner:StopReason()
    if self.api:InCombat() then
        return "combat"
    end
    if self.place() ~= self.state.place then
        return "closed"
    end
    if self.api:CursorHasItem() then
        return "cursor"
    end
    return nil
end

function Runner:Step()
    local state = self.state
    local move = self.moves[state.index]
    if move == nil then
        self:Finish("done")
        return
    end
    local reason = self:StopReason()
    if reason ~= nil then
        self:Finish("stopped", reason)
        return
    end
    local itemID, count = self.api:Read(move.bag, move.slot)
    if itemID ~= move.itemID or count == nil or (move.split and count <= move.count)
        or (not move.split and count ~= move.count)
    then
        self:Finish("stopped", "bags changed")
        return
    end
    if move.split then
        local bag, slot = self.api:EmptySlot(self.destination)
        if bag == nil then
            self:Finish("full")
            return
        end
        self.api:Split(move.bag, move.slot, move.count)
        self.api:Place(bag, slot)
    else
        self.api:Use(move.bag, move.slot)
    end
    self.before = count
    self.waits = 0
    self.api:After(ErrandRunner.STEP_SECONDS, function()
        self:Check()
    end)
end

-- After a move: wait while the slot is locked, then see whether it moved.
function Runner:Check()
    local state = self.state
    if state == nil or state.status ~= "running" then
        return
    end
    local move = self.moves[state.index]
    local itemID, count, locked = self.api:Read(move.bag, move.slot)
    if locked then
        self.waits = self.waits + 1
        if self.waits >= ErrandRunner.MAX_WAITS then
            self:Finish("stopped", "server")
            return
        end
        self.api:After(ErrandRunner.STEP_SECONDS, function()
            self:Check()
        end)
        return
    end
    local left = itemID == move.itemID and count or 0
    if left > self.before - move.count then
        -- Nothing went: the other side has no room.
        if self.api:CursorHasItem() then
            self.api:ClearCursor()
        end
        self:Finish("full")
        return
    end
    state.done = state.done + move.count
    state.index = state.index + 1
    self:Changed()
    self:Step()
end

-- The game calls behind the runner. containers: { bags = function -> bag
-- IDs, bank = function -> bank container IDs } (EmptySlot leaves out the
-- reagent bag and reagent bank, which take reagents only).
local Api = {}
Api.__index = Api

function ErrandRunner.Api(environment, containers)
    return setmetatable({ environment = environment, containers = containers }, Api)
end

local function container(environment, name)
    local namespace = type(environment.C_Container) == "table" and environment.C_Container or nil
    if namespace ~= nil and type(namespace[name]) == "function" then
        return namespace[name], "C_Container"
    end
    if type(environment[name]) == "function" then
        return environment[name], "global"
    end
    return nil
end

-- Whether every call an errand needs is there; "C_Container" or "global".
function Api:Available()
    local read, how = container(self.environment, "GetContainerItemInfo")
    local slots = container(self.environment, "GetContainerNumSlots")
    if read == nil or slots == nil or container(self.environment, "UseContainerItem") == nil
        or container(self.environment, "SplitContainerItem") == nil
        or container(self.environment, "PickupContainerItem") == nil
    then
        return false
    end
    return true, how
end

-- itemID, count, locked for a slot, or nil when it's empty.
function Api:Read(bag, slot)
    local read, how = container(self.environment, "GetContainerItemInfo")
    if read == nil then
        return nil
    end
    if how == "C_Container" then
        local ok, info = pcall(read, bag, slot)
        if ok and type(info) == "table" and type(info.itemID) == "number" then
            return info.itemID, info.stackCount or 1, info.isLocked == true
        end
        return nil
    end
    local ok, _, count, locked, _, _, _, _, _, _, itemID = pcall(read, bag, slot)
    if ok and itemID == nil and type(self.environment.GetContainerItemID) == "function" then
        itemID = self.environment.GetContainerItemID(bag, slot)
    end
    if ok and type(itemID) == "number" then
        return itemID, count or 1, locked == true
    end
    return nil
end

function Api:NumSlots(bag)
    local numSlots = container(self.environment, "GetContainerNumSlots")
    local ok, total = pcall(numSlots or function() end, bag)
    return ok and type(total) == "number" and total or 0
end

-- Every stack on one side ("bags" or "bank"): { bag, slot, itemID, count }.
function Api:Slots(side)
    local slots = {}
    local bags = self.containers[side]()
    local index
    for index = 1, #bags do
        local slot
        for slot = 1, self:NumSlots(bags[index]) do
            local itemID, count = self:Read(bags[index], slot)
            if itemID ~= nil then
                table.insert(slots, { bag = bags[index], slot = slot, itemID = itemID, count = count })
            end
        end
    end
    return slots
end

-- An empty slot on one side, or nil when it's full.
function Api:EmptySlot(side)
    local bags = self.containers[side]()
    local skip = {}
    local environment = self.environment
    local enum = type(environment.Enum) == "table" and type(environment.Enum.BagIndex) == "table"
        and environment.Enum.BagIndex or {}
    if enum.ReagentBag ~= nil then
        skip[enum.ReagentBag] = true
    end
    if environment.REAGENTBANK_CONTAINER ~= nil then
        skip[environment.REAGENTBANK_CONTAINER] = true
    end
    local index
    for index = 1, #bags do
        if not skip[bags[index]] then
            local slot
            for slot = 1, self:NumSlots(bags[index]) do
                if self:Read(bags[index], slot) == nil then
                    return bags[index], slot
                end
            end
        end
    end
    return nil
end

local function run(fn, ...)
    if fn ~= nil then
        pcall(fn, ...)
    end
end

function Api:Use(bag, slot)
    run(container(self.environment, "UseContainerItem"), bag, slot)
end

function Api:Split(bag, slot, count)
    run(container(self.environment, "SplitContainerItem"), bag, slot, count)
end

function Api:Place(bag, slot)
    run(container(self.environment, "PickupContainerItem"), bag, slot)
end

function Api:CursorHasItem()
    local getInfo = self.environment.GetCursorInfo
    if type(getInfo) ~= "function" then
        return false
    end
    local ok, kind = pcall(getInfo)
    return ok and kind ~= nil
end

function Api:ClearCursor()
    run(self.environment.ClearCursor)
end

function Api:InCombat()
    local lockdown = self.environment.InCombatLockdown
    if type(lockdown) ~= "function" then
        return false
    end
    local ok, value = pcall(lockdown)
    return ok and value == true
end

function Api:After(seconds, callback)
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(seconds, callback)
    else
        callback()
    end
end
