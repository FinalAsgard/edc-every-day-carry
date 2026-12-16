local _, addon = ...

-- Places where the Kit check never opens by itself (and the launcher button
-- doesn't glow): a whole zone, or one subzone of it. Stored in the saved
-- data's `exclusions` array as { zone, subzone } (subzone nil for the whole
-- zone), shared by every character on the client.
local Exclusions = {}
addon.Exclusions = Exclusions

local Store = {}
Store.__index = Store

function Exclusions.Create(entries)
    return setmetatable({ entries = entries, listeners = {} }, Store)
end

-- listener() runs after every add or remove.
function Store:OnChange(listener)
    table.insert(self.listeners, listener)
end

function Store:Changed()
    local index
    for index = 1, #self.listeners do
        self.listeners[index]()
    end
end

local function blank(text)
    return text == nil or text == ""
end

-- Whether the player's zone and subzone are excluded: the whole zone, or
-- that exact subzone.
function Store:Matches(zone, subzone)
    if blank(zone) then
        return false
    end
    local index
    for index = 1, #self.entries do
        local entry = self.entries[index]
        if entry.zone == zone and (entry.subzone == nil or (not blank(subzone) and entry.subzone == subzone)) then
            return true
        end
    end
    return false
end

local function find(entries, zone, subzone)
    local index
    for index = 1, #entries do
        if entries[index].zone == zone and entries[index].subzone == subzone then
            return index
        end
    end
    return nil
end

-- Adds an exclusion (subzone nil: the whole zone). Returns true, or false
-- when there's no zone or it's already there.
function Store:Add(zone, subzone)
    if blank(zone) then
        return false
    end
    if blank(subzone) then
        subzone = nil
    end
    if find(self.entries, zone, subzone) ~= nil then
        return false
    end
    table.insert(self.entries, { zone = zone, subzone = subzone })
    self:Changed()
    return true
end

function Store:Remove(zone, subzone)
    local index = find(self.entries, zone, subzone)
    if index == nil then
        return false
    end
    table.remove(self.entries, index)
    self:Changed()
    return true
end

-- "Goldshire, Elwynn Forest" or "All of Stormwind City".
function Exclusions.Label(entry)
    if entry.subzone ~= nil then
        return entry.subzone .. ", " .. entry.zone
    end
    return "All of " .. entry.zone
end

-- Every exclusion, in the order added.
function Store:All()
    return self.entries
end
