local _, addon = ...

-- One item list being edited (the base list or a modifier list): the
-- ListEditing edits on its entries, plus Undo for the last remove, replace,
-- clear or mode change. Every successful edit calls `onChanged`, so the views redraw.
local ListEditing = addon.ListEditing

local EditableList = {}
addon.EditableList = EditableList

local List = {}
List.__index = List

-- entries: the item-entry array, edited in place so it saves where it lives.
function EditableList.Create(entries, onChanged)
    return setmetatable({ entries = entries, onChanged = onChanged or function() end }, List)
end

-- Edits pass ListEditing's results through and announce a change on
-- success.
local function edited(self, ok, ...)
    if ok then
        self.onChanged()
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

-- Runs an edit that can be undone: on success the list as it was is kept,
-- and Undo puts it back. Any other edit forgets it.
local function undoable(self, edit, ...)
    local before = ListEditing.Snapshot(self.entries)
    local results = { edit(self.entries, ...) }
    if results[1] then
        self.undo = before
    end
    return edited(self, unpack(results, 1, table.maxn(results)))
end

function List:Add(itemID)
    return plain(self, ListEditing.Add(self.entries, itemID))
end

function List:Remove(itemID)
    return undoable(self, ListEditing.Remove, itemID)
end

function List:Replace(itemID, newItemID)
    return undoable(self, ListEditing.Replace, itemID, newItemID)
end

function List:Clear()
    if #self.entries == 0 then
        return nil, "already empty"
    end
    return undoable(self, ListEditing.Clear)
end

function List:CanUndo()
    return self.undo ~= nil
end

-- Puts the list back as it was before the last remove, replace or clear.
function List:Undo()
    if self.undo == nil then
        return nil, "nothing to undo"
    end
    local snapshot = self.undo
    self.undo = nil
    return edited(self, ListEditing.Restore(self.entries, snapshot))
end

function List:SetCount(itemID, count)
    return plain(self, ListEditing.SetCount(self.entries, itemID, count))
end

-- Undoable: moving to Limit sets the count to 0, so Undo puts back the old
-- mode and count.
function List:SetMode(itemID, mode)
    return undoable(self, ListEditing.SetMode, itemID, mode)
end

function List:SetAllowExtras(itemID, allow)
    return plain(self, ListEditing.SetAllowExtras(self.entries, itemID, allow))
end

function List:SetSource(itemID, kind, characterKey, characterName)
    return plain(self, ListEditing.SetSource(self.entries, itemID, kind, characterKey, characterName))
end

function List:SetAction(itemID, kind, characterKey, characterName)
    return plain(self, ListEditing.SetAction(self.entries, itemID, kind, characterKey, characterName))
end
