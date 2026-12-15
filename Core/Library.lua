local _, addon = ...

-- The account-wide library of modifier lists, and each character's links to
-- them. Lists are linked, never copied: every character that links a list
-- edits the same item array. Each character keeps its own on/off state for
-- the lists it links, and a list stays on until it's switched off.
--
-- Works on the saved data Persistence repairs:
--   database.lists       list id -> { name, categoryId, items }
--   database.characters  key -> { linkedLists, activeLists (id -> true) }
--   database.categories  the ordered categories, { { id, name }, ... }
-- A list points at its category by id, so a rename reaches every list. A
-- list without one (or whose category is gone) is Uncategorized, shown
-- last; UNCATEGORIZED_ID stands for it wherever a category id is asked for.
local Library = {
    UNCATEGORIZED = "Uncategorized",
    UNCATEGORIZED_ID = "uncategorized",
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

-- The category { id, name } with id `id`, or nil.
function Store:Category(id)
    local categories = self.database.categories
    local index
    for index = 1, #categories do
        if categories[index].id == id then
            return categories[index]
        end
    end
    return nil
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

-- Creates an empty list named `name` in category `categoryId` (nil for
-- Uncategorized) and links it to the creator. Returns its id, or
-- nil and "empty name" or "unknown character".
function Store:CreateList(name, characterKey, categoryId)
    if type(name) ~= "string" or trim(name) == "" then
        return nil, "empty name"
    end
    if self:Character(characterKey) == nil then
        return nil, "unknown character"
    end
    local id = self:NewId()
    self.database.lists[id] = {
        name = trim(name),
        categoryId = self:Category(categoryId) ~= nil and categoryId or nil,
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

-- The category a list shows under, as its id and name: its own, or
-- Uncategorized.
function Store:CategoryOf(list)
    local category = list.categoryId ~= nil and self:Category(list.categoryId) or nil
    if category ~= nil then
        return category.id, category.name
    end
    return Library.UNCATEGORIZED_ID, Library.UNCATEGORIZED
end

-- This character's linked lists grouped by category, in category order with
-- Uncategorized last. Empty categories are left out. Returns
-- { { id, name, lists = { { id, list, active }, ... } }, ... }.
function Store:Groups(characterKey)
    local character = self:Character(characterKey)
    local byCategory = {}
    local linked = self:Linked(characterKey)
    local index
    for index = 1, #linked do
        local entry = linked[index]
        local categoryId = self:CategoryOf(entry.list)
        byCategory[categoryId] = byCategory[categoryId] or {}
        entry.active = character.activeLists[entry.id] == true
        table.insert(byCategory[categoryId], entry)
    end
    local groups = {}
    local categories = self.database.categories
    for index = 1, #categories do
        local category = categories[index]
        if byCategory[category.id] ~= nil then
            table.insert(groups, { id = category.id, name = category.name, lists = byCategory[category.id] })
        end
    end
    local uncategorized = byCategory[Library.UNCATEGORIZED_ID]
    if uncategorized ~= nil then
        table.insert(groups, { id = Library.UNCATEGORIZED_ID, name = Library.UNCATEGORIZED, lists = uncategorized })
    end
    return groups
end

-- The characters that link list `id` as { key, name, class }, by name,
-- leaving out `exceptKey` when given (to name the others sharing it).
function Store:Users(id, exceptKey)
    local users = {}
    local key, character
    for key, character in pairs(self.database.characters) do
        if character.linkedLists[id] == true and key ~= exceptKey then
            table.insert(users, { key = key, name = character.displayName or key, class = character.class })
        end
    end
    table.sort(users, function(a, b)
        local lowerA, lowerB = string.lower(a.name), string.lower(b.name)
        if lowerA ~= lowerB then
            return lowerA < lowerB
        end
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.key < b.key
    end)
    return users
end

-- The display names of the characters that link list `id`, by name,
-- leaving out `exceptKey` when given.
function Store:UsedBy(id, exceptKey)
    local users = self:Users(id, exceptKey)
    local names = {}
    local index
    for index = 1, #users do
        names[index] = users[index].name
    end
    return names
end

-- Every list in the library as { id, list }, by name. With `categoryId`,
-- only that category's lists (UNCATEGORIZED_ID for those without one).
function Store:All(categoryId)
    local all = {}
    local id, list
    for id, list in pairs(self.database.lists) do
        if categoryId == nil or self:CategoryOf(list) == categoryId then
            table.insert(all, { id = id, list = list })
        end
    end
    table.sort(all, byName)
    return all
end

-- The category filters for the library, as { id, name }: the player's
-- categories, then Uncategorized while any list is in it.
function Store:Filters()
    local filters = {}
    local categories = self.database.categories
    local index
    for index = 1, #categories do
        table.insert(filters, { id = categories[index].id, name = categories[index].name })
    end
    if #self:All(Library.UNCATEGORIZED_ID) > 0 then
        table.insert(filters, { id = Library.UNCATEGORIZED_ID, name = Library.UNCATEGORIZED })
    end
    return filters
end

-- Make a copy: a new list with list `id`'s name, category and items, linked
-- to this character only. Edits to either never reach the other. When this
-- character already has a list by that name, the copy is "<name> (copy)".
-- Returns the new id, or nil and "unknown list" or "unknown character".
function Store:CopyList(id, characterKey)
    local source = self:Get(id)
    if source == nil then
        return nil, "unknown list"
    end
    if self:Character(characterKey) == nil then
        return nil, "unknown character"
    end
    local name = source.name
    local linked = self:Linked(characterKey)
    local index
    for index = 1, #linked do
        if linked[index].list.name == name then
            name = name .. " (copy)"
            break
        end
    end
    local copyId = self:CreateList(name, characterKey, source.categoryId)
    local items = self:Get(copyId).items
    for index = 1, #source.items do
        local entry = {}
        local field, value
        for field, value in pairs(source.items[index]) do
            entry[field] = value
        end
        items[index] = entry
    end
    return copyId
end

-- Stops one character using list `id`: the link and its on/off state go.
-- Other characters keep the list; one nobody uses stays in the library.
-- Returns true, or nil and "not linked".
function Store:Unlink(characterKey, id)
    if not self:IsLinked(characterKey, id) then
        return nil, "not linked"
    end
    local character = self:Character(characterKey)
    character.linkedLists[id] = nil
    character.activeLists[id] = nil
    return true
end

-- Deletes list `id` from the library and from every character at once.
-- Returns the names of the characters that used it, or nil and
-- "unknown list".
function Store:DeleteList(id)
    if self:Get(id) == nil then
        return nil, "unknown list"
    end
    local users = self:UsedBy(id)
    local _, character
    for _, character in pairs(self.database.characters) do
        character.linkedLists[id] = nil
        character.activeLists[id] = nil
    end
    self.database.lists[id] = nil
    return users
end

-- Renames list `id` (trimmed); the id stays, so every character sees the new
-- name. Returns true, or nil and "unknown list" or "empty name".
function Store:RenameList(id, name)
    local list = self:Get(id)
    if list == nil then
        return nil, "unknown list"
    end
    name = trim(name)
    if name == "" then
        return nil, "empty name"
    end
    list.name = name
    return true
end

-- Moves list `id` to category `categoryId` (nil or Uncategorized: none), on
-- every character. Returns true, or nil and "unknown list" or "unknown
-- category".
function Store:SetCategory(id, categoryId)
    local list = self:Get(id)
    if list == nil then
        return nil, "unknown list"
    end
    if categoryId == Library.UNCATEGORIZED_ID then
        categoryId = nil
    end
    if categoryId ~= nil and self:Category(categoryId) == nil then
        return nil, "unknown category"
    end
    list.categoryId = categoryId
    return true
end

-- Every saved character: {key, name}, by name.
function Store:Characters()
    local characters = {}
    local key, character
    for key, character in pairs(self.database.characters) do
        table.insert(characters, { key = key, name = character.displayName or key })
    end
    table.sort(characters, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.key < b.key
    end)
    return characters
end

-- Forgets character `characterKey`: its data, links and on/off states go,
-- so it leaves every list's users. Its lists stay in the library. The
-- character playing now (`currentKey`) can't be forgotten. Returns true, or
-- nil and "current character" or "unknown character".
function Store:ForgetCharacter(characterKey, currentKey)
    if characterKey == currentKey then
        return nil, "current character"
    end
    if self:Character(characterKey) == nil then
        return nil, "unknown character"
    end
    self.database.characters[characterKey] = nil
    return true
end

Library.MAX_CATEGORY = 24

-- A name with the ends trimmed, and its key for comparing: lower case.
local function categoryKey(name)
    return string.lower(trim(name))
end

-- Why `name` can't be a category (renaming `exceptId`), or nil when it can:
-- "empty name", "too long", or "taken" (another category's name ignoring
-- case and spaces at the ends, or Uncategorized).
function Store:CategoryNameProblem(name, exceptId)
    local key = categoryKey(name or "")
    if key == "" then
        return "empty name"
    end
    if string.len(trim(name)) > Library.MAX_CATEGORY then
        return "too long"
    end
    if key == string.lower(Library.UNCATEGORIZED) then
        return "taken"
    end
    local categories = self:Categories()
    local index
    for index = 1, #categories do
        if categories[index].id ~= exceptId and categoryKey(categories[index].name) == key then
            return "taken"
        end
    end
    return nil
end

-- Adds a category at the end. Returns its id, or nil and the problem.
function Store:AddCategory(name)
    local problem = self:CategoryNameProblem(name)
    if problem ~= nil then
        return nil, problem
    end
    local categories = self:Categories()
    local id = addon.Persistence.NewCategoryId(categories)
    table.insert(categories, { id = id, name = trim(name) })
    return id
end

-- Renames category `id`; every list in it shows the new name on every
-- character. Returns true, or nil and "unknown category" or the problem.
function Store:RenameCategory(id, name)
    local category = self:Category(id)
    if category == nil then
        return nil, "unknown category"
    end
    local problem = self:CategoryNameProblem(name, id)
    if problem ~= nil then
        return nil, problem
    end
    category.name = trim(name)
    return true
end

-- How many lists are in category `id`.
function Store:CategoryCount(id)
    local count = 0
    local _, list
    for _, list in pairs(self.database.lists) do
        if list.categoryId == id then
            count = count + 1
        end
    end
    return count
end

-- Deletes category `id`; its lists move to Uncategorized. Returns how many
-- lists moved, or nil and "unknown category".
function Store:DeleteCategory(id)
    local categories = self:Categories()
    local index
    for index = 1, #categories do
        if categories[index].id == id then
            table.remove(categories, index)
            local moved = 0
            local _, list
            for _, list in pairs(self.database.lists) do
                if list.categoryId == id then
                    list.categoryId = nil
                    moved = moved + 1
                end
            end
            return moved
        end
    end
    return nil, "unknown category"
end
