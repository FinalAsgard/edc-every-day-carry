local _, addon = ...

-- What a drop onto a list's row means. An item already on the list (the
-- row's own item included) is a duplicate: its row is picked out instead.
-- Anything else asks whether to add it as a new row or replace the row's
-- item. Add and Replace themselves are the ListEditing edits.
local ListEditing = addon.ListEditing

local DropResolution = {}
addon.DropResolution = DropResolution

-- entries: the list's item entries; targetItemID: the item on the row the
-- drop landed on; droppedItemID: the item dropped.
-- Returns "duplicate" and the index of the row to flash, "add" when the
-- row no longer holds an item on the list (nothing to replace), or "ask".
function DropResolution.Resolve(entries, targetItemID, droppedItemID)
    local existing = ListEditing.Find(entries, droppedItemID)
    if existing ~= nil then
        return "duplicate", existing
    end
    if targetItemID == nil or ListEditing.Find(entries, targetItemID) == nil then
        return "add"
    end
    return "ask"
end
