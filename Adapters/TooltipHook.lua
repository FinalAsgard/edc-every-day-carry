local _, addon = ...

-- Adds the EDC line (TooltipLine) to item tooltips: bags, chat links,
-- vendors. Retail and newer builds: TooltipDataProcessor.AddTooltipPostCall
-- for Enum.TooltipDataType.Item, which covers every item tooltip. Fallback
-- (best guess for Forever if it lacks the processor): HookScript
-- "OnTooltipSetItem" on GameTooltip, ItemRefTooltip and ShoppingTooltip1-2,
-- reading the item from tooltip:GetItem().
local TooltipLine = addon.TooltipLine

local TooltipHook = {
    COLOR = { 0.83, 0.65, 0.23 },
}
addon.TooltipHook = TooltipHook

local Hook = {}
Hook.__index = Hook

-- options: environment, state (CarryState), bankCount (function(itemID) ->
-- number or nil, optional)
function TooltipHook.Create(options)
    return setmetatable({
        environment = options.environment,
        state = options.state,
        bankCount = options.bankCount or function() end,
        how = "none",
    }, Hook)
end

local function itemIDFromLink(link)
    if type(link) ~= "string" then
        return nil
    end
    return tonumber(string.match(link, "item:(%-?%d+)"))
end

-- The line for an item, or nil when it isn't tracked.
function Hook:Line(itemID)
    if type(itemID) ~= "number" then
        return nil
    end
    local requirement = self.state:Requirements()[itemID]
    local counts = self.state.counts or {}
    return TooltipLine.Build(requirement, counts[itemID] or 0, self.bankCount(itemID))
end

function Hook:Add(tooltip, itemID)
    self.lastItem = itemID
    local line = self:Line(itemID)
    self.lastLine = line
    if line == nil or type(tooltip) ~= "table" or type(tooltip.AddLine) ~= "function" then
        return
    end
    tooltip:AddLine(line, TooltipHook.COLOR[1], TooltipHook.COLOR[2], TooltipHook.COLOR[3])
    if type(tooltip.Show) == "function" and self.how == "OnTooltipSetItem" then
        tooltip:Show()
    end
end

function Hook:Start()
    local environment = self.environment
    local processor = environment.TooltipDataProcessor
    local enum = environment.Enum
    local itemType = type(enum) == "table" and type(enum.TooltipDataType) == "table" and enum.TooltipDataType.Item or nil
    if type(processor) == "table" and type(processor.AddTooltipPostCall) == "function" and itemType ~= nil then
        local ok = pcall(processor.AddTooltipPostCall, itemType, function(tooltip, data)
            local itemID = type(data) == "table" and data.id or nil
            if itemID == nil and type(tooltip) == "table" and type(tooltip.GetItem) == "function" then
                local _, link = tooltip:GetItem()
                itemID = itemIDFromLink(link)
            end
            self:Add(tooltip, itemID)
        end)
        if ok then
            self.how = "TooltipDataProcessor"
            return
        end
    end
    local names = { "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2" }
    local index
    for index = 1, #names do
        local tooltip = environment[names[index]]
        if type(tooltip) == "table" and type(tooltip.HookScript) == "function" then
            local ok = pcall(tooltip.HookScript, tooltip, "OnTooltipSetItem", function(shown)
                local _, link = shown:GetItem()
                self:Add(shown, itemIDFromLink(link))
            end)
            if ok then
                self.how = "OnTooltipSetItem"
            end
        end
    end
end

-- `/edc probe tooltip`: the hook in use and the last item seen.
function Hook:ProbeLines()
    return {
        "EDC tooltip hook: " .. self.how .. ", last item " .. tostring(self.lastItem) .. ", line "
            .. tostring(self.lastLine),
    }
end
