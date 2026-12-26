local _, addon = ...

-- The game side of the Craft N button: reads the open profession window and
-- the bags, asks CraftPlan what to show, and makes the craft call inside a
-- click, never otherwise. Retail's call is C_TradeSkillUI.CraftRecipe(recipeID,
-- count); where it is missing (or the client isn't enabled, see CraftPlan)
-- there is no button and nothing is ever raised.
local CraftPlan = addon.CraftPlan

local CraftButton = {}
addon.CraftButton = CraftButton

local Button = {}
Button.__index = Button

-- options: environment, scanner (RecipeScanner), state (CarryState: recipes
-- and bag counts), clientId
function CraftButton.Create(options)
    return setmetatable({
        environment = options.environment,
        scanner = options.scanner,
        state = options.state,
        clientId = options.clientId,
    }, Button)
end

function Button:Api()
    local api = self.environment.C_TradeSkillUI
    return type(api) == "table" and api or nil
end

function Button:Enabled()
    return CraftPlan.Enabled(CraftPlan.CallAvailable(self:Api()), self.clientId)
end

function Button:Context(itemID)
    local status, recipe = self.state:RecipeStatus(itemID)
    if status ~= "known" or recipe == nil then
        return nil
    end
    local record = self.state:Character()
    local context = {
        enabled = self:Enabled(),
        windowOpen = self.scanner:IsOpen(),
        openProfession = self.scanner:OpenKey(),
        recipeProfession = CraftPlan.ProfessionOf(record ~= nil and record.recipes or nil, itemID, recipe.recipeID),
        recipe = recipe,
        have = function(reagentID)
            return self.state.counts[reagentID] or 0
        end,
    }
    return context
end

local function numAvailable(api, recipeID)
    local ok, info = pcall(api.GetRecipeInfo, recipeID)
    if ok and type(info) == "table" and type(info.numAvailable) == "number" then
        return info.numAvailable
    end
    return nil
end

-- The button for a row: { count, wanted, capped, text, recipeID } or nil.
-- wanted: the crafts the row still needs. reserved (optional): itemID ->
-- bag items the craft must leave (CraftPlan.ReservedCap).
function Button:Offer(itemID, wanted, reserved)
    if not self:Enabled() then
        return nil
    end
    local context = self:Context(itemID)
    if context == nil then
        return nil
    end
    local api = self:Api()
    context.wanted = wanted
    context.reserved = reserved
    if type(api.GetRecipeInfo) == "function" then
        context.numAvailable = numAvailable(api, context.recipe.recipeID)
    end
    local offer = CraftPlan.Offer(context)
    if offer ~= nil then
        offer.recipeID = context.recipe.recipeID
    end
    return offer
end

-- The button for a Supply row, which counts items rather than crafts: the
-- crafts are the items over the recipe's yield. Returns the offer (with
-- `items`: what its crafts make at the recipe's minimum yield) and the
-- crafts wanted (what a click passes to Craft), or nil. reserved: as Offer.
function Button:OfferForItems(itemID, items, reserved)
    local status, recipe = self.state:RecipeStatus(itemID)
    if status ~= "known" or recipe == nil then
        return nil
    end
    local wanted = CraftPlan.CraftsFor(items, recipe.minYield)
    local offer = self:Offer(itemID, wanted, reserved)
    if offer == nil then
        return nil
    end
    local yield = type(recipe.minYield) == "number" and recipe.minYield >= 1 and recipe.minYield or 1
    offer.items = offer.count * yield
    return offer, wanted
end

function Button:InCombat()
    local lockdown = self.environment.InCombatLockdown
    if type(lockdown) ~= "function" then
        return false
    end
    local ok, value = pcall(lockdown)
    return ok and value == true
end

-- Crafts the batch for the row's item. Call it from the click handler only.
-- limit (optional): the most to craft (the count the button showed).
-- Returns true, or false and why it didn't.
function Button:Craft(itemID, wanted, limit)
    local context = self:Context(itemID)
    if context == nil then
        return false, "unknown recipe"
    end
    context.inCombat = self:InCombat()
    local reason = CraftPlan.Stop(context)
    if reason ~= nil then
        return false, reason
    end
    local offer = self:Offer(itemID, wanted)
    if offer == nil then
        return false, "nothing to craft"
    end
    local count = limit ~= nil and math.min(offer.count, limit) or offer.count
    if count <= 0 then
        return false, "nothing to craft"
    end
    local ok = pcall(self:Api().CraftRecipe, offer.recipeID, count)
    return ok
end
