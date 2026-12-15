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

-- Edits that can't be undone make the last undo stale.
local function plain(self, ok, ...)
    if ok then
        self.undo = nil
    end
    return edited(self, ok, ...)
end

function State:Add(itemID)
    return plain(self, ListEditing.Add(self.base, itemID))
end

-- Runs an edit that can be undone: on success the list as it was is kept,
-- and Undo puts it back. Any other edit forgets it.
local function undoable(self, edit, ...)
    local before = ListEditing.Snapshot(self.base)
    local results = { edit(self.base, ...) }
    if results[1] then
        self.undo = before
    end
    return edited(self, unpack(results, 1, table.maxn(results)))
end

function State:Remove(itemID)
    return undoable(self, ListEditing.Remove, itemID)
end

function State:Replace(itemID, newItemID)
    return undoable(self, ListEditing.Replace, itemID, newItemID)
end

function State:Clear()
    if #self.base == 0 then
        return nil, "already empty"
    end
    return undoable(self, ListEditing.Clear)
end

function State:CanUndo()
    return self.undo ~= nil
end

-- Puts the list back as it was before the last remove, replace or clear.
function State:Undo()
    if self.undo == nil then
        return nil, "nothing to undo"
    end
    local snapshot = self.undo
    self.undo = nil
    return edited(self, ListEditing.Restore(self.base, snapshot))
end

function State:SetCount(itemID, count)
    return plain(self, ListEditing.SetCount(self.base, itemID, count))
end

function State:SetMode(itemID, mode)
    return plain(self, ListEditing.SetMode(self.base, itemID, mode))
end

function State:SetAllowExtras(itemID, allow)
    return plain(self, ListEditing.SetAllowExtras(self.base, itemID, allow))
end
