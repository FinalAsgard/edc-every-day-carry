local _, addon = ...

-- Carries out an errand's moves (ErrandPlan) one stack at a time, waiting
-- for the server to unlock each slot before the next. It stops cleanly
-- when combat starts, the window closes, the cursor holds something or the
-- bags change outside the run (a stack isn't what the plan expected); the
-- next click plans again and finishes. A full bank or full bags ends it
-- with what fits done. It never sends mail, never deletes and never
-- touches the Auction House.
--
-- Moves: a stack to the other side (bank or bags), a stack sold to the
-- open merchant (destination "sell": part of a stack is split into the
-- bags first, then sold), or a purchase (buy = true: BuyMerchantItem, then
-- the bags must hold that many more).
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
    -- Steps a purchase may take to show in the bags before it counts as
    -- refused (bags full, or the money ran out).
    BUY_WAITS = 5,
    -- Steps to wait for an accepted attachment to show in the letter.
    ATTACH_WAITS = 5,
}
addon.ErrandRunner = ErrandRunner

local Runner = {}
Runner.__index = Runner

-- options: api (ErrandRunner.Api or a fake), place (function -> the open
-- town window), session (optional: function -> PlaceWatcher:Session(), so
-- a window closed and reopened during a wait stops the run)
function ErrandRunner.Create(options)
    return setmetatable({ api = options.api, place = options.place, session = options.session, listeners = {} },
        Runner)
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
-- destination "mail": each stack goes to the open letter (target: the
-- recipient's key, kept in the state; the caller fills the name first).
-- guard (optional): function -> a reason to stop, or nil; checked before
-- every move (the kit changed since the plan, say).
function Runner:Run(job, place, destination, moves, total, target, guard)
    if self:IsRunning() then
        return false
    end
    self.moves, self.destination, self.guard = moves, destination, guard
    self.state = { job = job, place = place, status = "running", done = 0, total = total, index = 1,
        target = target, session = self.session ~= nil and self.session() or nil }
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
    if self.place() ~= self.state.place
        or (self.session ~= nil and self.session() ~= self.state.session)
    then
        return "closed"
    end
    if self.api:CursorHasItem() then
        return "cursor"
    end
    if self.guard ~= nil then
        return self.guard()
    end
    return nil
end

function Runner:Wait()
    self.waits = 0
    self.api:After(ErrandRunner.STEP_SECONDS, function()
        self:Check()
    end)
end

-- One move done: count it and go on.
function Runner:Advance(move)
    local state = self.state
    state.done = state.done + move.count
    state.index = state.index + 1
    self:Changed()
    self:Step()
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
    self.pendingSell = nil
    -- Incoming (Take, Buy): the bags must not already hold more than the
    -- plan expected before this move (ceiling); an earlier move or the
    -- player may have covered the shortfall.
    if move.ceiling ~= nil and self.api:CountItem(move.itemID) > move.ceiling then
        self:Finish("stopped", "bags changed")
        return
    end
    if move.buy then
        -- A purchase: only while that merchant slot still offers the
        -- planned item at the planned price; counted in the bags once the
        -- server answers.
        local itemID, price = self.api:MerchantItem(move.index)
        if itemID ~= move.itemID or (move.price ~= nil and price ~= move.price) then
            self:Finish("stopped", "merchant changed")
            return
        end
        self.before = self.api:CountItem(move.itemID)
        self.api:Buy(move.index, move.count)
        self:Wait()
        return
    end
    -- The stack must be exactly what was planned, and the bags must still
    -- hold the rest of what the kit keeps (floor): a move after any stack
    -- shrank could take part of it.
    local itemID, count = self.api:Read(move.bag, move.slot)
    if itemID ~= move.itemID or count == nil or (move.split and count <= move.count)
        or (not move.split and count ~= move.count)
        or (move.stackCount ~= nil and count ~= move.stackCount)
        or (move.floor ~= nil and self.api:CountItem(move.itemID) - move.count < move.floor)
    then
        self:Finish("stopped", "bags changed")
        return
    end
    if self.destination == "mail" then
        -- Onto the cursor (whole, or split off), then into a free
        -- attachment slot. EDC never presses Send.
        local attachment = self.api:FreeAttachment()
        if attachment == nil then
            self:Finish("full")
            return
        end
        if move.split then
            self.api:Split(move.bag, move.slot, move.count)
        else
            self.api:Pickup(move.bag, move.slot)
        end
        self.api:Attach(attachment)
        self.attaching = attachment
        self:Wait()
        return
    end
    self.attaching = nil
    self.remaining, self.sent = move.count, nil
    if move.split then
        if not self:SendPiece(move) then
            return
        end
    else
        self.api:Use(move.bag, move.slot)
    end
    self.before = count
    self:Wait()
end

-- Sends the rest of a split move (self.remaining) one piece: onto a
-- partial stack of the same item with room (bank or bags side), else into
-- an empty slot, as before. False when nothing could take it (finished
-- "full"). Records what this piece moves in self.sent.
function Runner:SendPiece(move)
    local side = self.destination == "sell" and "bags" or self.destination
    local count = self.remaining
    local bag, slot, room
    if self.destination ~= "sell" and self.api.PartialStack ~= nil then
        bag, slot, room = self.api:PartialStack(side, move.itemID)
    end
    if bag ~= nil then
        count = math.min(count, room)
    else
        bag, slot = self.api:EmptySlot(side)
        if bag == nil then
            -- Count the pieces that already went (a two-step fill).
            self.state.done = self.state.done + (move.count - self.remaining)
            self:Finish("full")
            return false
        end
    end
    self.sent = count
    self.api:Split(move.bag, move.slot, count)
    self.api:Place(bag, slot)
    if self.destination == "sell" then
        -- Selling part of a stack: the new stack is sold once it exists.
        self.pendingSell = { bag = bag, slot = slot, stage = "split" }
    end
    return true
end

-- After a purchase: the bags hold more of the item, or they're full (or
-- the money ran out).
function Runner:CheckBuy(move)
    if self.api:CountItem(move.itemID) - self.before >= move.count then
        self:Advance(move)
        return
    end
    -- The server may still be answering: give it a few steps first.
    self.waits = self.waits + 1
    if self.waits >= ErrandRunner.BUY_WAITS then
        -- Count what did arrive before calling it full.
        local got = math.max(0, math.min(move.count, self.api:CountItem(move.itemID) - self.before))
        self.state.done = self.state.done + got
        self:Finish("full")
        return
    end
    self.api:After(ErrandRunner.STEP_SECONDS, function()
        self:Check()
    end)
end

-- After splitting part of a stack off to sell: sell the new stack, then
-- see that it went.
function Runner:CheckSell(move)
    local pending = self.pendingSell
    if pending.stage == "split" then
        -- Sell only the stack just split off: the planned item and count,
        -- with the window, cursor and combat still as they were.
        local reason = self:StopReason()
        if reason ~= nil then
            self:Finish("stopped", reason)
            return
        end
        -- And the bags still hold what the kit keeps beside it (floor): the
        -- player may have sold or moved the rest during the wait.
        local itemID, count = self.api:Read(pending.bag, pending.slot)
        if itemID ~= move.itemID or count ~= move.count
            or (move.floor ~= nil and self.api:CountItem(move.itemID) - move.count < move.floor)
        then
            self:Finish("stopped", "bags changed")
            return
        end
        pending.stage = "sold"
        self.api:Use(pending.bag, pending.slot)
        self:Wait()
        return
    end
    if self.api:Read(pending.bag, pending.slot) == move.itemID then
        self:Finish("stopped", "server")
        return
    end
    self:Advance(move)
end

-- The window closed (or closed and opened again) during the wait: stops
-- the run without touching the cursor, which may now hold the player's own
-- pick. Returns true when it stopped.
function Runner:Closed()
    local state = self.state
    if self.place() ~= state.place or (self.session ~= nil and self.session() ~= state.session) then
        self:Finish("stopped", "closed")
        return true
    end
    return false
end

-- After a move: wait while the slot is locked, then see whether it moved.
function Runner:Check()
    local state = self.state
    if state == nil or state.status ~= "running" then
        return
    end
    local move = self.moves[state.index]
    if move.buy then
        self:CheckBuy(move)
        return
    end
    if self.attaching then
        if self.api:CursorHasItem() then
            -- Still on the cursor: the letter refused it.
            if self:Closed() then
                return
            end
            self.api:ClearCursor()
            self:Finish("full")
            return
        end
        if not self.api:Attached(self.attaching) then
            -- Not in the letter yet: give the client a few steps first.
            self.waits = self.waits + 1
            if self.waits >= ErrandRunner.ATTACH_WAITS then
                self:Finish("full")
                return
            end
            self.api:After(ErrandRunner.STEP_SECONDS, function()
                self:Check()
            end)
            return
        end
        self:Advance(move)
        return
    end
    local itemID, count, locked = self.api:Read(move.bag, move.slot)
    if self.pendingSell ~= nil and not locked then
        local _, _, pendingLocked = self.api:Read(self.pendingSell.bag, self.pendingSell.slot)
        locked = pendingLocked
    end
    if locked then
        self.waits = self.waits + 1
        if self.waits >= ErrandRunner.MAX_WAITS then
            self.state.done = self.state.done + (move.count - (self.remaining or move.count))
            self:Finish("stopped", "server")
            return
        end
        self.api:After(ErrandRunner.STEP_SECONDS, function()
            self:Check()
        end)
        return
    end
    local left = itemID == move.itemID and count or 0
    if self.pendingSell ~= nil and self.pendingSell.stage == "sold" then
        self:CheckSell(move)
        return
    end
    if left > self.before - (self.sent or move.count) then
        -- Nothing went: the other side has no room.
        if self.api:CursorHasItem() then
            if self:Closed() then
                return
            end
            self.api:ClearCursor()
        end
        self.state.done = self.state.done + (move.count - (self.remaining or move.count))
        self:Finish("full")
        return
    end
    if self.pendingSell ~= nil then
        self:CheckSell(move)
        return
    end
    if self.sent ~= nil and self.sent < self.remaining then
        -- Topped a partial stack up: the rest goes to the next one.
        -- The same checks as before any move: the window, combat, the
        -- cursor, and the source stack still holding more than the rest.
        self.remaining = self.remaining - self.sent
        self.before = left
        local reason = self:StopReason()
        if reason == nil and (itemID ~= move.itemID or left <= self.remaining
            or (move.floor ~= nil and self.api:CountItem(move.itemID) - self.remaining < move.floor))
        then
            reason = "bags changed"
        end
        -- Incoming: the bags may hold the ceiling plus what this move sent.
        if reason == nil and move.ceiling ~= nil
            and self.api:CountItem(move.itemID) > move.ceiling + (move.count - self.remaining) then
            reason = "bags changed"
        end
        if reason ~= nil then
            self.state.done = self.state.done + (move.count - self.remaining)
            self:Finish("stopped", reason)
            return
        end
        if self:SendPiece(move) then
            self:Wait()
        end
        return
    end
    self:Advance(move)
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

local function itemInfo(environment, itemID)
    local items = type(environment.C_Item) == "table" and environment.C_Item or nil
    local getInfo = items ~= nil and items.GetItemInfo or environment.GetItemInfo
    if type(getInfo) ~= "function" then
        return nil
    end
    return { pcall(getInfo, itemID) }
end

-- The most of an item one stack holds (C_Item.GetItemMaxStackSize, else
-- GetItemInfo's stack count), or nil when the client can't say.
function Api:MaxStack(itemID)
    local items = type(self.environment.C_Item) == "table" and self.environment.C_Item or nil
    if items ~= nil and type(items.GetItemMaxStackSize) == "function" then
        local ok, size = pcall(items.GetItemMaxStackSize, itemID)
        if ok and type(size) == "number" and size > 0 then
            return size
        end
    end
    local results = itemInfo(self.environment, itemID)
    if results ~= nil and results[1] and type(results[9]) == "number" and results[9] > 0 then
        return results[9]
    end
    return nil
end

-- The first stack of itemID on one side with room: bag, slot, room. Nil
-- with no such stack, or when the max stack size is unknown.
function Api:PartialStack(side, itemID)
    local max = self:MaxStack(itemID)
    if max == nil then
        return nil
    end
    local slots = self:Slots(side)
    local index
    for index = 1, #slots do
        if slots[index].itemID == itemID and slots[index].count < max then
            return slots[index].bag, slots[index].slot, max - slots[index].count
        end
    end
    return nil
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

-- How many of an item the bags hold now.
function Api:CountItem(itemID)
    local total = 0
    local slots = self:Slots("bags")
    local index
    for index = 1, #slots do
        if slots[index].itemID == itemID then
            total = total + slots[index].count
        end
    end
    return total
end

-- Buys `count` items of merchant slot `index` (whole bundles).
function Api:Buy(index, count)
    run(self.environment.BuyMerchantItem, index, count)
end

-- The copper a vendor pays for one, or 0 (or nil when not known yet).
function Api:SellPrice(itemID)
    local results = itemInfo(self.environment, itemID)
    if results == nil or not results[1] then
        return nil
    end
    return tonumber(results[12])
end

-- What the open merchant sells for gold: itemID -> { index, price,
-- bundle, maxStack }. Goods costing other currencies are left out. Best
-- guesses: C_MerchantFrame.GetItemInfo (Retail), else GetMerchantItemInfo;
-- GetMerchantItemID and GetMerchantItemMaxStack on both.
function Api:Goods()
    local environment = self.environment
    local goods = {}
    if type(environment.GetMerchantNumItems) ~= "function" or type(environment.GetMerchantItemID) ~= "function" then
        return goods
    end
    local ok, total = pcall(environment.GetMerchantNumItems)
    if not ok or type(total) ~= "number" then
        return goods
    end
    local merchant = type(environment.C_MerchantFrame) == "table" and environment.C_MerchantFrame or nil
    local index
    for index = 1, total do
        local found, itemID = pcall(environment.GetMerchantItemID, index)
        local price, bundle, extended, purchasable
        if merchant ~= nil and type(merchant.GetItemInfo) == "function" then
            local got, info = pcall(merchant.GetItemInfo, index)
            if got and type(info) == "table" then
                price, bundle = info.price, info.stackCount
                extended, purchasable = info.hasExtendedCost, info.isPurchasable
            end
        elseif type(environment.GetMerchantItemInfo) == "function" then
            local got, _, _, itemPrice, quantity, _, isPurchasable, _, extendedCost = pcall(environment.GetMerchantItemInfo,
                index)
            if got then
                price, bundle, extended, purchasable = itemPrice, quantity, extendedCost, isPurchasable
            end
        end
        if found and type(itemID) == "number" and type(price) == "number" and not extended
            and purchasable ~= false and goods[itemID] == nil
        then
            local maxStack
            if type(environment.GetMerchantItemMaxStack) == "function" then
                local got, value = pcall(environment.GetMerchantItemMaxStack, index)
                maxStack = got and tonumber(value) or nil
            end
            goods[itemID] = { index = index, price = price, bundle = math.max(1, tonumber(bundle) or 1),
                maxStack = maxStack }
        end
    end
    return goods
end

function Api:Money()
    local getMoney = self.environment.GetMoney
    if type(getMoney) ~= "function" then
        return 0
    end
    local ok, money = pcall(getMoney)
    return ok and tonumber(money) or 0
end

-- Whether the merchant calls errands need are there.
function Api:MerchantAvailable()
    local environment = self.environment
    return type(environment.GetMerchantNumItems) == "function" and type(environment.GetMerchantItemID) == "function"
        and type(environment.BuyMerchantItem) == "function" and type(environment.GetMoney) == "function"
        and (type(environment.GetMerchantItemInfo) == "function" or (type(environment.C_MerchantFrame) == "table"
            and type(environment.C_MerchantFrame.GetItemInfo) == "function"))
end

-- What merchant slot `index` offers now: itemID and price (copper), or
-- nil.
function Api:MerchantItem(index)
    local environment = self.environment
    if type(environment.GetMerchantItemID) ~= "function" then
        return nil
    end
    local ok, itemID = pcall(environment.GetMerchantItemID, index)
    if not ok then
        return nil
    end
    local price
    local merchant = type(environment.C_MerchantFrame) == "table" and environment.C_MerchantFrame or nil
    if merchant ~= nil and type(merchant.GetItemInfo) == "function" then
        local got, info = pcall(merchant.GetItemInfo, index)
        price = got and type(info) == "table" and info.price or nil
    elseif type(environment.GetMerchantItemInfo) == "function" then
        local got, _, _, itemPrice = pcall(environment.GetMerchantItemInfo, index)
        price = got and itemPrice or nil
    end
    return itemID, price
end

-- Whether attachment slot `index` of the letter holds something.
function Api:Attached(index)
    local getItem = self.environment.GetSendMailItem
    if type(getItem) ~= "function" then
        return true
    end
    local ok, name = pcall(getItem, index)
    return ok and name ~= nil
end

-- What the letter being written holds: itemID -> count.
function Api:LetterItems()
    local items = {}
    local getItem = self.environment.GetSendMailItem
    if type(getItem) ~= "function" then
        return items
    end
    local index
    for index = 1, self:Attachments() do
        local ok, name, itemID, _, count = pcall(getItem, index)
        if ok and name ~= nil and type(itemID) == "number" then
            items[itemID] = (items[itemID] or 0) + (tonumber(count) or 1)
        end
    end
    return items
end

-- The name in the letter's To box, or "".
function Api:Recipient()
    local box = self.environment.SendMailNameEditBox
    if type(box) == "table" and type(box.GetText) == "function" then
        local ok, text = pcall(box.GetText, box)
        return ok and type(text) == "string" and text or ""
    end
    return ""
end

-- Picks up a whole stack.
function Api:Pickup(bag, slot)
    run(container(self.environment, "PickupContainerItem"), bag, slot)
end

-- How many attachments a letter takes (ATTACHMENTS_MAX_SEND, else 12).
function Api:Attachments()
    return tonumber(self.environment.ATTACHMENTS_MAX_SEND) or 12
end

-- The first empty attachment slot of the letter being written, or nil.
function Api:FreeAttachment()
    local getItem = self.environment.GetSendMailItem
    local index
    for index = 1, self:Attachments() do
        local occupied = false
        if type(getItem) == "function" then
            local ok, name = pcall(getItem, index)
            occupied = ok and name ~= nil
        end
        if not occupied then
            return index
        end
    end
    return nil
end

-- How many attachment slots are free.
function Api:FreeAttachments()
    local getItem = self.environment.GetSendMailItem
    local free = 0
    local index
    for index = 1, self:Attachments() do
        local occupied = false
        if type(getItem) == "function" then
            local ok, name = pcall(getItem, index)
            occupied = ok and name ~= nil
        end
        if not occupied then
            free = free + 1
        end
    end
    return free
end

-- Puts what the cursor holds into attachment slot `index`.
function Api:Attach(index)
    run(self.environment.ClickSendMailItemButton, index)
end

-- Opens the Send Mail tab (best guess: MailFrameTab_OnClick(nil, 2)) and
-- fills the recipient. Never sends.
function Api:SetRecipient(name)
    local environment = self.environment
    local sendFrame = environment.SendMailFrame
    local shown = type(sendFrame) == "table" and type(sendFrame.IsShown) == "function" and sendFrame:IsShown()
    if not shown and type(environment.MailFrameTab_OnClick) == "function" then
        pcall(environment.MailFrameTab_OnClick, nil, 2)
    end
    local box = environment.SendMailNameEditBox
    if type(box) == "table" and type(box.SetText) == "function" then
        pcall(box.SetText, box, name)
    end
end

-- Whether the mail calls errands need are there.
function Api:MailAvailable()
    local environment = self.environment
    local box = environment.SendMailNameEditBox
    return type(environment.ClickSendMailItemButton) == "function" and type(box) == "table"
        and type(box.SetText) == "function" and container(environment, "PickupContainerItem") ~= nil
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
