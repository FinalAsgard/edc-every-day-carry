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
    -- Jobs that take items out of the bags (each move gets a floor).
    OUTGOING = { stash = true, sell = true, attach = true },
    -- Where each job's stacks go.
    DESTINATIONS = { stash = "bank", take = "bags", takeStorage = "bags", sell = "sell", buy = "bags", buyStorage = "bags", attach = "mail" },
    -- The jobs at each place, in button order (the mailbox has one
    -- "attach" button per recipient, by name).
    ORDER = { bank = { "stash", "take", "takeStorage" }, merchant = { "sell", "buy", "buyStorage" }, mailbox = {} },
}
addon.Errands = Errands

local Controller = {}
Controller.__index = Controller

-- The Buy button's text: "Buy 8 · 2g 40s", and for storage "Buy 8 for
-- storage · 2g 40s", with " · 3 left" when money didn't cover everything.
function Errands.BuyText(job, buy)
    local label = ErrandPlan.BuyLabel(buy)
    if job == "buyStorage" then
        label = string.gsub(label, "^Buy (%d+)", "Buy %1 for storage", 1)
    end
    return label
end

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
        quotes = {},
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
    if self.places:Place() == "mailbox" then
        return self.api:MailAvailable() == true
    end
    return true
end

-- The plan for the open place: { stash, take } (each { moves, count }), or
-- nil where there are no errands.
-- first: at the mailbox, the recipient whose letter is about to be filled
-- (ErrandPlan.Mail plans it first, from the bags as they are).
function Controller:Plan(first)
    local place = self.places:Place()
    if Errands.ORDER[place] == nil then
        return nil
    end
    local jobs = self.state:Jobs(self.bankCount)
    local extras, shortfalls = {}, {}
    local bagSlots = self.api:Slots("bags")
    local settled = self:Settled(bagSlots)
    local index
    for index = 1, #jobs.leaveBehind do
        local item = jobs.leaveBehind[index]
        -- Only once the saved counts match the bags: an extra worked out
        -- from counts the bags have since left behind could take part of
        -- what the kit keeps.
        if settled(item.itemID) then
            table.insert(extras, { itemID = item.itemID, extra = item.extra, action = item.action,
                recipient = item.recipient, recipientName = item.recipientName })
        end
    end
    for index = 1, #jobs.stillNeed do
        local item = jobs.stillNeed[index]
        -- Likewise a shortfall: the bags may already hold what it lacks.
        if settled(item.itemID) then
            table.insert(shortfalls, { itemID = item.itemID, shortfall = item.shortfall, source = item.source,
                inBank = item.inBank })
        end
    end
    -- Bank overage is storage work: its own Take, kept apart from the Kit's.
    local overage = {}
    for index = 1, #(jobs.overage or {}) do
        local item = jobs.overage[index]
        if settled(item.itemID) then
            table.insert(overage, { itemID = item.itemID, shortfall = item.shortfall, inBank = item.inBank })
        end
    end
    if place == "mailbox" then
        -- Supply sends to alts go in the same letters as Mail extras.
        -- Both draw on the same bags: Mail extras are kept out of the Supply
        -- sends, so together they never dip into this character's own kit.
        local promised = {}
        for index = 1, #extras do
            if extras[index].action == "mail" then
                promised[extras[index].itemID] = (promised[extras[index].itemID] or 0) + (extras[index].extra or 0)
            end
        end
        local supply = self.state.Supply ~= nil and self.state:Supply() or {}
        local sends = addon.SupplyPlan.Sends(self:CreditLetter(supply), promised)
        for index = 1, #sends do
            local send = sends[index]
            local item
            for item = 1, #send.items do
                if settled(send.items[item].itemID) then
                    table.insert(extras, { itemID = send.items[item].itemID, extra = send.items[item].count,
                        action = "mail", recipient = send.recipient, recipientName = send.name })
                end
            end
        end
        return ErrandPlan.Mail({
            extras = extras,
            bagSlots = bagSlots,
            attachments = self.api:FreeAttachments(),
            first = first,
        })
    end
    if place == "merchant" then
        local goods, money = self.api:Goods(), self.api:Money()
        local merchant = ErrandPlan.Merchant({
            extras = extras,
            shortfalls = shortfalls,
            bagSlots = bagSlots,
            sellPrice = function(itemID)
                return self.api:SellPrice(itemID)
            end,
            goods = goods,
            money = money,
        })
        -- What the bank is short of is bought by its own button, from the
        -- money the Kit's buy leaves.
        local storage = {}
        for index = 1, #(jobs.storage or {}) do
            local item = jobs.storage[index]
            -- The same settled-count check: the bags may already hold it.
            if settled(item.itemID) then
                table.insert(storage, { itemID = item.itemID, shortfall = item.shortfall, source = item.source,
                    inBank = 0 })
            end
        end
        merchant.buyStorage = ErrandPlan.Merchant({
            extras = {},
            shortfalls = storage,
            bagSlots = bagSlots,
            goods = goods,
            money = math.max(0, (money or 0) - merchant.buy.cost),
        }).buy
        return merchant
    end
    local withdrawals
    -- A Craft's borrow from the bank's storage amount, once the saved
    -- counts match the bags.
    local borrows = {}
    for index = 1, #(jobs.borrows or {}) do
        if settled(jobs.borrows[index].itemID) then
            table.insert(borrows, jobs.borrows[index])
        end
    end
    if place == "bank" and self.state.Supply ~= nil then
        -- Items the alts' Supply letters need beyond the bags, so the
        -- mailbox has them to attach.
        local supply = self.state:Supply()
        local available = {}
        for _, row in ipairs(supply) do
            -- The same settled-count check as an ordinary shortfall: the bags
            -- may already hold what the withdrawal would bring.
            if settled(row.itemID) then
                table.insert(available, row)
            end
        end
        withdrawals = addon.SupplyPlan.Withdrawals(available)
        -- The overage take and the Supply withdrawal draw on the same stock
        -- over the keep amount: what the alts' letters take comes off the
        -- overage, so each unit is taken once and the keep amount stays.
        local withdrawn = {}
        for _, withdrawal in ipairs(withdrawals) do
            withdrawn[withdrawal.itemID] = (withdrawn[withdrawal.itemID] or 0) + withdrawal.count
        end
        local takes = {}
        for _, item in ipairs(overage) do
            if withdrawn[item.itemID] ~= nil then
                local left = item.shortfall - withdrawn[item.itemID]
                if left > 0 then
                    item.shortfall, item.inBank = left, math.min(item.inBank or left, left)
                    table.insert(takes, item)
                end
            else
                table.insert(takes, item)
            end
        end
        overage = takes
        -- Stock already in the bags for the Supply letters isn't a Stash extra.
        local held = {}
        for _, row in ipairs(supply) do
            local inBags = math.max(0, (row.bags or 0) - (row.reserve or row.ownNeed or 0))
            local reserved = math.min(math.min(row.need or 0, row.spare or 0), inBags)
            if reserved > 0 then
                held[row.itemID] = reserved
            end
        end
        local kept = {}
        for _, item in ipairs(extras) do
            if item.action == "bank" and held[item.itemID] ~= nil then
                local left = (item.extra or 0) - held[item.itemID]
                if left > 0 then
                    item.extra = left
                    table.insert(kept, item)
                end
            else
                table.insert(kept, item)
            end
        end
        extras = kept
    end
    local bankSlots = self.api:Slots("bank")
    local bank = ErrandPlan.Bank({
        extras = extras,
        shortfalls = shortfalls,
        withdrawals = withdrawals,
        borrows = borrows,
        bagSlots = bagSlots,
        bankSlots = bankSlots,
    })
    bank.takeStorage = ErrandPlan.Bank({ extras = {}, shortfalls = overage, bagSlots = bagSlots,
        bankSlots = bankSlots }).take
    return bank
end

-- Whether an item's saved count (CarryState, debounced) matches the bags
-- now: returns function(itemID) -> boolean. Counts without a scan yet
-- count as settled.
function Controller:Settled(bagSlots)
    local counts = self.state.counts
    if counts == nil then
        return function()
            return true
        end
    end
    local live = {}
    local index
    for index = 1, #(bagSlots or {}) do
        local slot = bagSlots[index]
        live[slot.itemID] = (live[slot.itemID] or 0) + (slot.count or 0)
    end
    local worn = self.state.worn or {}
    return function(itemID)
        return (live[itemID] or 0) + (worn[itemID] or 0) == (counts[itemID] or 0)
    end
end

-- The letter being written already holds items for its recipient (an
-- earlier Attach): those count toward that alt's Supply need before the
-- spare bag stock is shared out, so another Attach adds only what's still
-- owed. Mail extras need no credit: they come from the bags, which the
-- attached items have left. Returns Supply rows (copies where credited).
function Controller:CreditLetter(supply)
    if self.api.LetterItems == nil or self.api:FreeAttachments() >= self.api:Attachments() then
        return supply
    end
    local held = self.api:LetterItems()
    local to = ErrandPlan.Recipient(self.api:Recipient(), self.state.characterName)
    local rows = {}
    local index
    for index = 1, #supply do
        local row = supply[index]
        if (held[row.itemID] or 0) > 0 then
            local copy = {}
            local key, value
            for key, value in pairs(row) do
                copy[key] = value
            end
            copy.alts = {}
            local altIndex
            for altIndex = 1, #row.alts do
                local alt = row.alts[altIndex]
                if (held[row.itemID] or 0) > 0 and self:SameName(self:MailName(alt.key, alt.name), to) then
                    local credit = math.min(alt.need or 0, held[row.itemID])
                    held[row.itemID] = held[row.itemID] - credit
                    local credited = {}
                    local field, value
                    for field, value in pairs(alt) do
                        credited[field] = value
                    end
                    credited.need = (alt.need or 0) - credit
                    alt = credited
                end
                table.insert(copy.alts, alt)
            end
            row = copy
        end
        table.insert(rows, row)
    end
    return rows
end

-- The most each item's bag total may be before each incoming move
-- (move.ceiling): the live total plus what this run has brought in before
-- it. More means the shortfall was covered some other way.
function Controller:Ceilings(moves)
    local live = {}
    local slots = self.api:Slots("bags")
    local index
    for index = 1, #slots do
        live[slots[index].itemID] = (live[slots[index].itemID] or 0) + (slots[index].count or 0)
    end
    local moved = {}
    for index = 1, #moves do
        local move = moves[index]
        move.ceiling = (live[move.itemID] or 0) + (moved[move.itemID] or 0)
        moved[move.itemID] = (moved[move.itemID] or 0) + move.count
    end
    return moves
end

-- A guard for a run over `moves` (ErrandRunner): stops it with "kit
-- changed" when the kit's minimum or maximum for any of their items
-- changes (another Mission profile picked, a list edited).
function Controller:KitGuard(moves)
    local function signature()
        local requirements = self.state.Requirements ~= nil and self.state:Requirements() or {}
        local parts, seen = {}, {}
        local index
        for index = 1, #moves do
            local itemID = moves[index].itemID
            if not seen[itemID] then
                seen[itemID] = true
                local requirement = requirements[itemID]
                table.insert(parts, itemID .. "=" .. tostring(requirement ~= nil and requirement.min or "-") .. "/"
                    .. tostring(requirement ~= nil and requirement.max or "-"))
            end
        end
        return table.concat(parts, ",")
    end
    local planned = signature()
    return function()
        if signature() ~= planned then
            return "kit changed"
        end
        return nil
    end
end

-- The least each item's bag total may fall to before each outgoing move
-- (move.floor): the live total less what this run moves up to and
-- including it. A drop in any stack since planning stops the run before
-- it takes what the kit keeps.
function Controller:Floors(moves)
    local live = {}
    local slots = self.api:Slots("bags")
    local index
    for index = 1, #slots do
        live[slots[index].itemID] = (live[slots[index].itemID] or 0) + (slots[index].count or 0)
    end
    local moved = {}
    for index = 1, #moves do
        local move = moves[index]
        moved[move.itemID] = (moved[move.itemID] or 0) + move.count
        move.floor = (live[move.itemID] or 0) - moved[move.itemID]
    end
    return moves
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
    if self.places:Place() == "mailbox" then
        return self:MailButtons(plan, run)
    end
    local order = Errands.ORDER[self.places:Place()]
    local index
    for index = 1, #order do
        local job = order[index]
        local label
        if run ~= nil and run.job == job and run.status == "running" then
            label = ErrandPlan.Progress(job, run.done, run.total)
        elseif plan[job].count > 0 then
            if job == "buy" or job == "buyStorage" then
                -- What a click on this button may spend (Start checks it).
                self.quotes[job] = Errands.BuyText(job, plan[job])
            end
            if run ~= nil and run.job == job and run.status == "full" then
                label = ErrandPlan.Full(job, plan[job].count)
                if job == "buy" or job == "buyStorage" then
                    -- The click spends: show what.
                    label = label .. " · " .. self.quotes[job]
                end
            elseif job == "buy" or job == "buyStorage" then
                label = self.quotes[job]
            else
                label = ErrandPlan.Label(job, plan[job].count)
            end
        end
        if label ~= nil then
            table.insert(buttons, {
                job = job,
                label = label,
                primary = #buttons == 0 and job ~= "buyStorage" and job ~= "takeStorage",
                section = (job == "buyStorage" or job == "takeStorage") and "storage" or nil,
                onClick = function()
                    self:Start(job)
                end,
            })
        end
    end
    return buttons
end

-- Whether the letter being written belongs to someone other than `name`:
-- it holds items, or the player has typed another name (a letter they
-- started themselves). Then Attach for `name` waits until it's sent or
-- cleared, so EDC never readdresses a letter or mixes two characters'
-- items.
function Controller:LetterBelongsElsewhere(name)
    local typed = self.api:Recipient()
    local started = self.api:FreeAttachments() < self.api:Attachments() or (typed ~= nil and typed ~= "")
    -- Both sides the same way: "Thrall-Realm" typed on Thrall's realm is
    -- "Thrall".
    return started and not self:SameName(typed, name)
end

-- The name a letter to recipient key `key` is addressed to: the saved
-- full name (Forever "First Last") when the state knows it, else
-- `fallback` (the shown name). Realm trimmed as ErrandPlan.Recipient does.
function Controller:MailName(key, fallback)
    local name = self.state.MailName ~= nil and self.state:MailName(key) or nil
    return ErrandPlan.Recipient(name or fallback, self.state.characterName)
end

-- Whether two recipient names are the same character: realm normalized
-- (ErrandPlan.Recipient) and without case ("thrall" typed is Thrall).
function Controller:SameName(a, b)
    local current = self.state.characterName
    return string.lower(ErrandPlan.Recipient(a, current) or "") == string.lower(ErrandPlan.Recipient(b, current) or "")
end

-- One "Attach for <name>" per recipient with Mail extras waiting; job
-- "attach:<key>".
function Controller:MailButtons(letters, run)
    local buttons = {}
    local index
    for index = 1, #letters do
        local letter = letters[index]
        letter.current = self.state.characterName
        local job = "attach:" .. letter.recipient
        local label
        local mine = run ~= nil and run.job == "attach" and run.target == letter.recipient
        if mine and run.status == "running" then
            label = ErrandPlan.Progress("attach", run.done, run.total)
        elseif self:LetterBelongsElsewhere(self:MailName(letter.recipient, letter.name)) then
            label = ErrandPlan.AttachLabel(letter) .. " · the open letter is for someone else"
        elseif #letter.moves == 0 or (mine and run.status == "full") then
            label = ErrandPlan.Full("attach", letter.count + letter.left)
        else
            label = ErrandPlan.AttachLabel(letter)
        end
        table.insert(buttons, {
            job = job,
            label = label,
            primary = index == 1,
            onClick = function()
                self:Start(job)
            end,
        })
    end
    return buttons
end

-- Fills the letter for `recipient` and attaches its stacks.
function Controller:StartMail(recipient)
    local letters = self:Plan(recipient)
    local index
    for index = 1, #letters do
        local letter = letters[index]
        local name = self:MailName(letter.recipient, letter.name)
        if letter.recipient == recipient and #letter.moves > 0 and not self:LetterBelongsElsewhere(name) then
            -- The address changes only when the run can start at once.
            if self.api:InCombat() or self.api:CursorHasItem() then
                return false
            end
            self.api:SetRecipient(name)
            local moves = self:Floors(letter.moves)
            return self.runner:Run("attach", "mailbox", "mail", moves, letter.count, recipient, self:KitGuard(moves))
        end
    end
    return false
end

-- Plans again and runs `job` (the next click finishes a stopped run).
function Controller:Start(job)
    if self.runner:IsRunning() or not self:Enabled() then
        return false
    end
    local recipient = string.match(job, "^attach:(.+)$")
    if recipient ~= nil then
        if self.places:Place() ~= "mailbox" then
            return false
        end
        return self:StartMail(recipient)
    end
    local plan = self:Plan()
    if plan == nil or plan[job] == nil or plan[job].count == 0 then
        return false
    end
    if (job == "buy" or job == "buyStorage") and Errands.BuyText(job, plan[job]) ~= self.quotes[job] then
        -- The money or the offer changed since the button was drawn: show
        -- the new quote, and spend only on a click that saw it.
        self.runner:Changed()
        return false
    end
    local moves = plan[job].moves
    if Errands.OUTGOING[job] then
        moves = self:Floors(moves)
    else
        moves = self:Ceilings(moves)
    end
    return self.runner:Run(job, self.places:Place(), Errands.DESTINATIONS[job], moves, plan[job].count, nil,
        self:KitGuard(moves))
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
