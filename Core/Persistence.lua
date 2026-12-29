local _, addon = ...

-- Owns the shape of the account-wide saved data (`EveryDayCarryDB`, or
-- `EveryDayCarryDevDB` for the Dev build), its schema version and its ordered
-- migrations. It never raises on missing or malformed data: each field is
-- repaired where it can be and reset to its default where it can't. Fields
-- it doesn't know are kept as they are.
--
--   schemaVersion  this shape's version
--   settings       account-wide settings (SettingsModel fills them in)
--   lists          the modifier library: list id -> { name, categoryId, items }
--                  (categoryId: a category's id, or nil for Uncategorized)
--   universalList  the Universal list (items): one account-wide list, always
--                  on for every character. It isn't in the library, so it
--                  can't be linked, unlinked or deleted.
--   characters     character key (CharacterKey: Forever by full name)
--                  -> {
--                      displayName, fullName (Forever: "First Last"
--                      for mail), class, characterList (items: the
--                      character's own list on the Base kit page),
--                      linkedLists (list id -> true), profiles and
--                      selectedProfile (Mission Profiles: see Profiles),
--                      ignores (list id -> itemID -> { locked }: see
--                      Ignores),
--                      sources and actions (itemID -> this character's
--                      source and disposition: see CharacterRoutes),
--                      bank (snapshot), bags (snapshot: see
--                      CharacterSnapshot), lastSeen }
--   exclusions     excluded locations
--   categories     the ordered list categories: { { id, name, parentId },
--                  ... }. Lists point at a category by id, so renaming it
--                  renames it for every list. A category with a parentId is
--                  a subcategory of that (top-level) category: one level
--                  deep only.
--
-- An item entry is { itemID, mode = "carry" | "limit", count, allowExtras,
-- anyRank }: what to carry and how many. Sources and dispositions belong to
-- each character (CharacterRoutes), not to rows; rows before version 4
-- carried them, and the version 4 migration moved them.
local Persistence = {
    SCHEMA_VERSION = 5,
    DEFAULT_CATEGORIES = { "Role", "Dungeon", "Raid", "Professions", "Other" },
    CATEGORY_ID_PREFIX = "cat",
    -- MIGRATIONS[n] upgrades data at version n - 1 to version n.
    MIGRATIONS = {},
}
addon.Persistence = Persistence

-- A category id not used in `categories` yet: "cat1", "cat2", ...
function Persistence.NewCategoryId(categories)
    local used = {}
    local index
    for index = 1, #categories do
        local id = type(categories[index]) == "table" and categories[index].id or nil
        if id ~= nil then
            used[id] = true
        end
    end
    local number = 1
    while used[Persistence.CATEGORY_ID_PREFIX .. number] do
        number = number + 1
    end
    return Persistence.CATEGORY_ID_PREFIX .. number
end

local function defaultCategories()
    local categories = {}
    local index
    for index = 1, #Persistence.DEFAULT_CATEGORIES do
        table.insert(categories, { id = Persistence.CATEGORY_ID_PREFIX .. index,
            name = Persistence.DEFAULT_CATEGORIES[index] })
    end
    return categories
end

local function isWholeNumber(value)
    return type(value) == "number" and value == math.floor(value) and value == value
end

local function tableOr(value, default)
    if type(value) == "table" then
        return value
    end
    return default
end

function Persistence.NewDatabase()
    return {
        schemaVersion = Persistence.SCHEMA_VERSION,
        settings = {},
        lists = {},
        universalList = {},
        characters = {},
        exclusions = {},
        categories = defaultCategories(),
    }
end

function Persistence.NewCharacter(displayName, class)
    return {
        displayName = displayName,
        class = class,
        characterList = {},
        linkedLists = {},
        profiles = { addon.Profiles.NewCustom() },
        selectedProfile = addon.Profiles.CUSTOM_ID,
        ignores = {},
        sources = {},
        actions = {},
        recipes = {},
        bank = {},
        storage = {},
        requests = {},
        incoming = {},
        bags = {},
        settings = {},
    }
end

-- One item entry repaired, or nil when it has no usable item ID.
function Persistence.RepairItem(entry)
    if type(entry) ~= "table" or not isWholeNumber(entry.itemID) or entry.itemID <= 0 then
        return nil
    end
    if entry.mode ~= "carry" and entry.mode ~= "limit" then
        entry.mode = "carry"
    end
    local count = entry.count
    if type(count) == "number" and count == count and count < math.huge then
        entry.count = math.max(0, math.floor(count))
    else
        entry.count = 1
    end
    if type(entry.allowExtras) ~= "boolean" then
        entry.allowExtras = false
    end
    if type(entry.anyRank) ~= "boolean" then
        entry.anyRank = false
    end
    -- Rows hold no routes since version 4: any left over go.
    addon.CharacterRoutes.StripRow(entry)
    return entry
end

-- An item list repaired into a gap-free array; unusable entries are dropped.
function Persistence.RepairItems(items)
    local repaired = {}
    if type(items) ~= "table" then
        return repaired
    end
    -- pairs, not ipairs: a damaged array may have holes.
    local indexes = {}
    local key
    for key in pairs(items) do
        if isWholeNumber(key) and key >= 1 then
            table.insert(indexes, key)
        end
    end
    table.sort(indexes)
    local index
    for index = 1, #indexes do
        local entry = Persistence.RepairItem(items[indexes[index]])
        if entry ~= nil then
            table.insert(repaired, entry)
        end
    end
    return repaired
end

-- A set of list ids (id -> true); anything else is dropped.
local function repairIdSet(set)
    local repaired = {}
    if type(set) ~= "table" then
        return repaired
    end
    local id, value
    for id, value in pairs(set) do
        if type(id) == "string" and value == true then
            repaired[id] = true
        end
    end
    return repaired
end

local function repairLists(lists)
    lists = tableOr(lists, {})
    local id, list
    for id, list in pairs(lists) do
        if type(id) ~= "string" or type(list) ~= "table" then
            lists[id] = nil
        else
            if type(list.name) ~= "string" or list.name == "" then
                list.name = "Untitled list"
            end
            if list.categoryId ~= nil and (type(list.categoryId) ~= "string" or list.categoryId == "") then
                list.categoryId = nil
            end
            list.items = Persistence.RepairItems(list.items)
        end
    end
    return lists
end

-- The character's profiles: an array of { id, name, lists } with distinct
-- ids and names, checking only lists the character links that still exist.
-- Custom is always there, named Custom. Older data without profiles gets
-- Custom holding the lists that were switched on. A selected profile that's
-- gone falls back to Custom.
local function repairProfiles(character, lists)
    local Profiles = addon.Profiles
    local profiles = character.profiles
    if type(profiles) ~= "table" then
        profiles = { Profiles.NewCustom(repairIdSet(character.activeLists)) }
    end
    character.activeLists = nil
    local indexes = {}
    local key
    for key in pairs(profiles) do
        if isWholeNumber(key) and key >= 1 then
            table.insert(indexes, key)
        end
    end
    table.sort(indexes)
    -- Custom first, so the name "Custom" stays its own.
    local ordered = {}
    local index
    for index = 1, #indexes do
        local profile = profiles[indexes[index]]
        if type(profile) == "table" and profile.id == Profiles.CUSTOM_ID then
            table.insert(ordered, 1, profile)
        else
            table.insert(ordered, profile)
        end
    end
    local repaired, seenIds, seenNames = {}, {}, {}
    local hasCustom = false
    for index = 1, #ordered do
        local profile = ordered[index]
        if type(profile) == "table" and type(profile.id) == "string" and profile.id ~= ""
            and not seenIds[profile.id]
        then
            if profile.id == Profiles.CUSTOM_ID then
                profile.name = Profiles.CUSTOM_NAME
            end
            if type(profile.name) == "string" and profile.name ~= ""
                and not seenNames[string.lower(profile.name)]
            then
                if profile.id == Profiles.CUSTOM_ID then
                    hasCustom = true
                end
                seenIds[profile.id] = true
                seenNames[string.lower(profile.name)] = true
                local checked = repairIdSet(profile.lists)
                local id
                for id in pairs(checked) do
                    if character.linkedLists[id] ~= true or lists[id] == nil then
                        checked[id] = nil
                    end
                end
                profile.lists = checked
                table.insert(repaired, profile)
            end
        end
    end
    if not hasCustom then
        table.insert(repaired, 1, Profiles.NewCustom())
    end
    character.profiles = repaired
    if type(character.selectedProfile) ~= "string" or not seenIds[character.selectedProfile] then
        character.selectedProfile = Profiles.CUSTOM_ID
    end
end

-- Ignores by list id ("universal", "character", "recipes" or a library list) and item ID,
-- each { locked = boolean }. Ignores for lists that are gone are dropped.
local function repairIgnores(ignores, lists)
    local repaired = {}
    if type(ignores) ~= "table" then
        return repaired
    end
    local listId, items
    for listId, items in pairs(ignores) do
        if type(listId) == "string" and type(items) == "table"
            and (listId == addon.Ignores.UNIVERSAL or listId == addon.Ignores.CHARACTER
                or listId == addon.Ignores.RECIPES or lists[listId] ~= nil)
        then
            local kept = {}
            local itemID, ignore
            for itemID, ignore in pairs(items) do
                if isWholeNumber(itemID) and itemID > 0 then
                    kept[itemID] = { locked = type(ignore) == "table" and ignore.locked == true }
                end
            end
            if next(kept) ~= nil then
                repaired[listId] = kept
            end
        end
    end
    return repaired
end

local function repairCharacters(characters, lists)
    characters = tableOr(characters, {})
    local key, character
    for key, character in pairs(characters) do
        if type(key) ~= "string" or type(character) ~= "table" then
            characters[key] = nil
        else
            if type(character.displayName) ~= "string" or character.displayName == "" then
                character.displayName = key
            end
            if character.fullName ~= nil and (type(character.fullName) ~= "string" or character.fullName == "") then
                character.fullName = nil
            end
            if character.class ~= nil and type(character.class) ~= "string" then
                character.class = nil
            end
            character.characterList = Persistence.RepairItems(character.characterList)
            character.linkedLists = repairIdSet(character.linkedLists)
            repairProfiles(character, lists)
            character.ignores = repairIgnores(character.ignores, lists)
            addon.CharacterRoutes.Repair(character, key)
            character.recipes = addon.RecipeBook.Repair(character.recipes)
            character.bank = tableOr(character.bank, {})
            -- Items to keep in the bank, with amounts; added in 1.5.0, no conversion.
            character.storage = addon.StorageList.Repair(character.storage)
            -- What it asks the other characters for; added in 1.5.0, no conversion.
            character.requests = addon.SupplyRequests.Repair(character.requests)
            -- Items in the mail to it, also added in 1.5.0.
            character.incoming = addon.SupplyRequests.RepairIncoming(character.incoming)
            character.bags = tableOr(character.bags, {})
            character.settings = tableOr(character.settings, {})
            if character.lastSeen ~= nil and type(character.lastSeen) ~= "number" then
                character.lastSeen = nil
            end
            -- Set up by the starter kit, and its one-time notes.
            character.starterKit = character.starterKit == true or nil
            character.notes = type(character.notes) == "table" and character.notes or nil
        end
    end
    return characters
end

-- Keeps exclusions with a zone name, and a subzone name or none.
local function repairExclusions(exclusions)
    local kept = {}
    if type(exclusions) ~= "table" then
        return kept
    end
    local index
    for index = 1, #exclusions do
        local entry = exclusions[index]
        if type(entry) == "table" and type(entry.zone) == "string" and entry.zone ~= ""
            and (entry.subzone == nil or (type(entry.subzone) == "string" and entry.subzone ~= "")) then
            table.insert(kept, { zone = entry.zone, subzone = entry.subzone })
        end
    end
    return kept
end

-- The categories as an array of { id, name, parentId }, in order, with
-- distinct ids, and names distinct within a parent. A missing or damaged
-- list gets the defaults; a player's empty list stays empty. A bare name
-- (older data) gets a fresh id. A subcategory whose parent is gone, or is
-- itself a subcategory, moves up to the top level (dropped if a top-level
-- category already has its name).
local function repairCategories(categories)
    if type(categories) ~= "table" then
        return defaultCategories()
    end
    -- pairs, not ipairs: a damaged array may have holes.
    local indexes = {}
    local key
    for key in pairs(categories) do
        if isWholeNumber(key) and key >= 1 then
            table.insert(indexes, key)
        end
    end
    table.sort(indexes)
    local repaired, seenIds, seenNames, bare = {}, {}, {}, {}
    local function nameKey(parentId, name)
        return (parentId or "") .. "\0" .. name
    end
    local index
    for index = 1, #indexes do
        local category = categories[indexes[index]]
        if type(category) == "string" then
            category = { name = category }
        end
        if type(category) == "table" and (type(category.parentId) ~= "string" or category.parentId == "") then
            category.parentId = nil
        end
        if type(category) == "table" and type(category.name) == "string" and category.name ~= ""
            and not seenNames[nameKey(category.parentId, category.name)]
        then
            if type(category.id) ~= "string" or category.id == "" or seenIds[category.id] then
                category.id = nil
                table.insert(bare, category)
            else
                seenIds[category.id] = category
            end
            seenNames[nameKey(category.parentId, category.name)] = true
            table.insert(repaired, category)
        end
    end
    for index = 1, #bare do
        bare[index].id = Persistence.NewCategoryId(repaired)
    end
    -- Parents: one level deep, and only categories that are still here.
    local orphans = {}
    for index = 1, #repaired do
        local category = repaired[index]
        if category.parentId ~= nil then
            local parent = seenIds[category.parentId]
            if parent == nil or parent == category or parent.parentId ~= nil then
                orphans[category] = true
            end
        end
    end
    local kept = {}
    for index = 1, #repaired do
        local category = repaired[index]
        if orphans[category] then
            category.parentId = nil
            if not seenNames[nameKey(nil, category.name)] then
                seenNames[nameKey(nil, category.name)] = true
                table.insert(kept, category)
            end
        else
            table.insert(kept, category)
        end
    end
    return kept
end

-- Repairs every known field in place. Returns the database to use: the same
-- table, or a fresh one when the root itself wasn't a table.
function Persistence.Repair(database)
    if type(database) ~= "table" then
        return Persistence.NewDatabase()
    end
    database.settings = tableOr(database.settings, {})
    database.lists = repairLists(database.lists)
    database.universalList = Persistence.RepairItems(database.universalList)
    database.characters = repairCharacters(database.characters, database.lists)
    database.exclusions = repairExclusions(database.exclusions)
    database.categories = repairCategories(database.categories)
    -- Lists in a category repair dropped go to Uncategorized, so a new
    -- category can't inherit them by reusing the id.
    local kept = {}
    local categoryIndex
    for categoryIndex = 1, #database.categories do
        kept[database.categories[categoryIndex].id] = true
    end
    local listId, list
    for listId, list in pairs(database.lists) do
        if list.categoryId ~= nil and not kept[list.categoryId] then
            list.categoryId = nil
        end
    end
    -- The starter kit's account state: applied, and its lists by starter key.
    if type(database.starterKit) ~= "table" then
        database.starterKit = nil
    elseif type(database.starterKit.lists) ~= "table" then
        database.starterKit.lists = {}
    end
    -- The moving-out quotes' shuffled order (QuoteDeck), account-wide.
    database.quoteDeck = tableOr(database.quoteDeck, {})
    return database
end

-- Applies `migrations[n]` for every version after the data's, up to
-- `target`, in order, stamping the version after each one. Data without a
-- usable version is taken to be version 1, the first shape. Returns true, or
-- false and why the data must be left alone.
function Persistence.Migrate(database, migrations, target)
    local version = database.schemaVersion
    if not isWholeNumber(version) or version < 1 then
        version = 1
    end
    if version > target then
        return false, "saved data is from a newer version of EDC; it was left unchanged"
    end

    local nextVersion
    for nextVersion = version + 1, target do
        local migration = migrations[nextVersion]
        if migration ~= nil then
            local ok, failure = pcall(migration, database)
            if not ok then
                return false, "saved data could not be upgraded to version " .. nextVersion ..
                    " (" .. tostring(failure) .. ")"
            end
        end
        version = nextVersion
        database.schemaVersion = version
    end
    database.schemaVersion = version
    return true
end

-- Version 2: categories get ids, and lists point at them by id instead of
-- by name, so a category can be renamed without touching its lists.
Persistence.MIGRATIONS[2] = function(database)
    local categories = database.categories
    if type(categories) ~= "table" then
        return
    end
    local converted, idByName = {}, {}
    local index
    for index = 1, #categories do
        local name = categories[index]
        if type(name) == "string" and name ~= "" and idByName[name] == nil then
            local category = { id = Persistence.CATEGORY_ID_PREFIX .. (#converted + 1), name = name }
            idByName[name] = category.id
            table.insert(converted, category)
        elseif type(name) == "table" then
            table.insert(converted, name)
        end
    end
    database.categories = converted
    if type(database.lists) == "table" then
        local _, list
        for _, list in pairs(database.lists) do
            if type(list) == "table" then
                if type(list.category) == "string" then
                    list.categoryId = idByName[list.category]
                end
                list.category = nil
            end
        end
    end
end

-- Version 3: the Base kit splits in two. Each character's base list becomes
-- their character list, unchanged, and an account-wide Universal list is
-- added (empty). The lists each character had switched on become their
-- Custom profile, selected, so nothing changes. Safe to run again: a
-- character list or profiles already there are kept.
Persistence.MIGRATIONS[3] = function(database)
    if type(database.characters) == "table" then
        local _, character
        for _, character in pairs(database.characters) do
            if type(character) == "table" then
                if character.characterList == nil then
                    character.characterList = character.baseList
                end
                character.baseList = nil
                if type(character.profiles) ~= "table" then
                    local active = {}
                    local id, on
                    for id, on in pairs(type(character.activeLists) == "table" and character.activeLists or {}) do
                        if on == true then
                            active[id] = true
                        end
                    end
                    character.profiles = { addon.Profiles.NewCustom(active) }
                    character.selectedProfile = addon.Profiles.CUSTOM_ID
                end
                character.activeLists = nil
            end
        end
    end
    if type(database.universalList) ~= "table" then
        database.universalList = {}
    end
end

-- Version 4: sources and dispositions move off list rows into per-character
-- tables (CharacterRoutes). Every character gets the routes of the rows on
-- the lists it uses (Universal, its own list and every list it links), with
-- CharacterRoutes.FromLists' conflict rules; routes on lists nobody uses are
-- dropped. Then every row loses its route fields. Safe to run again: a
-- choice already in a character's table is never overwritten.
Persistence.MIGRATIONS[4] = function(database)
    local CharacterRoutes = addon.CharacterRoutes
    local copied = CharacterRoutes.FromLists(database)
    local key, tables
    for key, tables in pairs(copied) do
        local record = database.characters[key]
        local field
        for _, field in ipairs({ "sources", "actions" }) do
            if type(record[field]) ~= "table" then
                record[field] = {}
            end
            local itemID, choice
            for itemID, choice in pairs(tables[field]) do
                if record[field][itemID] == nil then
                    record[field][itemID] = choice
                end
            end
        end
    end
    local function strip(items)
        if type(items) ~= "table" then
            return
        end
        local _, entry
        for _, entry in pairs(items) do
            CharacterRoutes.StripRow(entry)
        end
    end
    strip(database.universalList)
    if type(database.lists) == "table" then
        local _, list
        for _, list in pairs(database.lists) do
            if type(list) == "table" then
                strip(list.items)
            end
        end
    end
    if type(database.characters) == "table" then
        local _, record
        for _, record in pairs(database.characters) do
            if type(record) == "table" then
                strip(record.characterList)
                if type(record.recipes) ~= "table" then
                    record.recipes = {}
                end
            end
        end
    end
end

-- Version 5: a Craft disposition may carry a recipe ID (`recipe`), saved
-- per character beside it. Existing Craft choices stay label-only (no
-- recipe); a recipe on any other kind, or one that is not a whole positive
-- number, is dropped. Safe to run again.
Persistence.MIGRATIONS[5] = function(database)
    if type(database.characters) ~= "table" then
        return
    end
    local _, record
    for _, record in pairs(database.characters) do
        if type(record) == "table" then
            if type(record.actions) ~= "table" then
                record.actions = {}
            end
            local _, action
            for _, action in pairs(record.actions) do
                if type(action) == "table" and action.recipe ~= nil then
                    local recipe = action.recipe
                    if action.kind ~= "craft" or not isWholeNumber(recipe) or recipe <= 0 then
                        action.recipe = nil
                    end
                end
            end
        end
    end
end

local Store = {}
Store.__index = Store

-- client: GetAccountDatabase() and SetAccountDatabase(database) -> true.
function Persistence.Create(client)
    return setmetatable({ client = client }, Store)
end

-- True when the saved data is ready, or false and a reason to tell the
-- player.
function Store:Initialize()
    local stored = self.client:GetAccountDatabase()
    local database = stored

    if type(database) == "table" then
        local migrated, reason = Persistence.Migrate(database, Persistence.MIGRATIONS, Persistence.SCHEMA_VERSION)
        if not migrated then
            return false, reason
        end
    end

    database = Persistence.Repair(database)
    if database ~= stored and self.client:SetAccountDatabase(database) ~= true then
        return false, "new saved data could not be stored"
    end

    self.database = database
    return true
end

-- The live saved data, or nil before Initialize succeeds.
function Store:GetDatabase()
    return self.database
end

-- Creates or updates this character's record on login. Returns it, and
-- whether it was just made (a brand-new character).
-- Moves character `oldKey`'s record to `newKey` (a Forever character first
-- seen by first name, now keyed by full name), and points every
-- character's Craft and Mail choices that name `oldKey` at `newKey` (the
-- moved record carries its own sources and actions with it). Does
-- nothing when there's no record at `oldKey`, or one at `newKey` already.
-- Returns whether it moved.
function Store:RekeyCharacter(oldKey, newKey)
    local characters = self.database.characters
    if oldKey == nil or newKey == nil or oldKey == newKey or characters[oldKey] == nil
        or characters[newKey] ~= nil
    then
        return false
    end
    characters[newKey] = characters[oldKey]
    characters[oldKey] = nil
    local _, character
    for _, character in pairs(characters) do
        addon.CharacterRoutes.Rekey(character, oldKey, newKey)
        addon.SupplyRequests.Rekey(character, oldKey, newKey)
    end
    return true
end

-- fullName (optional): the full "First Last" name the mailbox needs on
-- Forever, where displayName (and so the key) is the first name only.
function Store:RecordCharacter(key, displayName, class, now, fullName)
    local characters = self.database.characters
    local character = characters[key]
    local isNew = character == nil
    if isNew then
        character = Persistence.NewCharacter(displayName, class)
        characters[key] = character
    end
    character.displayName = displayName
    if type(fullName) == "string" and fullName ~= "" then
        character.fullName = fullName
    end
    if type(class) == "string" then
        character.class = class
    end
    character.lastSeen = now
    return character, isNew
end
