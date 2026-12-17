local _, addon = ...

-- A character's Mission Profiles: named, saved sets of lists. Picking a
-- profile sets which of the character's linked lists are active. Custom is
-- always there (it can't be renamed or deleted): it's the profile for
-- picking lists one by one. Pure Lua, working on one character's saved
-- record:
--   character.profiles         the ordered profiles, { { id, name, lists
--                              (list id -> true) }, ... }
--   character.selectedProfile  the selected profile's id
--   character.linkedLists      the lists the character links (a profile
--                              only counts lists that are still linked)
local Profiles = {
    CUSTOM_ID = "custom",
    CUSTOM_NAME = "Custom",
    ID_PREFIX = "profile",
    MAX_NAME = 24,
}
addon.Profiles = Profiles

local function trim(text)
    return (string.gsub(text, "^%s*(.-)%s*$", "%1"))
end

function Profiles.NewCustom(lists)
    return { id = Profiles.CUSTOM_ID, name = Profiles.CUSTOM_NAME, lists = lists or {} }
end

-- The profiles, in order.
function Profiles.List(character)
    return character.profiles
end

-- The profile with id `id`, and its position, or nil.
function Profiles.Get(character, id)
    local profiles = character.profiles
    local index
    for index = 1, #profiles do
        if profiles[index].id == id then
            return profiles[index], index
        end
    end
    return nil
end

-- The selected profile: Custom when the saved selection is gone.
function Profiles.Selected(character)
    return Profiles.Get(character, character.selectedProfile) or Profiles.Get(character, Profiles.CUSTOM_ID)
end

-- Selects profile `id`. Returns true, or nil and "unknown profile".
function Profiles.Select(character, id)
    if Profiles.Get(character, id) == nil then
        return nil, "unknown profile"
    end
    character.selectedProfile = id
    return true
end

-- Why `name` can't name a profile (renaming `exceptId`), or nil when it
-- can: "empty name", "too long" or "taken" (ignoring case and spaces at
-- the ends).
function Profiles.NameProblem(character, name, exceptId)
    local key = string.lower(trim(name or ""))
    if key == "" then
        return "empty name"
    end
    if string.len(trim(name)) > Profiles.MAX_NAME then
        return "too long"
    end
    local profiles = character.profiles
    local index
    for index = 1, #profiles do
        if profiles[index].id ~= exceptId and string.lower(profiles[index].name) == key then
            return "taken"
        end
    end
    return nil
end

local function newId(character)
    local number = 1
    while Profiles.Get(character, Profiles.ID_PREFIX .. number) ~= nil do
        number = number + 1
    end
    return Profiles.ID_PREFIX .. number
end

-- Adds a profile at the end, with no lists checked. Returns its id, or nil
-- and the name's problem.
function Profiles.Create(character, name)
    local problem = Profiles.NameProblem(character, name)
    if problem ~= nil then
        return nil, problem
    end
    local id = newId(character)
    table.insert(character.profiles, { id = id, name = trim(name), lists = {} })
    return id
end

-- Renames profile `id`. Returns true, or nil and "unknown profile",
-- "custom" (Custom keeps its name) or the name's problem.
function Profiles.Rename(character, id, name)
    local profile = Profiles.Get(character, id)
    if profile == nil then
        return nil, "unknown profile"
    end
    if id == Profiles.CUSTOM_ID then
        return nil, "custom"
    end
    local problem = Profiles.NameProblem(character, name, id)
    if problem ~= nil then
        return nil, problem
    end
    profile.name = trim(name)
    return true
end

-- Deletes profile `id`; deleting the selected one selects Custom. Returns
-- true, or nil and "unknown profile" or "custom" (Custom can't go).
function Profiles.Delete(character, id)
    local profile, index = Profiles.Get(character, id)
    if profile == nil then
        return nil, "unknown profile"
    end
    if id == Profiles.CUSTOM_ID then
        return nil, "custom"
    end
    table.remove(character.profiles, index)
    if character.selectedProfile == id then
        character.selectedProfile = Profiles.CUSTOM_ID
    end
    return true
end

-- Whether profile `profileId` uses linked list `listId`.
function Profiles.IsChecked(character, profileId, listId)
    local profile = Profiles.Get(character, profileId)
    return profile ~= nil and profile.lists[listId] == true and character.linkedLists[listId] == true
end

-- Checks or unchecks linked list `listId` in profile `profileId`. Returns
-- true, or nil and "unknown profile" or "not linked".
function Profiles.SetChecked(character, profileId, listId, on)
    local profile = Profiles.Get(character, profileId)
    if profile == nil then
        return nil, "unknown profile"
    end
    if character.linkedLists[listId] ~= true then
        return nil, "not linked"
    end
    profile.lists[listId] = on and true or nil
    return true
end

-- Checks or unchecks every list in `listIds` (a heading's group) in
-- profile `profileId`; lists the character doesn't link are skipped.
-- Returns true, or nil and "unknown profile".
function Profiles.SetGroupChecked(character, profileId, listIds, on)
    if Profiles.Get(character, profileId) == nil then
        return nil, "unknown profile"
    end
    local index
    for index = 1, #listIds do
        if character.linkedLists[listIds[index]] == true then
            Profiles.SetChecked(character, profileId, listIds[index], on)
        end
    end
    return true
end

-- "on" when every list in `listIds` is checked in profile `profileId`,
-- "mixed" when only some are, "off" when none are (or there are none).
function Profiles.GroupState(character, profileId, listIds)
    local checked = 0
    local index
    for index = 1, #listIds do
        if Profiles.IsChecked(character, profileId, listIds[index]) then
            checked = checked + 1
        end
    end
    if checked == 0 then
        return "off"
    end
    return checked == #listIds and "on" or "mixed"
end

-- The selected profile's checked lists that are still linked, as a set
-- (list id -> true).
function Profiles.ActiveListIds(character)
    local active = {}
    local profile = Profiles.Selected(character)
    if profile == nil then
        return active
    end
    local id
    for id in pairs(profile.lists) do
        if character.linkedLists[id] == true then
            active[id] = true
        end
    end
    return active
end

-- Takes list `listId` out of every profile (when it's unlinked or deleted).
function Profiles.RemoveList(character, listId)
    local profiles = character.profiles
    local index
    for index = 1, #profiles do
        profiles[index].lists[listId] = nil
    end
end

-- The ids of the profiles that check list `listId`.
function Profiles.Using(character, listId)
    local ids = {}
    local profiles = character.profiles
    local index
    for index = 1, #profiles do
        if profiles[index].lists[listId] == true then
            table.insert(ids, profiles[index].id)
        end
    end
    return ids
end
