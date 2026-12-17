local _, addon = ...

-- Sets up EDC's starter content from a per-client kit (Data/StarterKit_*.lua):
-- the Universal defaults, a starter character list, starter library lists
-- (Junk lists linked to every character; profession samples left in the
-- Library), and the starter Mission Profiles. Pure Lua over the saved data.
--
-- A kit:
--   universal  item rows for the Universal list
--   character  item rows for a brand-new character's own list
--   lists      { { key, name, category, subcategory, linkAll, items } }:
--              `key` is a stable starter key; `linkAll` links the list to
--              every character
--   profiles   { { name, lists = { starter key, ... } } }
--   selected   the profile a brand-new character starts on
-- An item row is { itemID, mode, count, ignore }: `ignore` rows start
-- ignored (unlocked) on each character the kit sets up, on the lists the kit
-- gives it, so they clear the first time the item is carried.
--
-- The account part runs once (database.starterKit.applied); each character
-- is set up once (character.starterKit). A brand-new character gets the
-- starter character list and starts on `selected`. A character from before
-- the starter kit keeps its own list and stays on Custom, gets the starter
-- profiles to try, and is shown a one-time note about Universal
-- (character.notes.universal).
local StarterKit = {}
addon.StarterKit = StarterKit

-- The kit for client `clientId` ("forever" or "retail"), or nil.
function StarterKit.ForClient(clientId)
    return (addon.STARTER_KITS or {})[clientId]
end

local function copyRow(row)
    return { itemID = row.itemID, mode = row.mode == "limit" and "limit" or "carry", count = row.count,
        allowExtras = row.allowExtras == true, anyRank = row.anyRank == true }
end

local function hasItem(entries, itemID)
    local index
    for index = 1, #entries do
        if entries[index].itemID == itemID then
            return true
        end
    end
    return false
end

-- The id of the category named `name` under `parentId` (nil: top level),
-- made when it's missing.
local function ensureCategory(library, name, parentId)
    local categories = library:Categories()
    local index
    for index = 1, #categories do
        local category = categories[index]
        if category.parentId == parentId and string.lower(category.name) == string.lower(name) then
            return category.id
        end
    end
    if parentId == nil then
        return (library:AddCategory(name))
    end
    return (library:AddSubcategory(parentId, name))
end

local function state(database)
    if type(database.starterKit) ~= "table" then
        database.starterKit = {}
    end
    if type(database.starterKit.lists) ~= "table" then
        database.starterKit.lists = {}
    end
    return database.starterKit
end

-- The library id of the starter list `key`, while it still exists.
function StarterKit.ListId(database, key)
    local id = state(database).lists[key]
    if id ~= nil and database.lists[id] ~= nil then
        return id
    end
    return nil
end

-- Once per account: the Universal defaults (rows not already there) and
-- the starter library lists, linking the `linkAll` ones to every known
-- character.
function StarterKit.ApplyAccount(database, kit)
    local kitState = state(database)
    if kitState.applied then
        return false
    end
    local library = addon.Library.Create(database)
    local index
    for index = 1, #(kit.universal or {}) do
        local row = kit.universal[index]
        if not hasItem(database.universalList, row.itemID) then
            table.insert(database.universalList, copyRow(row))
        end
    end
    for index = 1, #(kit.lists or {}) do
        local definition = kit.lists[index]
        local categoryId
        if definition.category ~= nil then
            categoryId = ensureCategory(library, definition.category)
            if definition.subcategory ~= nil and categoryId ~= nil then
                categoryId = ensureCategory(library, definition.subcategory, categoryId)
            end
        end
        local id = library:CreateLibraryList(definition.name, categoryId)
        local items = database.lists[id].items
        local rowIndex
        for rowIndex = 1, #(definition.items or {}) do
            table.insert(items, copyRow(definition.items[rowIndex]))
        end
        kitState.lists[definition.key] = id
        if definition.linkAll then
            local key
            for key in pairs(database.characters) do
                library:Link(key, id)
            end
        end
    end
    kitState.applied = true
    return true
end

-- Ignores (unlocked) every `ignore` row of `rows` that's on `entries`.
local function ignoreRows(character, listId, rows, entries)
    local index
    for index = 1, #(rows or {}) do
        local row = rows[index]
        if row.ignore and row.mode ~= "limit" and hasItem(entries, row.itemID) then
            addon.Ignores.Ignore(character, listId, row.itemID, 0)
        end
    end
end

-- Once per character: links the `linkAll` lists, adds the starter
-- profiles, sets up the starting ignores, and for a brand-new character
-- (`isNew`) fills its own list and picks `selected`. An older character
-- gets the Universal note instead.
function StarterKit.ApplyCharacter(database, characterKey, kit, isNew)
    local character = database.characters[characterKey]
    if character == nil or character.starterKit then
        return false
    end
    local library = addon.Library.Create(database)
    local Profiles, Ignores = addon.Profiles, addon.Ignores
    local index
    for index = 1, #(kit.lists or {}) do
        local definition = kit.lists[index]
        local id = StarterKit.ListId(database, definition.key)
        if definition.linkAll and id ~= nil then
            library:Link(characterKey, id)
            ignoreRows(character, id, definition.items, database.lists[id].items)
        end
    end
    ignoreRows(character, Ignores.UNIVERSAL, kit.universal, database.universalList)
    if isNew and #character.characterList == 0 then
        for index = 1, #(kit.character or {}) do
            table.insert(character.characterList, copyRow(kit.character[index]))
        end
    end
    -- Also when the list was kept (resetkit): its starter rows start ignored.
    if isNew then
        ignoreRows(character, Ignores.CHARACTER, kit.character, character.characterList)
    end
    for index = 1, #(kit.profiles or {}) do
        local definition = kit.profiles[index]
        local profileId = Profiles.Create(character, definition.name)
        if profileId ~= nil then
            local keyIndex
            for keyIndex = 1, #(definition.lists or {}) do
                local id = StarterKit.ListId(database, definition.lists[keyIndex])
                if id ~= nil then
                    Profiles.SetChecked(character, profileId, id, true)
                end
            end
            if isNew and definition.name == kit.selected then
                Profiles.Select(character, profileId)
            end
        end
    end
    if not isNew then
        character.notes = type(character.notes) == "table" and character.notes or {}
        character.notes.universal = true
    end
    character.starterKit = true
    return true
end

-- What Reset would take away: the starter lists still in the library, and
-- the characters with a profile named like one of the kit's. Returns
-- { lists = { name, ... }, profiles = count }.
function StarterKit.ResetPreview(database, kit)
    local preview = { lists = {}, profiles = 0 }
    local key, id
    for key, id in pairs(state(database).lists) do
        if database.lists[id] ~= nil then
            table.insert(preview.lists, database.lists[id].name)
        end
    end
    table.sort(preview.lists)
    local names = {}
    local index
    for index = 1, #(kit and kit.profiles or {}) do
        names[string.lower(kit.profiles[index].name)] = true
    end
    local _, character
    for _, character in pairs(database.characters) do
        for index = 1, #(character.profiles or {}) do
            if names[string.lower(character.profiles[index].name)] then
                preview.profiles = preview.profiles + 1
            end
        end
    end
    return preview
end

-- For testing the kit (a Dev build command): takes away what it set up so
-- the next Apply starts fresh. Deletes the starter lists (from every
-- character) and every character's profiles named like the kit's, and
-- forgets that the account and each character were set up. Universal rows,
-- character lists, categories and the player's own lists stay. Returns the
-- preview of what went.
function StarterKit.Reset(database, kit)
    local preview = StarterKit.ResetPreview(database, kit)
    local library = addon.Library.Create(database)
    local key, id
    for key, id in pairs(state(database).lists) do
        if database.lists[id] ~= nil then
            library:DeleteList(id)
        end
    end
    local names = {}
    local index
    for index = 1, #(kit and kit.profiles or {}) do
        names[string.lower(kit.profiles[index].name)] = true
    end
    local _, character
    for _, character in pairs(database.characters) do
        for index = #(character.profiles or {}), 1, -1 do
            local profile = character.profiles[index]
            if names[string.lower(profile.name)] then
                addon.Profiles.Delete(character, profile.id)
            end
        end
        character.starterKit = nil
        if type(character.notes) == "table" then
            character.notes.universal = nil
        end
    end
    database.starterKit = nil
    return preview
end

-- The account part, then this character's.
function StarterKit.Apply(database, characterKey, kit, isNew)
    if kit == nil then
        return false
    end
    StarterKit.ApplyAccount(database, kit)
    return StarterKit.ApplyCharacter(database, characterKey, kit, isNew)
end
