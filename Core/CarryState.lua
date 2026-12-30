local _, addon = ...

-- The character's carry check in one place: the Base kit (the Universal
-- list and the character's own list), the modifier
-- lists it links from the library, its Mission Profiles (the selected one
-- says which lists are on), the bag counts the
-- scanner reports, and the summary the Kit check draws. Views listen with
-- OnChange and redraw. Pure Lua: the bag counts and item names come in from
-- the adapters.
local ActiveRequirements = addon.ActiveRequirements
local CarrySummary = addon.CarrySummary
local EditableList = addon.EditableList
local Profiles = addon.Profiles
local Ignores = addon.Ignores

local CarryState = {
    BASE = ActiveRequirements.BASE,
}
addon.CarryState = CarryState

local State = {}
State.__index = State

-- Redraws after an edit that worked; passes its result on.
local function changedIf(state, ok, reason)
    if ok ~= nil then
        state:Changed()
    end
    return ok, reason
end

-- options:
--   base          the character's saved character list (an item-entry
--                 array, edited in place so it saves with the character)
--   universal     the account-wide Universal list (an item-entry array,
--                 shared by every character; optional)
--   characterName the character's name: what the character list is called
--                 in the sources (default "Base")
--   nameOf        function(itemID) -> name, for sorting
--   library       the Library (optional: without it, only Base applies)
--   characterKey  this character's key in the library
--   recipeContext function() -> professions, available: the character's
--                 professions ({ { key, name } }, nil when they can't be read)
--                 and whether this client can read recipes (optional)
--   clock         function() -> the time in seconds, stamped on the requests
--                 this character saves (optional: without it none are saved)
--   supplyCredit  function(rows) -> the Supply rows with the open letter's
--                 items credited (Errands:CreditLetter; optional, also
--                 SetSupplyCredit)
function CarryState.Create(options)
    local state = setmetatable({
        base = options.base,
        universal = options.universal or {},
        characterName = options.characterName,
        nameOf = options.nameOf,
        library = options.library,
        characterKey = options.characterKey,
        recipeContext = options.recipeContext,
        supplyCredit = options.supplyCredit,
        clock = options.clock,
        counts = {},
        listeners = {},
        editors = {},
    }, State)
    state.baseList = EditableList.Create(state.base, function()
        state:Changed()
    end)
    state.universalList = EditableList.Create(state.universal, function()
        state:Changed()
    end)
    return state
end

function State:OnChange(listener)
    table.insert(self.listeners, listener)
end

function State:Changed()
    self:SaveRequests()
    local index
    for index = 1, #self.listeners do
        self.listeners[index](self)
    end
end

-- New bag counts (bags, reagent bag and worn gear together), and the worn
-- part alone (optional: for Supply, which mails from the bags only). An
-- unlocked ignore whose item is now carried ends.
function State:SetCounts(counts, worn)
    local before = self.counts
    self.counts = counts or {}
    self:TakeFromMailbox(before)
    self.worn = worn or {}
    self.countsSeen = true
    local record = self:Character()
    if record ~= nil then
        Ignores.OnCarriedCounts(record, self.counts)
    end
    self:Changed()
end

-- How long after the mailbox closes a rise in the bags still counts as
-- taken from a letter: the bag scan is throttled, so the last pickup can be
-- counted just after the mailbox shuts.
CarryState.MAILBOX_GRACE_SECONDS = 1

-- Whether the mailbox is open (PlaceWatcher): a rise in an item's bag count
-- then is the player taking it from a letter.
function State:SetMailboxOpen(open)
    if self.mailboxOpen and open ~= true then
        self.mailboxClosedAt = self.clock ~= nil and self.clock() or nil
    end
    self.mailboxOpen = open == true
end

-- How to tell whether a bag rescan is pending (function -> boolean): the
-- bag counts are stale until it runs, so the live-need trim waits for it.
function State:SetBagScanPending(pending)
    self.bagScanPending = pending
end

-- Whether the bank is open (PlaceWatcher). Closing it saves the requests
-- again, so the live-need trim (ClearIncoming) catches up on coherent
-- bag and bank counts.
function State:SetBankOpen(open)
    local closing = self.bankOpen and open ~= true
    self.bankOpen = open == true
    if closing then
        self:SaveRequests()
    end
end

-- Whether a rise in the bags now is taken from a letter: the mailbox is
-- open, or closed within MAILBOX_GRACE_SECONDS.
function State:AtMailbox()
    if self.mailboxOpen then
        return true
    end
    return self.mailboxClosedAt ~= nil and self.clock ~= nil
        and self.clock() - self.mailboxClosedAt <= CarryState.MAILBOX_GRACE_SECONDS
end

-- At the mailbox (AtMailbox), a rise in an item's bag count from `before`
-- is taken off what is in the mail to this character, oldest first.
function State:TakeFromMailbox(before)
    local record = self:Character()
    if not self:AtMailbox() or record == nil or type(record.incoming) ~= "table" or #record.incoming == 0 then
        return
    end
    local itemID, count
    for itemID, count in pairs(self.counts) do
        local rise = count - ((before or {})[itemID] or 0)
        if rise > 0 then
            addon.SupplyRequests.Take(record.incoming, itemID, rise)
        end
    end
end

function State:SourceOptions()
    return {
        universal = self.universal,
        character = self.base,
        characterName = self.characterName,
        library = self.library,
        characterKey = self.characterKey,
        record = self:Character(),
    }
end

-- Universal, the character list, then each active modifier by name; and
-- the modifiers' names.
function State:Sources()
    return ActiveRequirements.Sources(self:SourceOptions())
end

-- How this character makes itemID (RecipeBook.Lookup): status, recipe, extra.
function State:RecipeStatus(itemID)
    local record = self:Character()
    local professions, available
    if self.recipeContext ~= nil then
        professions, available = self.recipeContext()
    end
    return addon.RecipeBook.Lookup(record ~= nil and record.recipes or nil, itemID, professions, available)
end

-- The recipes this character knows that use itemID as a reagent
-- (RecipeBook.ByReagent), for the Craft into submenu.
function State:CraftRecipes(itemID)
    local record = self:Character()
    return addon.RecipeBook.ByReagent(record ~= nil and record.recipes or nil, itemID)
end

-- CraftRecipes shaped for RouteMenus.Action: { { recipeID, label } ... },
-- labelled with the crafted item's name.
function State:CraftMenuRecipes(itemID)
    local recipes = self:CraftRecipes(itemID)
    local menu = {}
    local index
    for index = 1, #recipes do
        local name = self.nameOf ~= nil and self.nameOf(recipes[index].itemID) or nil
        table.insert(menu, { recipeID = recipes[index].recipeID,
            label = name or ("item " .. tostring(recipes[index].itemID)) })
    end
    return menu
end

-- The craft this character's Craft disposition for itemID asks for with
-- `extra` surplus: { recipeID, itemID (the output), perCraft, count }, with
-- count rounded up (RecipeBook.CraftCount). Nil without a saved recipe, or
-- one the character no longer knows.
function State:CraftOffer(itemID, extra)
    local record = self:Character()
    local recipeID = addon.CharacterRoutes.ActionRecipe(record, itemID)
    if recipeID == nil then
        return nil
    end
    local recipes = self:CraftRecipes(itemID)
    local index
    for index = 1, #recipes do
        if recipes[index].recipeID == recipeID then
            return { recipeID = recipeID, itemID = recipes[index].itemID, perCraft = recipes[index].perCraft,
                count = addon.RecipeBook.CraftCount(extra, recipes[index].perCraft),
                tools = recipes[index].tools, places = recipes[index].places, reagents = recipes[index].reagents }
        end
    end
    return nil
end

-- A function itemID -> the bag + bank items already spoken for: the Kit's
-- need (Requirements min), the storage amount, and what the alts' Supply
-- sends. A Craft into's other reagents come only from what is left.
function State:SpokenFor()
    local requirements = self:Requirements()
    local storage = self:Storage()
    local sent = addon.SupplyPlan ~= nil and addon.SupplyPlan.Sent(self:CreditSupply(self:SupplyRows())) or {}
    return function(itemID)
        local requirement = requirements[itemID]
        return (requirement ~= nil and requirement.min or 0) + (storage[itemID] or 0) + (sent[itemID] or 0)
    end
end

-- CraftOffer plus whether the bank can cover the round-up borrow
-- (RecipeBook.Borrow): { offer, plan }, plan.covered false means nothing is
-- crafted and the surplus stays in the bags with an alert. Nil without an
-- offer.
-- ledger (optional): what earlier plans of the same pass already use,
-- itemID -> count. Plans share one ledger so a reagent two recipes both need
-- is allocated once; a plan that no longer fits is uncovered (nothing is
-- crafted, shown in red). The ledger takes this plan's primary reagent and
-- holds when it is covered.
function State:CraftPlan(itemID, extra, ledger)
    local offer = self:CraftOffer(itemID, extra)
    if offer == nil then
        return nil
    end
    local plan = addon.RecipeBook.Borrow(extra, offer.perCraft, self:Storage()[itemID], self:BankCount(itemID))
    -- The recipe's other reagents: the bags cover them, or the bank tops up
    -- the shortfall (plan.holds, held like a tool in the Kit); when the two
    -- together fall short nothing is crafted (plan.missing, shown in red).
    if plan.covered and plan.count > 0 then
        local record = self:Character()
        local others = addon.RecipeBook.OtherReagents(offer.reagents, itemID, plan.count, function(reagentID)
            return Ignores.IsIgnored(record, Ignores.RECIPES, reagentID)
        end)
        -- Bags and bank first: what the Kit needs, the bank's storage
        -- amount and what the alts' Supply sends are not the craft's to use.
        local spoken
        local holds, missing = addon.RecipeBook.CoverOthers(others, function(reagentID)
            return self.counts[reagentID] or 0
        end, function(reagentID)
            return self:BankCount(reagentID) or 0
        end, function(reagentID)
            spoken = spoken or self:SpokenFor()
            return spoken(reagentID) + (ledger ~= nil and ledger[reagentID] or 0)
        end)
        plan.others = others
        if #missing > 0 then
            plan.covered = false
            plan.missing = missing
        else
            plan.holds = holds
        end
    end
    if ledger ~= nil and plan.covered and plan.count > 0 then
        local at
        for at = 1, #(plan.holds or {}) do
            local hold = plan.holds[at]
            ledger[hold.itemID] = (ledger[hold.itemID] or 0) + hold.count
        end
        ledger[itemID] = (ledger[itemID] or 0) + plan.count * offer.perCraft
    end
    return { offer = offer, plan = plan }
end

-- The Craft into plans of a summary's Leave behind rows, itemID -> CraftPlan
-- result, worked out in row order over one shared ledger. Kept on the summary
-- so every reader of it sees the same plans.
function State:CraftPlans(summary)
    if summary.craftPlans ~= nil then
        return summary.craftPlans
    end
    local plans, ledger = {}, {}
    local index
    for index = 1, #(summary.leaveBehind or {}) do
        local row = summary.leaveBehind[index]
        if plans[row.itemID] == nil then
            local routes = self:Routes(row.itemID)
            if routes.action == "craft" and not routes.undecided then
                plans[row.itemID] = self:CraftPlan(row.itemID, row.extra, ledger) or false
            end
        end
    end
    summary.craftPlans = plans
    return plans
end

-- One row's plan from CraftPlans (nil when it has none).
function State:CraftPlanFor(summary, itemID, extra)
    local plans = self:CraftPlans(summary)
    local plan = plans[itemID]
    if plan == nil then
        return self:CraftPlan(itemID, extra)
    end
    return plan or nil
end

-- This character's own count of itemID: bags plus its last-seen bank.
function State:OwnStock(itemID)
    local record = self:Character()
    local bank = record ~= nil and addon.BankSnapshot ~= nil and addon.BankSnapshot.Count(record.bank, itemID) or 0
    return (self.counts[itemID] or 0) + (bank or 0)
end

-- The ID of an item in this character's bags or last-seen bank whose name
-- is `name`, or nil (a craft tool scanned without an item ID).
function State:OwnItemNamed(name)
    if self.nameOf == nil or type(name) ~= "string" then
        return nil
    end
    local record = self:Character()
    local bank = record ~= nil and type(record.bank) == "table" and record.bank.counts or nil
    local found
    local _, counts
    for _, counts in ipairs({ self.counts or {}, type(bank) == "table" and bank or {} }) do
        local itemID, count
        for itemID, count in pairs(counts) do
            if (count or 0) > 0 and self.nameOf(itemID) == name and (found == nil or itemID < found) then
                found = itemID
            end
        end
    end
    return found
end

-- Whether this character crafts itemID for the alts: its own source is Craft
-- (self), or it has none (Craft (self) is assumed for Supply and its
-- reagents only; nothing is written). A source the crafter set wins.
function State:CraftsForAlts(itemID)
    local record = self:Character()
    if record == nil then
        return false
    end
    local key, routeNames = self:RouteCharacters()
    local source = addon.CharacterRoutes.Resolve(record, itemID, key, routeNames).source
    return source == "craft" or source == nil
end

-- DerivedNeeds.Build over the lists' requirements, with `supply` (itemID ->
-- items the alts need crafted) or without.
function State:Derive(requirements, supply, supplySent)
    local record = self:Character()
    local key, routeNames = self:RouteCharacters()
    return addon.DerivedNeeds.Build({
        requirements = requirements,
        isCraftSelf = function(itemID)
            return addon.CharacterRoutes.Resolve(record, itemID, key, routeNames).source == "craft"
        end,
        supply = supply,
        supplySent = supplySent,
        supplyEligible = function(itemID)
            return self:CraftsForAlts(itemID)
        end,
        -- What is in the mail is not crafted again (nor its reagents
        -- gathered), but it is not carried: the Kit stays short until pickup.
        stock = function(itemID)
            local mail = self:MailFor(itemID)
            return self:OwnStock(itemID) + (mail ~= nil and mail.count or 0)
        end,
        carried = function(itemID)
            return self.counts[itemID] or 0
        end,
        recipe = function(itemID)
            return self:RecipeStatus(itemID)
        end,
        ignored = function(itemID)
            return Ignores.IsIgnored(record, Ignores.RECIPES, itemID)
        end,
    })
end

-- The requirements with only this character's own derived needs added: what
-- Supply measures the crafter's own kit by (no alts' crafts, so no loop).
function State:OwnRequirements()
    local requirements = ActiveRequirements.Build(self:SourceOptions())
    if self:Character() == nil then
        return requirements
    end
    return addon.DerivedNeeds.Apply(requirements, self:Derive(requirements).derived, self.nameOf)
end

-- The lists' requirements, their names, and the Craft (self) derivation
-- (DerivedNeeds.Build) over them, with the alts' crafts added: what the
-- alts' Supply needs crafted counts toward the crafts, and its reagents join
-- the derived needs (marked `supply`, so they never count toward the glow).
function State:Derivation()
    local requirements, names = ActiveRequirements.Build(self:SourceOptions())
    local record = self:Character()
    if record == nil then
        return requirements, names, { crafts = {}, derived = {} }
    end
    -- The credited plan: what the open letter already holds for an alt is
    -- neither crafted again nor counted as stock handed over.
    local rows = self:CreditSupply(self:SupplyRows(nil, requirements))
    local supply
    local index
    for index = 1, #rows do
        local craft = addon.SupplyPlan.CraftCount(rows[index])
        if craft > 0 then
            supply = supply or {}
            supply[rows[index].itemID] = craft
        end
    end
    return requirements, names, self:Derive(requirements, supply, addon.SupplyPlan.Sent(rows))
end

-- What applies right now: the lists' requirements with the derived reagent
-- needs added (DerivedNeeds.Apply).
function State:Requirements()
    local requirements, _, derivation = self:Derivation()
    return addon.DerivedNeeds.Apply(requirements, derivation.derived, self.nameOf)
end

-- The Craft (self) items with their shortfall, crafts and recipe status.
function State:Crafts()
    local _, _, derivation = self:Derivation()
    return derivation.crafts
end

-- What is in the mail to this character for itemID, with who sent it by
-- name: { count, from = { names } }, or nil when nothing is.
function State:MailFor(itemID)
    local record = self:Character()
    if record == nil or type(record.incoming) ~= "table" or #record.incoming == 0 then
        return nil
    end
    local now = self.clock ~= nil and self.clock() or nil
    local mail = addon.SupplyRequests.Mail(record.incoming, itemID, now)
    if mail == nil then
        return nil
    end
    local _, names = self:RouteCharacters()
    local from = {}
    local at
    for at = 1, #mail.from do
        table.insert(from, names[mail.from[at]] or mail.from[at])
    end
    return { count = mail.count, from = from }
end

-- Marks each Still need item with what is in the mail to this character for
-- it: `inMail` = { count, from = { names } }. In the mail is not carried (the
-- Kit stays short), but the errands leave out the part it covers.
function State:AnnotateMail(summary)
    local index
    for index = 1, #summary.stillNeed do
        local item = summary.stillNeed[index]
        item.inMail = self:MailFor(item.itemID)
    end
end

-- The crafts planned right now, for what they need besides reagents
-- (CraftTools.Plan): { { itemID (crafted), recipe } ... }. A Craft source need
-- with crafts to make, a Craft into row whose borrow the bank covers, and a
-- storage shortfall sourced Craft (self).
function State:PlannedCrafts(summary, crafts)
    local planned = {}
    local ids = {}
    local itemID
    for itemID in pairs(crafts or {}) do
        table.insert(ids, itemID)
    end
    table.sort(ids)
    local index
    for index = 1, #ids do
        local craft = crafts[ids[index]]
        if craft.status == "known" and (craft.crafts or 0) > 0 then
            local status, recipe = self:RecipeStatus(ids[index])
            if status == "known" then
                table.insert(planned, { itemID = ids[index], recipe = recipe })
            end
        end
    end
    for index = 1, #summary.leaveBehind do
        local row = summary.leaveBehind[index]
        local routes = self:Routes(row.itemID)
        if routes.action == "craft" and not routes.undecided then
            local into = self:CraftPlanFor(summary, row.itemID, row.extra)
            if into ~= nil and into.plan.covered and into.plan.count > 0 then
                table.insert(planned, { itemID = into.offer.itemID,
                    recipe = { tools = into.offer.tools, places = into.offer.places },
                    reagents = into.plan.holds, crafts = into.plan.count })
            end
        end
    end
    local needs = self:StorageNeeds()
    for index = 1, #needs do
        local need = needs[index]
        local uncovered = need.need - (need.inMail ~= nil and need.inMail.count or 0)
        if uncovered > 0 and self:Routes(need.itemID).source == "craft" then
            local status, recipe = self:RecipeStatus(need.itemID)
            if status == "known" then
                table.insert(planned, { itemID = need.itemID, recipe = recipe })
            end
        end
    end
    return planned
end

-- own (optional): OwnRequirements already worked out, to measure by this
-- character's own needs alone (no alts' crafts): what its requests' storage
-- part is worked out from, so a supplier's demand is never passed on.
-- A tool a planned craft needs is held like a need of 1 (CraftTools): the
-- plan is worked out from a first summary, which is then rebuilt with the
-- holds. `craftNotes` (crafted item -> missing tools and places) rides along.
function State:Summary(own)
    local applied, names, crafts
    if own ~= nil then
        applied = own
    else
        local requirements, derivation
        requirements, names, derivation = self:Derivation()
        applied = addon.DerivedNeeds.Apply(requirements, derivation.derived, self.nameOf)
        crafts = derivation.crafts
    end
    local summary = self:BuildSummary(applied, names, crafts)
    if own ~= nil or addon.CraftTools == nil or self.planningTools then
        return summary
    end
    local plan
    self.planningTools = true
    local ok, result = pcall(function()
        return addon.CraftTools.Plan(self:PlannedCrafts(summary, crafts), function(itemID)
            return self:OwnStock(itemID)
        end, function(name)
            return self:OwnItemNamed(name)
        end)
    end)
    self.planningTools = nil
    if not ok then
        error(result, 0)
    end
    plan = result
    if next(plan.holds) ~= nil then
        local held = self:CoveredIntos(summary)
        summary = self:BuildSummary(addon.CraftTools.Hold(applied, plan.holds, self.nameOf), names, crafts)
        summary, plan = self:SettleCraftHolds(summary, applied, names, crafts, held, plan)
    end
    summary.craftNotes = plan.notes
    return summary
end

-- The Craft into plans that will run: itemID -> their craft count.
function State:CoveredIntos(summary)
    local covered = {}
    local at
    for at = 1, #(summary.leaveBehind or {}) do
        local row = summary.leaveBehind[at]
        local routes = self:Routes(row.itemID)
        if routes.action == "craft" and not routes.undecided then
            local into = self:CraftPlanFor(summary, row.itemID, row.extra)
            if into ~= nil and into.plan.covered and into.plan.count > 0 then
                covered[row.itemID] = into.plan.count
            end
        end
    end
    return covered
end

-- The holds were worked out from the first summary. Holding them can shrink
-- a surplus enough that a plan once uncovered now crafts, with no hold of
-- its own: plan again from the rebuilt summary, a few times. If the plans
-- still keep moving, the ones that were never held craft nothing (when
-- unsure, craft nothing and alert). `held` is what the holds were made for
-- (CoveredIntos): a plan that now crafts more than it was held for (another
-- plan's hold on its surplus went) is not held enough either.
function State:SettleCraftHolds(summary, applied, names, crafts, held, plan)
    local function unheld(covered, itemID)
        return covered[itemID] > (held[itemID] or 0)
    end
    local itemID
    local pass
    for pass = 1, 3 do
        local covered = self:CoveredIntos(summary)
        local fresh = false
        for itemID in pairs(covered) do
            if unheld(covered, itemID) then
                fresh = true
            end
        end
        if not fresh then
            return summary, plan
        end
        self.planningTools = true
        local ok, result = pcall(function()
            return addon.CraftTools.Plan(self:PlannedCrafts(summary, crafts), function(id)
                return self:OwnStock(id)
            end, function(name)
                return self:OwnItemNamed(name)
            end)
        end)
        self.planningTools = nil
        if not ok then
            error(result, 0)
        end
        plan, held = result, covered
        summary = self:BuildSummary(addon.CraftTools.Hold(applied, plan.holds, self.nameOf), names, crafts)
    end
    local covered = self:CoveredIntos(summary)
    for itemID in pairs(covered) do
        if unheld(covered, itemID) then
            local into = summary.craftPlans[itemID]
            into.plan.covered = false
            into.plan.missing = into.plan.missing or {}
        end
    end
    return summary, plan
end

function State:BuildSummary(applied, names, crafts)
    local summary = CarrySummary.Build({
        requirements = applied,
        carried = self.counts,
        nameOf = self.nameOf,
        activeLists = names,
        crafts = crafts,
    })
    self:AnnotateMail(summary)
    -- The bags' surplus tops up the bank to its keep amounts first.
    if addon.StorageList == nil or addon.BankSnapshot == nil then
        return summary
    end
    local function bankCount(itemID)
        return self:BankCount(itemID)
    end
    local function bagStock(itemID)
        return math.max(0, (self.counts[itemID] or 0) - ((self.worn or {})[itemID] or 0))
    end
    -- An explicit Bank on a stored item banks everything: its keep amount is
    -- a minimum, so the bank holding more is not overage.
    local bankMinimum = {}
    local storedID
    for storedID in pairs(self:Storage()) do
        local routes = self:Routes(storedID)
        if routes.actionSet and routes.action == "bank" and not routes.actionForgotten then
            bankMinimum[storedID] = true
        end
    end
    local overage, draws = addon.StorageList.Overage(summary, self:Storage(), bankCount, self.nameOf,
        function(itemID)
            if applied[itemID] == nil then
                return nil
            end
            return self.counts[itemID] or 0, applied[itemID].max
        end, function(itemID)
            return bankMinimum[itemID] == true
        end)
    -- A Bank disposition leaves the overage where it is (its stacks still
    -- show red): only a disposition that sends it elsewhere takes it out.
    local sent = {}
    local at
    for at = 1, #overage do
        local routes = self:Routes(overage[at].itemID)
        if routes.action ~= "bank" and not routes.undecided then
            table.insert(sent, overage[at])
        end
    end
    overage = sent
    summary.overage, summary.bankDraws, summary.bankMinimum = overage, draws, bankMinimum
    summary = addon.StorageList.Split(summary, self:Storage(), bankCount, {
        tracked = function(itemID)
            return applied[itemID] ~= nil
        end,
        have = bagStock,
        -- A stored item's bag stock above its carry minimum may all go to
        -- the bank, extras allowed or not.
        spare = function(itemID)
            local above = (self.counts[itemID] or 0) - (applied[itemID].min or 0)
            return math.max(0, math.min(bagStock(itemID), above))
        end,
        nameOf = self.nameOf,
        -- Surplus set aside for a craft stays in the bags: the Stash errand
        -- leaves it alone.
        earmarked = function(itemID)
            local routes = self:Routes(itemID)
            return routes.action == "craft" and not routes.undecided and self:CraftOffer(itemID, 1) ~= nil
        end,
    })
    -- A planned Craft into counts the bank in its pool (RecipeBook.Borrow):
    -- its Take already brings the bank under its storage amount, so the
    -- overage is not taken out a second time.
    local planned = {}
    for at = 1, #summary.leaveBehind do
        local row = summary.leaveBehind[at]
        local routes = self:Routes(row.itemID)
        if routes.action == "craft" and not routes.undecided then
            local into = self:CraftPlanFor(summary, row.itemID, row.extra)
            if into ~= nil and into.plan.covered and into.plan.count > 0 then
                planned[row.itemID] = true
            end
        end
    end
    sent = {}
    for at = 1, #overage do
        if not planned[overage[at].itemID] then
            table.insert(sent, overage[at])
        end
    end
    overage = sent
    summary.overage = overage
    -- Bank overage is storage work: the Kit is complete without it.
    return summary
end

-- The character list's editor (EditableList). The base list's own edits
-- below go through it.
function State:BaseList()
    return self.baseList
end

-- The Universal list's editor (EditableList): edits show for every
-- character, since they all share the one list.
function State:UniversalList()
    return self.universalList
end

-- Whether the Base kit (Universal and the character list) has no items.
function State:BaseKitEmpty()
    return #self.base == 0 and #self.universal == 0
end

local EDITS = { "Add", "Remove", "Replace", "Clear", "CanUndo", "Undo", "SetCount", "SetMode", "SetAllowExtras" }
local index
for index = 1, #EDITS do
    local name = EDITS[index]
    State[name] = function(self, ...)
        return self.baseList[name](self.baseList, ...)
    end
end

-- Modifier lists ---------------------------------------------------------

-- This character's lists grouped by category (Library:Groups).
function State:Groups()
    if self.library == nil then
        return {}
    end
    return self.library:Groups(self.characterKey)
end

-- The names of the modifiers switched on, by name.
function State:ActiveNames()
    local _, names = self:Sources()
    return names
end

function State:Categories()
    if self.library == nil then
        return {}
    end
    return self.library:Categories()
end

-- Every category in tree order with its label ("Professions ›
-- Blacksmithing"), for pickers: Library:CategoryTree.
function State:CategoryTree()
    if self.library == nil then
        return {}
    end
    return self.library:CategoryTree()
end

function State:List(id)
    return self.library ~= nil and self.library:Get(id) or nil
end

function State:IsActive(id)
    return self.library ~= nil and self.library:IsActive(self.characterKey, id)
end

-- Creates a list in category `categoryId` (nil: Uncategorized), linked to
-- this character. Returns its id, or nil and why.
function State:CreateList(name, categoryId)
    if self.library == nil then
        return nil, "no library"
    end
    local id, reason = self.library:CreateList(name, self.characterKey, categoryId)
    if id ~= nil then
        self:Changed()
    end
    return id, reason
end

-- Ignore on this character ----------------------------------------------

-- Whether list `listId` can have ignores: Universal, the character's own
-- list or a linked list. Never without a library (there's no character
-- record to keep them in).
function State:CanIgnore(listId)
    if self:Character() == nil then
        return false
    end
    return listId == Ignores.UNIVERSAL or listId == Ignores.CHARACTER or listId == Ignores.RECIPES
        or (listId ~= nil and self:IsLinked(listId))
end

-- Ignores item `itemID` on list `listId` for this character, locked when
-- it's carried right now.
function State:Ignore(listId, itemID)
    local record = self:Character()
    if record == nil then
        return nil, "no library"
    end
    if not self:CanIgnore(listId) then
        return nil, "not linked"
    end
    local ok, reason = Ignores.Ignore(record, listId, itemID, self.counts[itemID])
    if ok then
        self:Changed()
    end
    return ok, reason
end

function State:Unignore(listId, itemID)
    local record = self:Character()
    if record == nil then
        return nil, "no library"
    end
    Ignores.Unignore(record, listId, itemID)
    self:Changed()
    return true
end

function State:IsIgnored(listId, itemID)
    local record = self:Character()
    return record ~= nil and listId ~= nil and Ignores.IsIgnored(record, listId, itemID)
end

-- What this character ignores on the lists that count right now (Universal,
-- its own list, and the picked profile's lists), as { listId, itemID,
-- locked, listName }. Ignores on lists the profile leaves off are kept but
-- not listed.
function State:Ignored()
    local record = self:Character()
    local shown = {}
    if record == nil then
        return shown
    end
    local all = Ignores.Ignored(record)
    local index
    for index = 1, #all do
        local ignore = all[index]
        local counting = ignore.listId == Ignores.UNIVERSAL or ignore.listId == Ignores.CHARACTER
            or ignore.listId == Ignores.RECIPES or (self.library ~= nil and self.library:IsActive(self.characterKey, ignore.listId))
        if counting then
            if ignore.listId == Ignores.UNIVERSAL then
                ignore.listName = ActiveRequirements.UNIVERSAL
            elseif ignore.listId == Ignores.CHARACTER then
                ignore.listName = self.characterName or ActiveRequirements.BASE
            elseif ignore.listId == Ignores.RECIPES then
                ignore.listName = Ignores.RECIPES_NAME
            else
                ignore.listName = self:List(ignore.listId).name
            end
            table.insert(shown, ignore)
        end
    end
    return shown
end

-- Whether to show the one-time note about the Universal list (a character
-- from before the starter kit).
function State:UniversalNote()
    local record = self:Character()
    return record ~= nil and type(record.notes) == "table" and record.notes.universal == true
end

function State:DismissUniversalNote()
    local record = self:Character()
    if record ~= nil and type(record.notes) == "table" then
        record.notes.universal = nil
        self:Changed()
    end
end

-- Mission Profiles ------------------------------------------------------

-- This character's saved record, or nil without a library.
function State:Character()
    return self.library ~= nil and self.library:Character(self.characterKey) or nil
end

-- The profiles in order, as { id, name, selected, custom }.
function State:Profiles()
    local character = self:Character()
    local profiles = {}
    if character == nil then
        return profiles
    end
    local selected = Profiles.Selected(character)
    local list = Profiles.List(character)
    local index
    for index = 1, #list do
        local profile = list[index]
        table.insert(profiles, { id = profile.id, name = profile.name, selected = profile == selected,
            custom = profile.id == Profiles.CUSTOM_ID })
    end
    return profiles
end

-- The selected profile { id, name, lists }, or nil without a library.
function State:SelectedProfile()
    local character = self:Character()
    return character ~= nil and Profiles.Selected(character) or nil
end

-- Whether Custom (pick lists one by one) is the selected profile.
function State:IsCustomSelected()
    local profile = self:SelectedProfile()
    return profile ~= nil and profile.id == Profiles.CUSTOM_ID
end

local function profileCall(state, action, ...)
    local character = state:Character()
    if character == nil then
        return nil, "no library"
    end
    local ok, reason = action(character, ...)
    if ok ~= nil then
        state:Changed()
    end
    return ok, reason
end

-- Picks profile `id`: its lists become the active ones.
function State:SelectProfile(id)
    local profile = self:SelectedProfile()
    if profile ~= nil and profile.id == id then
        return true
    end
    return profileCall(self, Profiles.Select, id)
end

function State:CreateProfile(name)
    return profileCall(self, Profiles.Create, name)
end

function State:RenameProfile(id, name)
    return profileCall(self, Profiles.Rename, id, name)
end

function State:DeleteProfile(id)
    return profileCall(self, Profiles.Delete, id)
end

-- Why `name` can't name a profile (renaming `exceptId`), or nil.
function State:ProfileNameProblem(name, exceptId)
    local character = self:Character()
    if character == nil then
        return "no library"
    end
    return Profiles.NameProblem(character, name, exceptId)
end

function State:IsChecked(profileId, listId)
    local character = self:Character()
    return character ~= nil and Profiles.IsChecked(character, profileId, listId)
end

-- Checks or unchecks one of this character's lists in profile `profileId`.
function State:SetChecked(profileId, listId, on)
    return profileCall(self, Profiles.SetChecked, profileId, listId, on)
end

-- A heading's checkbox: every list under category `categoryId` (its
-- subcategories' included) on or off in profile `profileId`.
function State:SetGroupChecked(profileId, categoryId, on)
    if self.library == nil then
        return nil, "no library"
    end
    return profileCall(self, Profiles.SetGroupChecked, profileId,
        self.library:GroupListIds(self.characterKey, categoryId), on)
end

-- "on", "off" or "mixed" for the lists under category `categoryId`.
function State:GroupState(profileId, categoryId)
    local character = self:Character()
    if character == nil then
        return "off"
    end
    return Profiles.GroupState(character, profileId, self.library:GroupListIds(self.characterKey, categoryId))
end

-- The editor (EditableList) for a linked list, kept per list so its Undo
-- survives switching between lists. Nil when this character doesn't link it.
function State:ListEditor(id)
    if self.library == nil or not self.library:IsLinked(self.characterKey, id) then
        return nil
    end
    local list = self.library:Get(id)
    local editor = self.editors[id]
    if editor == nil or editor.entries ~= list.items then
        editor = EditableList.Create(list.items, function()
            self:Changed()
        end)
        self.editors[id] = editor
    end
    return editor
end

-- Links a library list to this character (Add existing). Linking twice
-- changes nothing.
function State:Link(id)
    if self.library == nil then
        return nil, "no library"
    end
    local wasLinked = self.library:IsLinked(self.characterKey, id)
    local ok, reason = self.library:Link(self.characterKey, id)
    if ok and not wasLinked then
        self:Changed()
    end
    return ok, reason
end

function State:IsLinked(id)
    return self.library ~= nil and self.library:IsLinked(self.characterKey, id)
end

-- Makes a copy of a library list for this character only (not linked to
-- the original). Returns the copy's id, or nil and why.
function State:CopyList(id)
    if self.library == nil then
        return nil, "no library"
    end
    local copyId, reason = self.library:CopyList(id, self.characterKey)
    if copyId ~= nil then
        self:Changed()
    end
    return copyId, reason
end

-- The other characters using list `id`, by name: a shared list's editor
-- names them.
function State:SharedWith(id)
    if self.library == nil then
        return {}
    end
    return self.library:UsedBy(id, self.characterKey)
end

-- The names of this character's other Mission Profiles (not Custom) that
-- tick list `id`, leaving out profile `exceptId`.
function State:AlsoIn(id, exceptId)
    local character = self:Character()
    if character == nil then
        return {}
    end
    local names = {}
    local list = Profiles.List(character)
    local index
    for index = 1, #list do
        if list[index].id ~= Profiles.CUSTOM_ID and list[index].id ~= exceptId
            and Profiles.IsChecked(character, list[index].id, id) then
            table.insert(names, list[index].name)
        end
    end
    return names
end

-- Whether other characters use list `id` too.
function State:IsShared(id)
    return #self:SharedWith(id) > 0
end

-- Stop using: this character drops the list; others keep it.
function State:Unlink(id)
    if self.library == nil then
        return nil, "no library"
    end
    local ok, reason = self.library:Unlink(self.characterKey, id)
    if ok then
        self.editors[id] = nil
        self:Changed()
    end
    return ok, reason
end

-- Deletes a list from the library and every character. Returns the names
-- of the characters that used it, or nil and why.
function State:DeleteList(id)
    if self.library == nil then
        return nil, "no library"
    end
    local users, reason = self.library:DeleteList(id)
    if users ~= nil then
        self.editors[id] = nil
        self:Changed()
    end
    return users, reason
end

function State:RenameList(id, name)
    if self.library == nil then
        return nil, "no library"
    end
    local ok, reason = self.library:RenameList(id, name)
    if ok then
        self:Changed()
    end
    return ok, reason
end

function State:SetCategory(id, categoryId)
    if self.library == nil then
        return nil, "no library"
    end
    local ok, reason = self.library:SetCategory(id, categoryId)
    if ok then
        self:Changed()
    end
    return ok, reason
end

-- Every saved character, with `current` marking the one playing now.
function State:Characters()
    if self.library == nil then
        return {}
    end
    local characters = self.library:Characters()
    local index
    for index = 1, #characters do
        characters[index].current = characters[index].key == self.characterKey
    end
    return characters
end

-- For list rows' sources and actions (RowRoutes): this character's key,
-- every known character's name by key, and the characters the "Craft on"
-- and "Mail to" pickers list (this one first, then the rest by name).
function State:RouteCharacters()
    local characters = self.library ~= nil and self.library:Characters() or {}
    local key = self.characterKey
    local names = {}
    local index
    for index = 1, #characters do
        names[characters[index].key] = characters[index].name
    end
    if key ~= nil and names[key] == nil then
        table.insert(characters, { key = key, name = self.characterName or key })
        names[key] = self.characterName or key
    end
    return key, names, addon.RowRoutes.PickerCharacters(characters, key)
end

-- The name to address mail to character `key` by (Library MailName), or
-- nil without a library or a record.
function State:MailName(key)
    return self.library ~= nil and self.library:MailName(key) or nil
end

-- This character's storage list: the items to keep in the bank, with amounts
-- (see StorageList). Edits save at once and tell the views.
function State:Storage()
    local character = self:Character()
    if character == nil then
        return {}
    end
    if type(character.storage) ~= "table" then
        character.storage = {}
    end
    return character.storage
end

-- { itemID, keep } by item name.
function State:StorageEntries()
    return addon.StorageList.Entries(self:Storage(), self.nameOf)
end

function State:AddStorage(itemID)
    if self:Character() == nil then
        return nil, "no library"
    end
    local ok, reason = addon.StorageList.Add(self:Storage(), itemID)
    if ok then
        self:Changed()
    end
    return ok, reason
end

function State:SetStorageKeep(itemID, value)
    if self:Character() == nil then
        return nil, "no library"
    end
    local keep, reason = addon.StorageList.SetKeep(self:Storage(), itemID, value)
    if keep ~= nil then
        self:Changed()
    end
    return keep, reason
end

function State:RemoveStorage(itemID)
    if self:Character() == nil then
        return nil, "no library"
    end
    local ok, reason = addon.StorageList.Remove(self:Storage(), itemID)
    if ok then
        self:Changed()
    end
    return ok, reason
end

-- The count in this character's bank as last seen, or nil when the bank has
-- never been seen.
function State:BankCount(itemID)
    local character = self:Character()
    if character == nil or addon.BankSnapshot == nil then
        return nil
    end
    return addon.BankSnapshot.Count(character.bank, itemID)
end

-- The editor (EditableList) for a list by its source id: Universal, the
-- character list, or a linked library list. Nil for anything else.
function State:EditorFor(listId)
    if listId == Ignores.UNIVERSAL then
        return self.universalList
    end
    if listId == Ignores.CHARACTER then
        return self.baseList
    end
    if listId == nil then
        return nil
    end
    return self:ListEditor(listId)
end

-- What this character's source and disposition for itemID mean here
-- (CharacterRoutes.Resolve).
-- A stored item with no disposition set, once its bank has been seen, is
-- `undecided`: the bank only takes up to its storage amount, so the rest
-- is not Bank by default (Stash leaves it in the bags for the player to
-- place).
function State:Routes(itemID)
    local key, names = self:RouteCharacters()
    local routes = addon.CharacterRoutes.Resolve(self:Character(), itemID, key, names)
    if not routes.actionSet and addon.BankSnapshot ~= nil and self:Storage()[itemID] ~= nil
        and self:BankCount(itemID) ~= nil then
        routes.undecided = true
    end
    return routes
end

-- This character's stored choice for itemID ({ kind, character,
-- characterName }), or nil: what the Source and Disposition menus check.
function State:SourceChoice(itemID)
    local record = self:Character()
    return record ~= nil and type(record.sources) == "table" and record.sources[itemID] or nil
end

function State:ActionChoice(itemID)
    local record = self:Character()
    return record ~= nil and type(record.actions) == "table" and record.actions[itemID] or nil
end

-- Sets this character's source for itemID on every list that carries it
-- (CharacterRoutes.SetSource: kind nil clears it). Returns true, or nil and
-- why.
function State:SetSource(itemID, kind, key, name)
    local record = self:Character()
    if record == nil then
        return nil, "no character"
    end
    return changedIf(self, addon.CharacterRoutes.SetSource(record, itemID, kind, key, name,
        self.characterKey))
end

-- Sets this character's disposition for itemID (kind nil: back to Bank).
-- Craft may carry a recipe ID.
function State:SetAction(itemID, kind, key, name, recipeID)
    local record = self:Character()
    if record == nil then
        return nil, "no character"
    end
    return changedIf(self, addon.CharacterRoutes.SetAction(record, itemID, kind, key, name, recipeID))
end

-- What character `key` has of `itemID` from its last snapshots: bank
-- count and bag count, each 0 when never seen. Never counts toward this
-- character's own target.
function State:Stock(key, itemID)
    local record = self.library ~= nil and self.library:Character(key) or nil
    return addon.CharacterSnapshot.Stock(record, itemID)
end

-- When character `key`'s bags were last seen ("Seen 3 days ago"), or "not
-- seen yet": shown only in a From or Crafted on row's tooltip, never as
-- dimming.
function State:SourceAge(key, now)
    local record = self.library ~= nil and self.library:Character(key) or nil
    return addon.CharacterSnapshot.AgeText(record ~= nil and record.bags or nil, now) or "not seen yet"
end

-- The Kit check's rows with their routes resolved, for PlaceJobs:
-- leaveBehind { itemID, extra, action, recipient, recipientName (Mail) }, stillNeed { itemID, shortfall, source,
-- inBank }. bankCount(itemID) -> this character's banked count or nil.
function State:Jobs(bankCount)
    local summary = self:Summary()
    local jobs = { leaveBehind = {}, stillNeed = {} }
    local index
    for index = 1, #summary.leaveBehind do
        local item = summary.leaveBehind[index]
        local routes = self:Routes(item.itemID)
        table.insert(jobs.leaveBehind, { itemID = item.itemID, extra = item.extra,
            action = routes.undecided and "undecided" or routes.action,
            recipient = routes.action == "mail" and routes.actionCharacter or nil,
            recipientName = routes.action == "mail" and routes.actionName or nil })
    end
    -- A Craft with a recipe rounds up by borrowing from the bank's storage
    -- amount; the Take errand withdraws the borrow.
    jobs.borrows = {}
    for index = 1, #jobs.leaveBehind do
        local row = jobs.leaveBehind[index]
        if row.action == "craft" then
            local offer = self:CraftOffer(row.itemID, row.extra)
            if offer ~= nil then
                local plan = addon.RecipeBook.Borrow(row.extra, offer.perCraft, self:Storage()[row.itemID],
                    bankCount ~= nil and bankCount(row.itemID) or nil)
                -- The recipe's other reagents the bags and bank can't cover:
                -- nothing is crafted.
                local full = plan.covered and plan.count > 0 and self:CraftPlanFor(summary, row.itemID, row.extra) or nil
                if full ~= nil and full.plan.missing ~= nil then
                    plan.covered, plan.missing = false, full.plan.missing
                end
                row.craft = plan
                if plan.covered and plan.borrow > 0 then
                    table.insert(jobs.borrows, { itemID = row.itemID, count = plan.borrow })
                end
                -- Stash or Take, never both: bag stock beyond the crafts
                -- tops up the bank.
                if plan.covered and plan.stash > 0 then
                    table.insert(jobs.leaveBehind, { itemID = row.itemID, extra = plan.stash, action = "bank" })
                end
            end
        end
    end
    -- What tops up the bank is stashed, whatever the item's disposition.
    for index = 1, #(summary.storing or {}) do
        local item = summary.storing[index]
        local merged = false
        local at
        for at = 1, #jobs.leaveBehind do
            if jobs.leaveBehind[at].itemID == item.itemID and jobs.leaveBehind[at].action == "bank" then
                jobs.leaveBehind[at].extra = jobs.leaveBehind[at].extra + item.extra
                merged = true
            end
        end
        if not merged then
            table.insert(jobs.leaveBehind, { itemID = item.itemID, extra = item.extra, action = "bank" })
        end
    end
    -- What the bank holds over its keep amount is taken out, then goes by
    -- the item's disposition like any extra.
    -- It is storage work, not Kit work: its own list, taken by its own
    -- button on the Storage tab.
    jobs.overage = {}
    for index = 1, #(summary.overage or {}) do
        local item = summary.overage[index]
        table.insert(jobs.overage, { itemID = item.itemID, shortfall = item.extra, inBank = item.extra })
    end
    for index = 1, #summary.stillNeed do
        local item = summary.stillNeed[index]
        table.insert(jobs.stillNeed, {
            itemID = item.itemID,
            shortfall = math.max(0, item.need - (item.have or 0) - (item.inMail ~= nil and item.inMail.count or 0)),
            source = self:Routes(item.itemID).source,
            inBank = bankCount ~= nil and bankCount(item.itemID) or 0,
        })
    end
    -- Storage shortfalls are bought for the bank by their own errand.
    jobs.storage = {}
    local needs = self:StorageNeeds()
    for index = 1, #needs do
        local mailed = needs[index].inMail ~= nil and needs[index].inMail.count or 0
        table.insert(jobs.storage, { itemID = needs[index].itemID,
            shortfall = math.max(0, needs[index].need - mailed), source = self:Routes(needs[index].itemID).source, inBank = 0 })
    end
    return jobs
end

-- The storage shortfalls with how each is sourced (StorageList.Needs), as
-- { itemID, name, need, line, inMail } where line is the source text
-- ("Source: Vendor") and inMail ({ count, from }, or nil) the part of what
-- is in the mail beyond the Kit's shortfall. Empty until this character's
-- bank has been seen. gross: the Kit's bank draw leaves its mail out, as a
-- request does (the supplier takes off what it sent). own (optional):
-- OwnRequirements, to measure the Kit's draw by this character's own needs
-- alone (Summary), as a request does.
function State:StorageNeeds(gross, own)
    if addon.StorageList == nil or addon.BankSnapshot == nil then
        return {}
    end
    local summary = self:Summary(own)
    -- Stock a Craft row will stash (Jobs) tops up the bank like summary.storing.
    local stash = {}
    local at
    for at = 1, #summary.leaveBehind do
        local row = summary.leaveBehind[at]
        local routes = self:Routes(row.itemID)
        local into = (not routes.undecided and routes.action == "craft") and self:CraftPlanFor(summary, row.itemID, row.extra) or nil
        if into ~= nil then
            local plan = into.plan
            if plan.covered and plan.stash > 0 then
                stash[row.itemID] = (stash[row.itemID] or 0) + plan.stash
            end
        end
    end
    local needs = addon.StorageList.Needs(summary, self:Storage(), function(itemID)
        return self:BankCount(itemID)
    end, self.nameOf, gross, stash)
    -- What is in the mail covers the Kit's shortfall first; the rest is on
    -- its way to the bank.
    local kit = {}
    local index
    for index = 1, #summary.stillNeed do
        local item = summary.stillNeed[index]
        kit[item.itemID] = (kit[item.itemID] or 0) + math.max(0, item.need - (item.have or 0))
    end
    for index = 1, #needs do
        local need = needs[index]
        need.line = addon.RowRoutes.TagBlock(self:Routes(need.itemID)) or "No source set"
        local mail = self:MailFor(need.itemID)
        if mail ~= nil and mail.count > (kit[need.itemID] or 0) then
            need.inMail = { count = mail.count - (kit[need.itemID] or 0), from = mail.from }
        end
    end
    return needs
end

-- The storage jobs the Storage tab shows and counts: the storage shortfalls (kind "need",
-- StorageNeeds) and what the bank holds over its keep amount that a
-- disposition sends elsewhere (kind "take", summary.overage), by name.
-- Rows: { kind, itemID, name, need (need), keep, bank, spare, line (need),
-- inMail (need: the part of what is in the mail on its way to the bank),
-- extra (take) }.
function State:ForStorage()
    local rows = {}
    local needs = self:StorageNeeds()
    local index
    for index = 1, #needs do
        local need = needs[index]
        -- Only what can be done in town: Gather, From, Craft on and no
        -- source live on the Storage tab (and in the requests).
        local source = self:Routes(need.itemID).source
        local known = source == "craft" and self:RecipeStatus(need.itemID) == "known"
        if addon.StorageList.TownAction(need, source, known) then
            table.insert(rows, { kind = "need", itemID = need.itemID, name = need.name, need = need.need,
                keep = need.keep, bank = need.bank, spare = need.spare, line = need.line, inMail = need.inMail })
        end
    end
    local overage = self:Summary().overage or {}
    for index = 1, #overage do
        table.insert(rows, { kind = "take", itemID = overage[index].itemID, name = overage[index].name,
            extra = overage[index].extra })
    end
    table.sort(rows, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.kind < b.kind
    end)
    return rows
end

-- The Storage tab's rows (the bank jobs of ForStorage included): every stored item with its keep amount, the bank
-- count as last seen, its state (StorageList.Rows) and its source line
-- ("Source: Vendor", or "No source set"), by name.
function State:StorageTab()
    local rows = addon.StorageList.Rows(self:StorageEntries(), function(itemID)
        return self:BankCount(itemID)
    end, function(itemID)
        return self:Routes(itemID).source
    end, self.nameOf)
    -- The bank jobs ride on the rows they belong to: what is in the mail
    -- on its way to the bank (inMail), and bank overage to take out (take).
    local work = {}
    local jobs = self:ForStorage()
    local index
    for index = 1, #jobs do
        local job = jobs[index]
        work[job.itemID] = work[job.itemID] or {}
        if job.kind == "need" then
            work[job.itemID].need, work[job.itemID].inMail = true, job.inMail
        else
            work[job.itemID].take = job.extra
        end
    end
    for index = 1, #rows do
        rows[index].line = addon.RowRoutes.TagBlock(self:Routes(rows[index].itemID)) or "No source set"
        local found = work[rows[index].itemID]
        if found ~= nil then
            rows[index].job, rows[index].inMail, rows[index].take = found.need, found.inMail, found.take
        end
    end
    return rows
end

-- Whether stored items are waiting on a first look at the bank: the storage
-- list has items and the bank has never been seen.
function State:StorageUnseen()
    if addon.BankSnapshot == nil or next(self:Storage()) == nil then
        return false
    end
    local character = self:Character()
    return character == nil or not addon.BankSnapshot.Seen(character.bank)
end

-- The reagents (DerivedNeeds.Reagents, recipe ignores left out) for
-- crafting `count` of itemID for the alts, or nil (recipe not known).
function State:SupplyReagents(itemID, count)
    local record = self:Character()
    local status, recipe = self:RecipeStatus(itemID)
    if record == nil or status ~= "known" then
        return nil
    end
    return addon.DerivedNeeds.Reagents(recipe, count, function(reagentID)
        return Ignores.IsIgnored(record, Ignores.RECIPES, reagentID)
    end)
end

-- What this character asks the other characters for (SupplyRequests.Build),
-- from its own live needs, bags and bank: the Kit check's needs (its own
-- derived reagents included, not what it crafts for others) and its storage
-- needs, whose source is Craft on or From another character. requirements
-- and storageNeeds (optional) are OwnRequirements and StorageNeeds(true,
-- own) already worked out: own needs only, gross of the mail. Each supplier
-- takes off only its own letters, so a new source sees the whole need.
function State:BuildRequests(now, previous, requirements, storageNeeds)
    requirements = requirements or self:OwnRequirements()
    return addon.SupplyRequests.Build({
        requirements = requirements,
        stock = function(itemID)
            return self:OwnStock(itemID)
        end,
        routes = function(itemID)
            return self:Routes(itemID)
        end,
        storageNeeds = storageNeeds or self:StorageNeeds(true, requirements),
        previous = previous,
        now = now,
    })
end

-- Drops what is no longer in the mail to this character: past its 30 days
-- (SupplyRequests.Expire), and whatever is beyond what it still lacks,
-- whether or not the pickup was seen: each item's total in the mail is
-- trimmed down to its live need, the excess off the oldest letters first
-- (SupplyRequests.Trim). A need is the Kit check's shortfall in the bags
-- plus a storage need. requirements and needs (optional) are
-- OwnRequirements and StorageNeeds already worked out. While the bank is
-- open, or while a bag rescan is pending, only the expiry runs: the bag and
-- bank counts update separately, so a moment's double count could trim mail
-- that is still owed; the trim runs again when the bank closes, or with the
-- rescan's SetCounts.
function State:ClearIncoming(record, requirements, needs)
    if type(record.incoming) ~= "table" or #record.incoming == 0 then
        return
    end
    addon.SupplyRequests.Expire(record.incoming, self.clock())
    if self.bankOpen or (self.bagScanPending ~= nil and self.bagScanPending()) then
        return
    end
    requirements = requirements or self:OwnRequirements()
    local storage = {}
    needs = needs or self:StorageNeeds()
    local index
    for index = 1, #needs do
        storage[needs[index].itemID] = needs[index].need
    end
    addon.SupplyRequests.Trim(record.incoming, function(itemID)
        local min = requirements[itemID] ~= nil and requirements[itemID].min or 0
        return math.max(0, min - (self.counts[itemID] or 0)) + (storage[itemID] or 0)
    end)
end

-- Saves this character's requests in its record when the asks changed (an
-- unchanged ask keeps its time). Only the logged-in character ever writes
-- its own requests, and only once its bags have been counted (before that
-- every need would read short) and it knows the time.
function State:SaveRequests()
    local record = self:Character()
    if record == nil or self.clock == nil or self.savingRequests or not self.countsSeen then
        return
    end
    self.savingRequests = true
    -- Worked out once for both. The trim counts the mail against the live
    -- need; a request leaves it out, for the supplier takes off its own.
    local requirements = self:OwnRequirements()
    self:ClearIncoming(record, requirements, self:StorageNeeds())
    local built = self:BuildRequests(self.clock(), record.requests, requirements,
        self:StorageNeeds(true, requirements))
    self.savingRequests = nil
    if not addon.SupplyRequests.Same(record.requests, built) then
        record.requests = built
    end
end

-- Supply (SupplyPlan): what the other characters asked this one for (their
-- saved requests). Empty without a library. A row to craft carries
-- `craftsForAlts` (CraftsForAlts: whether this character's own source lets
-- it craft the item for them), and when it does, its recipe status and
-- reagents.
function State:Supply(now)
    local rows = self:SupplyRows(now)
    local record = self:Character()
    local index
    for index = 1, #rows do
        local row = rows[index]
        if row.craft > 0 then
            row.craftsForAlts = record ~= nil and self:CraftsForAlts(row.itemID)
        end
        if row.craftsForAlts then
            local status = self:RecipeStatus(row.itemID)
            row.status = status
            if status == "known" then
                row.reagents = self:SupplyReagents(row.itemID, row.craft)
            else
                row.statusText = addon.DerivedNeeds.STATUS_TEXT[status]
            end
        end
    end
    return rows
end

-- Sets the letter credit (CarryState.Create's supplyCredit).
function State:SetSupplyCredit(credit)
    self.supplyCredit = credit
end

-- The credited plan every Supply consumer shares (the Supply view, the
-- glow, Attach and the craft derivation): `rows` with the open letter's
-- items credited to their alt, or `rows` as they are with no letter credit.
-- The Bank group and the withdrawals keep reading the plain rows.
function State:CreditSupply(rows)
    if self.supplyCredit == nil then
        return rows
    end
    return self.supplyCredit(rows) or rows
end

-- The plain Supply rows (SupplyPlan.Build): the requests the other
-- characters saved for this one (their derived reagents and storage needs
-- are already in them), measured against this character's own kit without
-- the alts' crafts. `requirements` (optional): the lists' requirements,
-- when the caller has them.
function State:SupplyRows(now, requirements)
    if self.library == nil or self.characterKey == nil then
        return {}
    end
    local characters = self.library:Characters()
    local index
    for index = 1, #characters do
        characters[index].record = self.library:Character(characters[index].key)
    end
    local own
    if self:Character() == nil then
        own = {}
    elseif requirements ~= nil then
        own = addon.DerivedNeeds.Apply(requirements, self:Derive(requirements).derived, self.nameOf)
    else
        own = self:OwnRequirements()
    end
    local record = self:Character()
    return addon.SupplyPlan.Build({
        currentKey = self.characterKey,
        requests = addon.SupplyRequests.AddressedTo(characters, self.characterKey),
        inTransit = function(key, itemID)
            local requester = self.library:Character(key)
            return addon.SupplyRequests.InTransit(requester ~= nil and requester.incoming or nil, itemID,
                self.characterKey, self.clock ~= nil and self.clock() or nil)
        end,
        ownNeed = function(itemID)
            return own[itemID] ~= nil and own[itemID].min or 0
        end,
        -- Held back whether or not the bank has been seen.
        ownStorage = function(itemID)
            return self:Storage()[itemID] or 0
        end,
        ownStock = function(itemID)
            local bank = record ~= nil and addon.BankSnapshot.Count(record.bank, itemID) or 0
            local worn = (self.worn or {})[itemID] or 0
            return bank or 0, math.max(0, (self.counts[itemID] or 0) - worn), worn
        end,
        nameOf = self.nameOf,
        now = now,
    })
end

-- A letter to character `key` was sent carrying `sends` (itemID -> count):
-- what they asked this character for, up to their open request, is now in
-- the mail to them (SupplyRequests.Record), and Supply stops asking for it.
-- Returns itemID -> count recorded, or nil and why.
function State:RecordSent(key, sends)
    if self.library == nil or self.characterKey == nil or key == self.characterKey then
        return nil, "no recipient"
    end
    local requester = self.library:Character(key)
    if requester == nil or self.clock == nil then
        return nil, "unknown character"
    end
    if type(requester.incoming) ~= "table" then
        requester.incoming = {}
    end
    local asked = type(requester.requests) == "table" and requester.requests[self.characterKey] or nil
    local recorded = addon.SupplyRequests.Record(requester.incoming, asked, sends, self.characterKey, self.clock())
    if next(recorded) ~= nil then
        self:Changed()
    end
    return recorded
end

-- The mailbox opened and its inbox was read: inboxCounts = { [supplierKey]
-- = { [itemID] = count } } for each known sender with a letter there. What
-- is in the mail to this character comes down to what those letters hold
-- (SupplyRequests.Reconcile), past the mail delay or once the sender's
-- letter is in. Returns how many items came off.
function State:ReconcileInbox(inboxCounts)
    local record = self:Character()
    if record == nil or self.clock == nil or type(record.incoming) ~= "table" or #record.incoming == 0 then
        return 0
    end
    local taken = addon.SupplyRequests.Reconcile(record.incoming, inboxCounts, self.clock(),
        addon.SupplyRequests.MAIL_DELAY_SECONDS)
    if taken > 0 then
        self:Changed()
    end
    return taken
end

-- The items whose extras pulse at `place` (PlaceJobs.PulseItems): itemID ->
-- true for the red stacks, or "stored" when any of its stacks may go (what
-- tops up the bank pulses there whatever its disposition, and a stored item
-- on no carry list pulses where its excess goes).
function State:PulseItems(place)
    local function actionOf(itemID)
        local routes = self:Routes(itemID)
        return not routes.undecided and routes.action or nil
    end
    local requirements = self:Requirements()
    local items = addon.PlaceJobs.PulseItems(place, requirements, actionOf)
    local summary = self:Summary()
    local index
    if place == "bank" then
        for index = 1, #(summary.storing or {}) do
            items[summary.storing[index].itemID] = "stored"
        end
    end
    for index = 1, #summary.leaveBehind do
        local itemID = summary.leaveBehind[index].itemID
        if requirements[itemID] == nil and addon.PlaceJobs.Pulses(place, actionOf(itemID)) then
            items[itemID] = "stored"
        end
    end
    return items
end

-- The items Supply handles at `place` (PlaceJobs.SupplyItems): withdrawals
-- at the bank, sends at the mailbox. Nothing elsewhere. credit (optional):
-- function(rows) -> rows with the open letter credited
-- (Errands:CreditLetter), so the mailbox sends match the Supply view and
-- Attach; default the state's own (CreditSupply). The bank's withdrawals
-- always read the plain rows.
function State:SupplyPulseItems(place, credit)
    if place ~= "bank" and place ~= "mailbox" then
        return {}
    end
    local rows = self:SupplyRows()
    if place == "mailbox" then
        rows = credit ~= nil and credit(rows) or self:CreditSupply(rows)
    end
    return addon.PlaceJobs.SupplyItems(place, rows, self:MailPromised())
end

-- Bag items already promised to Mail extras, kept out of the Supply sends.
function State:MailPromised()
    local promised = {}
    local jobs = self:Jobs()
    local index
    for index = 1, #jobs.leaveBehind do
        local item = jobs.leaveBehind[index]
        if item.action == "mail" then
            promised[item.itemID] = (promised[item.itemID] or 0) + (item.extra or 0)
        end
    end
    return promised
end

function State:ForgetCharacter(key)
    if self.library == nil then
        return nil, "no library"
    end
    local ok, reason = self.library:ForgetCharacter(key, self.characterKey)
    if ok then
        self:Changed()
    end
    return ok, reason
end

-- Make a copy instead: this character stops using shared list `id` and
-- gets a copy of its own with the same name and items, checked in the same
-- profiles. The other characters keep the original. Returns the copy's
-- id, or nil and why.
function State:CopyInstead(id)
    if self.library == nil then
        return nil, "no library"
    end
    if not self.library:IsLinked(self.characterKey, id) then
        return nil, "not linked"
    end
    local character = self:Character()
    local using = Profiles.Using(character, id)
    local function check(listId)
        local index
        for index = 1, #using do
            Profiles.SetChecked(character, using[index], listId, true)
        end
    end
    -- Unlink first, so the copy keeps the name rather than "(copy)".
    self.library:Unlink(self.characterKey, id)
    self.editors[id] = nil
    local copyId, reason = self.library:CopyList(id, self.characterKey)
    if copyId == nil then
        self.library:Link(self.characterKey, id)
        check(id)
        return nil, reason
    end
    check(copyId)
    self:Changed()
    return copyId
end

function State:AddCategory(name)
    if self.library == nil then
        return nil, "no library"
    end
    return changedIf(self, self.library:AddCategory(name))
end

-- Adds a subcategory under top-level category `parentId`.
function State:AddSubcategory(parentId, name)
    if self.library == nil then
        return nil, "no library"
    end
    return changedIf(self, self.library:AddSubcategory(parentId, name))
end

function State:RenameCategory(id, name)
    if self.library == nil then
        return nil, "no library"
    end
    return changedIf(self, self.library:RenameCategory(id, name))
end

function State:DeleteCategory(id)
    if self.library == nil then
        return nil, "no library"
    end
    return changedIf(self, self.library:DeleteCategory(id))
end

function State:CategoryCount(id)
    if self.library == nil then
        return 0
    end
    return self.library:CategoryCount(id)
end
