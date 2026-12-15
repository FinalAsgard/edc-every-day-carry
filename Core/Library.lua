local _, addon = ...

-- The account-wide library of modifier lists, and each character's links to
-- them. Lists are linked, never copied: every character that links a list
-- edits the same item array. Each character keeps its own on/off state for
-- the lists it links, and a list stays on until it's switched off.
--
-- Works on the saved data Persistence repairs:
--   database.lists       list id -> { name, category, items }
--   database.characters  key -> { linkedLists, activeLists (id -> true) }
--   database.categories  the ordered category names
-- A list's `category` is one of those names; a list without one (or with
-- a name that's no longer a category) is Uncategorized, shown last.
local Library = {
    UNCATEGORIZED = "Uncategorized",
    ID_PREFIX = "list",
}
addon.Library = Library

local Store = {}
Store.__index = Store

function Library.Create(database)
    return setmetatable({ database = database }, Store)
end

local function trim(text)
    return (string.gsub(text, "^%s*(.-)%s*$", "%1"))
end

function Store:Get(id)
    return self.database.lists[id]
end

function Store:Character(characterKey)
    return self.database.characters[characterKey]
end

function Store:Categories()
    return self.database.categories
end

function Store:IsCategory(name)
    local categories = self.database.categories
    local index
    for index = 1, #categories do
        if categories[index] == name then
            return true
        end
    end
    return false
end

-- A stable id that isn't a name: "list1", "list2", ... the first one free.
function Store:NewId()
    local lists = self.database.lists
    local number = 1
    while lists[Library.ID_PREFIX .. number] ~= nil do
        number = number + 1
    end
    return Library.ID_PREFIX .. number
end

-- Creates an empty list named `name` in `category` (a category name, or
-- nil for Uncategorized) and links it to the creator. Returns its id, or
-- nil and "empty name" or "unknown character".
function Store:CreateList(name, characterKey, category)
    if type(name) ~= "string" or trim(name) == "" then
        return nil, "empty name"
    end
    if self:Character(characterKey) == nil then
        return nil, "unknown character"
    end
    local id = self:NewId()
    self.database.lists[id] = {
        name = trim(name),
        category = self:IsCategory(category) and category or nil,
        items = {},
    }
    self:Link(characterKey, id)
    return id
end

-- Links list `id` to a character. Linking twice changes nothing. Returns
-- true, or nil and "unknown list" or "unknown character".
function Store:Link(characterKey, id)
    if self:Get(id) == nil then
        return nil, "unknown list"
    end
    local character = self:Character(characterKey)
    if character == nil then
        return nil, "unknown character"
    end
    character.linkedLists[id] = true
    return true
end

function Store:IsLinked(characterKey, id)
    local character = self:Character(characterKey)
    return character ~= nil and character.linkedLists[id] == true and self:Get(id) ~= nil
end

function Store:IsActive(characterKey, id)
    local character = self:Character(characterKey)
    return self:IsLinked(characterKey, id) and character.activeLists[id] == true
end

-- Switches a linked list on or off for one character. Returns true, or nil
-- and "not linked".
function Store:SetActive(characterKey, id, on)
    if not self:IsLinked(characterKey, id) then
        return nil, "not linked"
    end
    self:Character(characterKey).activeLists[id] = on and true or nil
    return true
end

-- By name, ignoring case, then by id so the order is stable.
local function byName(a, b)
    local nameA, nameB = string.lower(a.list.name), string.lower(b.list.name)
    if nameA ~= nameB then
        return nameA < nameB
    end
    return a.id < b.id
end

-- This character's linked lists as { id, list }, by name. With `activeOnly`,
-- only the ones switched on.
function Store:Linked(characterKey, activeOnly)
    local character = self:Character(characterKey)
    local linked = {}
    if character == nil then
        return linked
    end
    local id
    for id in pairs(character.linkedLists) do
        local list = self:Get(id)
        if list ~= nil and (not activeOnly or character.activeLists[id] == true) then
            table.insert(linked, { id = id, list = list })
        end
    end
    table.sort(linked, byName)
    return linked
end

function Store:Active(characterKey)
    return self:Linked(characterKey, true)
end

-- The category a list shows under: its own, or Uncategorized.
function Store:CategoryOf(list)
    if list.category ~= nil and self:IsCategory(list.category) then
        return list.category
    end
    return Library.UNCATEGORIZED
end

-- This character's linked lists grouped by category, in category order with
-- Uncategorized last. Empty categories are left out. Returns
-- { { name, lists = { { id, list, active }, ... } }, ... }.
function Store:Groups(characterKey)
    local character = self:Character(characterKey)
    local byCategory = {}
    local linked = self:Linked(characterKey)
    local index
    for index = 1, #linked do
        local entry = linked[index]
        local category = self:CategoryOf(entry.list)
        byCategory[category] = byCategory[category] or {}
        entry.active = character.activeLists[entry.id] == true
        table.insert(byCategory[category], entry)
    end
    local groups = {}
    local categories = self.database.categories
    for index = 1, #categories do
        local name = categories[index]
        if byCategory[name] ~= nil then
            table.insert(groups, { name = name, lists = byCategory[name] })
        end
    end
    if byCategory[Library.UNCATEGORIZED] ~= nil then
        table.insert(groups, { name = Library.UNCATEGORIZED, lists = byCategory[Library.UNCATEGORIZED] })
    end
    return groups
end

-- The display names of the characters that link list `id`, by name.
function Store:UsedBy(id)
    local names = {}
    local key, character
    for key, character in pairs(self.database.characters) do
        if character.linkedLists[id] == true then
            table.insert(names, character.displayName or key)
        end
    end
    table.sort(names, function(a, b)
        local lowerA, lowerB = string.lower(a), string.lower(b)
        if lowerA ~= lowerB then
            return lowerA < lowerB
        end
        return a < b
    end)
    return names
end

-- Every list in the library as { id, list }, by name. With `category`,
-- only that category's lists (Library.UNCATEGORIZED for those without one).
function Store:All(category)
    local all = {}
    local id, list
    for id, list in pairs(self.database.lists) do
        if category == nil or self:CategoryOf(list) == category then
            table.insert(all, { id = id, list = list })
        end
    end
    table.sort(all, byName)
    return all
end

-- The category filters for the library: the player's categories, then
-- Uncategorized while any list is in it.
function Store:Filters()
    local filters = {}
    local categories = self.database.categories
    local index
    for index = 1, #categories do
        table.insert(filters, categories[index])
    end
    if #self:All(Library.UNCATEGORIZED) > 0 then
        table.insert(filters, Library.UNCATEGORIZED)
    end
    return filters
end
