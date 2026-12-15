local _, addon = ...

-- The game's item tooltip beside a row, for any item by ID (owned or not).
-- SetItemByID where the client has it, else an item hyperlink.
local ItemTooltip = {}
addon.ItemTooltip = ItemTooltip

function ItemTooltip.Show(environment, owner, itemID)
    local tooltip = environment.GameTooltip
    if type(tooltip) ~= "table" or type(itemID) ~= "number" then
        return
    end
    pcall(tooltip.SetOwner, tooltip, owner, "ANCHOR_RIGHT")
    local ok = false
    if type(tooltip.SetItemByID) == "function" then
        ok = pcall(tooltip.SetItemByID, tooltip, itemID)
    end
    if not ok and type(tooltip.SetHyperlink) == "function" then
        pcall(tooltip.SetHyperlink, tooltip, "item:" .. itemID)
    end
    pcall(tooltip.Show, tooltip)
end

function ItemTooltip.Hide(environment)
    local tooltip = environment.GameTooltip
    if type(tooltip) == "table" and type(tooltip.Hide) == "function" then
        pcall(tooltip.Hide, tooltip)
    end
end
