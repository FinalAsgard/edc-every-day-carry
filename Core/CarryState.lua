local _, addon = ...

-- The character's carry check in one place: the base list it edits, the
-- bag counts the scanner reports, and the summary the Kit check draws. Views
-- listen with OnChange and redraw. Pure Lua: the bag counts and item names
-- come in from the adapters.
local ListEditing = addon.ListEditing
local Requirement = addon.Requirement
local CarrySummary = addon.CarrySummary

local CarryState = {
    BASE = "Base",
}
addon.CarryState = CarryState

local State = {}
State.__index = State

-- options:
--   base    the character's saved base list (an item-entry array, edited in
--           place so it saves with the character)
--   nameOf  function(itemID) -> name, for sorting
function CarryState.Create(options)
    return setmetatable({
        base = options.base,
        nameOf = options.nameOf,
        counts = {},
        listeners = {},
    }, State)
end

function State:OnChange(listener)
    table.insert(self.listeners, listener)
end

function State:Changed()
    local index
    for index = 1, #self.listeners do
        self.listeners[index](self)
    end
end

function State:SetCounts(counts)
    self.counts = counts or {}
    self:Changed()
end

function State:Carried(itemID)
    return self.counts[itemID] or 0
end

function State:Sources()
    return { { name = CarryState.BASE, entries = self.base } }
end

function State:Requirements()
    return Requirement.Build(self:Sources())
end

function State:Summary()
    return CarrySummary.Build({
        requirements = self:Requirements(),
        carried = self.counts,
        nameOf = self.nameOf,
        activeLists = { CarryState.BASE },
    })
end

-- Edits pass ListEditing's results through and announce a change on
-- success.
local function edited(self, ok, ...)
    if ok then
        self:Changed()
    end
    return ok, ...
end

function State:Add(itemID)
    return edited(self, ListEditing.Add(self.base, itemID))
end

function State:Remove(itemID)
    return edited(self, ListEditing.Remove(self.base, itemID))
end

function State:SetCount(itemID, count)
    return edited(self, ListEditing.SetCount(self.base, itemID, count))
end

function State:SetMode(itemID, mode)
    return edited(self, ListEditing.SetMode(self.base, itemID, mode))
end

function State:SetAllowExtras(itemID, allow)
    return edited(self, ListEditing.SetAllowExtras(self.base, itemID, allow))
end
