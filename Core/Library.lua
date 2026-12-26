local _, addon = ...

-- The account-wide library of modifier lists, and each character's links to
-- them. Lists are linked, never copied: every character that links a list
-- edits the same item array. Which linked lists are on comes from the
-- character's selected Mission Profile (Profiles).
--
-- Works on the saved data Persistence repairs:
--   database.lists       list id -> { name, categoryId, items }
--   database.characters  key -> { linkedLists (id -> true), profiles,
--                        selectedProfile }
--   database.categories  the ordered categories, { { id, name, parentId }, ... }
-- A list points at its category by id, so a rename reaches every list. A
-- list without one (or whose category is gone) is Uncategorized, shown
-- last; UNCATEGORIZED_ID stands for it wherever a category id is asked for.
-- A category with a parentId is a subcategory, one level deep: a list sits
-- directly in a category or in one of its subcategories.
local Library = {
    UNCATEGORIZED = "Uncategorized",
    UNCATEGORIZED_ID = "uncategorized",
    ID_PREFIX = "list",
    SEPARATOR = " › ",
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

-- Category `id`'s name with its parent's in front ("Professions ›
-- Blacksmithing"), or nil when there's no such category.
function Store:CategoryLabel(id)
    local category = self:Category(id)
    if category == nil then
        return nil
    end
    local parent = category.parentId ~= nil and self:Category(category.parentId) or nil
    if parent ~= nil then
        return parent.name .. Library.SEPARATOR .. category.name
    end
    return category.name
end

-- Every category in tree order: each top-level category, then its
-- subcategories, as { id, name, parentId, depth (0 or 1), label }.
function Store:CategoryTree()
    local categories = self.database.categories
    local ordered = {}
    local index
    for index = 1, #categories do
        local top = categories[index]
        if top.parentId == nil then
            table.insert(ordered, { id = top.id, name = top.name, depth = 0, label = top.name })
            local subIndex
            for subIndex = 1, #categories do
                local sub = categories[subIndex]
                if sub.parentId == top.id then
                    table.insert(ordered, { id = sub.id, name = sub.name, parentId = top.id, depth = 1,
                        label = top.name .. Library.SEPARATOR .. sub.name })
                end
            end
        end
    end
    return ordered
end

-- The subcategories of category `id`, in order.
function Store:Subcategories(id)
    local subs = {}
    local categories = self.database.categories
    local index
    for index = 1, #categories do
        if categories[index].parentId == id then
            table.insert(subs, categories[index])
        end
    end
    return subs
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

-- Creates an empty list in the library, linked to no character (a starter
-- list waiting for Use list or Make a copy). Returns its id, or nil and
-- "empty name".
function Store:CreateLibraryList(name, categoryId)
    if type(name) ~= "string" or trim(name) == "" then
        return nil, "empty name"
    end
    local id = self:NewId()
    self.database.lists[id] = {
        name = trim(name),
        categoryId = self:Category(categoryId) ~= nil and categoryId or nil,
        items = {},
    }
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

-- Whether list `id` is on: checked in the character's selected profile.
function Store:IsActive(characterKey, id)
    return self:IsLinked(characterKey, id)
        and addon.Profiles.ActiveListIds(self:Character(characterKey))[id] == true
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
-- only the ones the selected profile checks.
function Store:Linked(characterKey, activeOnly)
    local character = self:Character(characterKey)
    local linked = {}
    if character == nil then
        return linked
    end
    local active = activeOnly and addon.Profiles.ActiveListIds(character) or nil
    local id
    for id in pairs(character.linkedLists) do
        local list = self:Get(id)
        if list ~= nil and (not activeOnly or active[id] == true) then
            table.insert(linked, { id = id, list = list })
        end
    end
    table.sort(linked, byName)
    return linked
end

function Store:Active(characterKey)
    return self:Linked(characterKey, true)
end

-- The category a list shows under, as its id and label ("Professions ›
-- Blacksmithing" for a subcategory): its own, or Uncategorized.
function Store:CategoryOf(list)
    local category = list.categoryId ~= nil and self:Category(list.categoryId) or nil
    if category ~= nil then
        return category.id, self:CategoryLabel(category.id)
    end
    return Library.UNCATEGORIZED_ID, Library.UNCATEGORIZED
end

-- The lists by category, as a tree: every category in order, each with its
-- own lists and its subcategories (with theirs), then Uncategorized when
-- any list is in it. With `characterKey`, only that character's linked
-- lists (each marked `active` when the selected profile checks it);
-- without, every list in the library. Lists
-- are by name. Returns { { id, name, label, lists = { { id, list, active
-- }, ... }, children = { { id, name, label, parentId, lists }, ... } }, ... }.
function Store:Tree(characterKey)
    local entries
    if characterKey ~= nil then
        entries = self:Linked(characterKey)
        local character = self:Character(characterKey)
        local active = character ~= nil and addon.Profiles.ActiveListIds(character) or {}
        local index
        for index = 1, #entries do
            entries[index].active = active[entries[index].id] == true
        end
    else
        entries = self:All()
    end
    local byCategory = {}
    local index
    for index = 1, #entries do
        local categoryId = self:CategoryOf(entries[index].list)
        byCategory[categoryId] = byCategory[categoryId] or {}
        table.insert(byCategory[categoryId], entries[index])
    end
    local tree = {}
    local categories = self:CategoryTree()
    for index = 1, #categories do
        local category = categories[index]
        local node = { id = category.id, name = category.name, label = category.label,
            lists = byCategory[category.id] or {} }
        if category.depth == 0 then
            node.children = {}
            table.insert(tree, node)
        else
            node.parentId = category.parentId
            table.insert(tree[#tree].children, node)
        end
    end
    local uncategorized = byCategory[Library.UNCATEGORIZED_ID]
    if uncategorized ~= nil then
        table.insert(tree, { id = Library.UNCATEGORIZED_ID, name = Library.UNCATEGORIZED,
            label = Library.UNCATEGORIZED, lists = uncategorized, children = {} })
    end
    return tree
end

-- This character's linked lists grouped by category, in tree order:
-- each category, then each of its subcategories (depth 1), with
-- Uncategorized last. A category shows when it or one of its
-- subcategories holds a list. Returns { { id, name, label, depth,
-- parentId, lists = { { id, list, active }, ... } }, ... }.
function Store:Groups(characterKey)
    local groups = {}
    local tree = self:Tree(characterKey)
    local index
    for index = 1, #tree do
        local node = tree[index]
        local children = {}
        local childIndex
        for childIndex = 1, #node.children do
            local child = node.children[childIndex]
            if #child.lists > 0 then
                table.insert(children, { id = child.id, name = child.name, label = child.label, depth = 1,
                    parentId = node.id, lists = child.lists })
            end
        end
        if #node.lists > 0 or #children > 0 then
            table.insert(groups, { id = node.id, name = node.name, label = node.label, depth = 0,
                lists = node.lists })
            for childIndex = 1, #children do
                table.insert(groups, children[childIndex])
            end
        end
    end
    return groups
end

-- The ids of this character's linked lists under category `categoryId`:
-- its own and its subcategories' (UNCATEGORIZED_ID: those without one).
function Store:GroupListIds(characterKey, categoryId)
    local ids = {}
    local linked = self:Linked(characterKey)
    local index
    for index = 1, #linked do
        local listCategory = self:CategoryOf(linked[index].list)
        local category = self:Category(listCategory)
        if listCategory == categoryId or (category ~= nil and category.parentId == categoryId) then
            table.insert(ids, linked[index].id)
        end
    end
    return ids
end

-- How character `key` is shown: its first name (displayName), or its full
-- name when another saved character shares that first name.
function Store:ShownName(key)
    local character = self.database.characters[key]
    if character == nil then
        return key
    end
    local name = character.displayName or key
    if type(character.fullName) == "string" and character.fullName ~= name then
        local lower = string.lower(name)
        local otherKey, other
        for otherKey, other in pairs(self.database.characters) do
            if otherKey ~= key and string.lower(other.displayName or otherKey) == lower then
                return character.fullName
            end
        end
    end
    return name
end

-- The name to address mail to character `key` by: the full name when it's
-- known (Forever "First Last"), else its display name, else nil.
function Store:MailName(key)
    local character = self.database.characters[key]
    if character == nil then
        return nil
    end
    return character.fullName or character.displayName or key
end

-- The characters that link list `id` as { key, name, class }, by name,
-- leaving out `exceptKey` when given (to name the others sharing it).
function Store:Users(id, exceptKey)
    local users = {}
    local key, character
    for key, character in pairs(self.database.characters) do
        if character.linkedLists[id] == true and key ~= exceptKey then
            table.insert(users, { key = key, name = self:ShownName(key), class = character.class })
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
-- only that category's lists, its subcategories' included
-- (UNCATEGORIZED_ID for those without one).
function Store:All(categoryId)
    local all = {}
    local id, list
    for id, list in pairs(self.database.lists) do
        local listCategory = self:CategoryOf(list)
        local category = self:Category(listCategory)
        if categoryId == nil or listCategory == categoryId
            or (category ~= nil and category.parentId == categoryId)
        then
            table.insert(all, { id = id, list = list })
        end
    end
    table.sort(all, byName)
    return all
end

-- The category filters for the library, in tree order, as { id, name,
-- label, depth }: the player's categories and subcategories, then
-- Uncategorized while any list is in it.
function Store:Filters()
    local filters = self:CategoryTree()
    if #self:All(Library.UNCATEGORIZED_ID) > 0 then
        table.insert(filters, { id = Library.UNCATEGORIZED_ID, name = Library.UNCATEGORIZED,
            label = Library.UNCATEGORIZED, depth = 0 })
    end
    return filters
end

-- Make a copy: a new list with list `id`'s name, category and items (what
-- and how many: never sources or dispositions), linked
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
    -- Items, counts and flags only: sources and dispositions belong to each
    -- character, so a copy never changes them.
    for index = 1, #source.items do
        local row = source.items[index]
        items[index] = { itemID = row.itemID, mode = row.mode, count = row.count,
            allowExtras = row.allowExtras, anyRank = row.anyRank }
    end
    return copyId
end

-- Stops one character using list `id`: the link goes, and the list leaves
-- every one of the character's profiles.
-- Other characters keep the list; one nobody uses stays in the library.
-- Returns true, or nil and "not linked".
function Store:Unlink(characterKey, id)
    if not self:IsLinked(characterKey, id) then
        return nil, "not linked"
    end
    local character = self:Character(characterKey)
    character.linkedLists[id] = nil
    addon.Profiles.RemoveList(character, id)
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
        addon.Profiles.RemoveList(character, id)
        -- A later list may reuse the id: its ignores mustn't carry over.
        if type(character.ignores) == "table" then
            character.ignores[id] = nil
        end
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
        table.insert(characters, { key = key, name = self:ShownName(key) })
    end
    table.sort(characters, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.key < b.key
    end)
    return characters
end

-- Forgets character `characterKey`: its data, links and profiles go,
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
    local _, other
    for _, other in pairs(self.database.characters) do
        addon.SupplyRequests.Forget(other, characterKey)
    end
    return true
end

Library.MAX_CATEGORY = 24

-- A name with the ends trimmed, and its key for comparing: lower case.
local function categoryKey(name)
    return string.lower(trim(name))
end

-- Why `name` can't be a category under `parentId` (nil: top level),
-- renaming `exceptId`, or nil when it can: "empty name", "too long", or
-- "taken" (another name under the same parent, ignoring case and spaces at
-- the ends, or Uncategorized at the top level).
function Store:CategoryNameProblem(name, exceptId, parentId)
    local key = categoryKey(name or "")
    if key == "" then
        return "empty name"
    end
    if string.len(trim(name)) > Library.MAX_CATEGORY then
        return "too long"
    end
    if parentId == nil and key == string.lower(Library.UNCATEGORIZED) then
        return "taken"
    end
    local categories = self:Categories()
    local index
    for index = 1, #categories do
        if categories[index].id ~= exceptId and categories[index].parentId == parentId
            and categoryKey(categories[index].name) == key
        then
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

-- Adds a subcategory under top-level category `parentId`, after its other
-- subcategories. Returns its id, or nil and "unknown category", "too deep"
-- (the parent is itself a subcategory) or the name's problem.
function Store:AddSubcategory(parentId, name)
    local parent = self:Category(parentId)
    if parent == nil then
        return nil, "unknown category"
    end
    if parent.parentId ~= nil then
        return nil, "too deep"
    end
    local problem = self:CategoryNameProblem(name, nil, parentId)
    if problem ~= nil then
        return nil, problem
    end
    local categories = self:Categories()
    local id = addon.Persistence.NewCategoryId(categories)
    local position = #categories + 1
    local index
    for index = 1, #categories do
        if categories[index].id == parentId or categories[index].parentId == parentId then
            position = index + 1
        end
    end
    table.insert(categories, position, { id = id, name = trim(name), parentId = parentId })
    return id
end

-- Renames category `id`; every list in it shows the new name on every
-- character. Returns true, or nil and "unknown category" or the problem.
function Store:RenameCategory(id, name)
    local category = self:Category(id)
    if category == nil then
        return nil, "unknown category"
    end
    local problem = self:CategoryNameProblem(name, id, category.parentId)
    if problem ~= nil then
        return nil, problem
    end
    category.name = trim(name)
    return true
end

-- How many lists are in category `id`, its subcategories' included.
function Store:CategoryCount(id)
    local count = 0
    local _, list
    for _, list in pairs(self.database.lists) do
        local category = list.categoryId ~= nil and self:Category(list.categoryId) or nil
        if list.categoryId == id or (category ~= nil and category.parentId == id) then
            count = count + 1
        end
    end
    return count
end

-- Deletes category `id`. A subcategory's lists move up to its parent. A
-- top-level category's lists, and its subcategories' lists, move to
-- Uncategorized, and its subcategories go too. Returns how many lists
-- moved, or nil and "unknown category".
function Store:DeleteCategory(id)
    local category = self:Category(id)
    if category == nil then
        return nil, "unknown category"
    end
    local gone = { [id] = true }
    local destination = category.parentId
    if destination == nil then
        local subs = self:Subcategories(id)
        local index
        for index = 1, #subs do
            gone[subs[index].id] = true
        end
    end
    local categories = self:Categories()
    local index
    for index = #categories, 1, -1 do
        if gone[categories[index].id] then
            table.remove(categories, index)
        end
    end
    local moved = 0
    local _, list
    for _, list in pairs(self.database.lists) do
        if list.categoryId ~= nil and gone[list.categoryId] then
            list.categoryId = destination
            moved = moved + 1
        end
    end
    return moved
end
