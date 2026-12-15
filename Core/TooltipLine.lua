local _, addon = ...

-- The EDC line on a tracked item's tooltip. Pure.
--   Carry rows:  "EDC: 80 / 20 · 60 over (Base)", "EDC: 5 / 20 · 15 short
--                (Healer)", "EDC: 30 / 20 · extras allowed (Base)",
--                "EDC: 20 / 20 (Base)"
--   Limit only:  "EDC: Limit 5 (Base)", "EDC: Limit 0 · 12 over (Base)"
-- The source is the list that decided: the Carry count's for Carry rows,
-- the limit's for Limit rows.
local TooltipLine = {}
addon.TooltipLine = TooltipLine

-- requirement: from Requirement.Build, or nil (untracked: no line).
-- have: how many are carried. inBank: the bank snapshot's count, or nil;
-- above 0 it adds "· N in bank".
function TooltipLine.Build(requirement, have, inBank)
    if requirement == nil then
        return nil
    end
    have = have or 0
    local unbounded = requirement.max == addon.Requirement.UNBOUNDED
    if requirement.min > 0 then
        local text = "EDC: " .. have .. " / " .. requirement.min
        if have < requirement.min then
            text = text .. " · " .. (requirement.min - have) .. " short"
        elseif unbounded then
            text = text .. " · extras allowed"
        elseif have > requirement.max then
            text = text .. " · " .. (have - requirement.max) .. " over"
        end
        return TooltipLine.Bank(text .. " (" .. tostring(requirement.minSource or "Base") .. ")", inBank)
    end
    local text = "EDC: Limit " .. requirement.max
    if have > requirement.max then
        text = text .. " · " .. (have - requirement.max) .. " over"
    end
    return TooltipLine.Bank(text .. " (" .. tostring(requirement.maxSource or "Base") .. ")", inBank)
end

function TooltipLine.Bank(text, inBank)
    if type(inBank) == "number" and inBank > 0 then
        return text .. " · " .. inBank .. " in bank"
    end
    return text
end
