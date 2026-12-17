local _, addon = ...

-- The character's carry check in one place: the Base kit (the Universal
-- list and the character's own list), the modifier
-- lists it links from the library (and which are on), the bag counts the
-- scanner reports, and the summary the Kit check draws. Views listen with
-- OnChange and redraw. Pure Lua: the bag counts and item names come in from
-- the adapters.
local ActiveRequirements = addon.ActiveRequirements
local CarrySummary = addon.CarrySummary
local EditableList = addon.EditableList

local CarryState = {
    BASE = ActiveRequirements.BASE,
}
addon.CarryState = CarryState

local State = {}
State.__index = State

-- options:
--   base          the character's saved character list (an item-entry
--                 array, edited in place so it saves with the character)
--   universal     the account-wide Universal list (an item-entry array,
--                 shared by every character; optional)
--   characterName the character's name: what the character list is called
--                 in the sources (default "Base")
--   nameOf        function(itemID) -> name, for sorting
--   library       the Library (optional: without it, only Base applies)
--   characterKey  this character's key in the library
function CarryState.Create(options)
    local state = setmetatable({
        base = options.base,
        universal = options.universal or {},
        characterName = options.characterName,
        nameOf = options.nameOf,
        library = options.library,
        characterKey = options.characterKey,
        counts = {},
        listeners = {},
        editors = {},
    }, State)
    state.baseList = EditableList.Create(state.base, function()
        state:Changed()
    end)
    state.universalList = EditableList.Create(state.universal, function()
        state:Changed()
    end)
    return state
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

function State:SourceOptions()
    return {
        universal = self.universal,
        character = self.base,
        characterName = self.characterName,
        library = self.library,
        characterKey = self.characterKey,
    }
end

-- Universal, the character list, then each active modifier by name; and
-- the modifiers' names.
function State:Sources()
    return ActiveRequirements.Sources(self:SourceOptions())
end

function State:Requirements()
    return (ActiveRequirements.Build(self:SourceOptions()))
end

function State:Summary()
    local requirements, names = ActiveRequirements.Build(self:SourceOptions())
    return CarrySummary.Build({
        requirements = requirements,
        carried = self.counts,
        nameOf = self.nameOf,
        activeLists = names,
    })
end

-- The character list's editor (EditableList). The base list's own edits
-- below go through it.
function State:BaseList()
    return self.baseList
end

-- The Universal list's editor (EditableList): edits show for every
-- character, since they all share the one list.
function State:UniversalList()
    return self.universalList
end

-- Whether the Base kit (Universal and the character list) has no items.
function State:BaseKitEmpty()
    return #self.base == 0 and #self.universal == 0
end

local EDITS = { "Add", "Remove", "Replace", "Clear", "CanUndo", "Undo", "SetCount", "SetMode", "SetAllowExtras" }
local index
for index = 1, #EDITS do
    local name = EDITS[index]
    State[name] = function(self, ...)
        return self.baseList[name](self.baseList, ...)
    end
end

-- Modifier lists ---------------------------------------------------------

-- This character's lists grouped by category (Library:Groups).
function State:Groups()
    if self.library == nil then
        return {}
    end
    return self.library:Groups(self.characterKey)
end

-- The names of the modifiers switched on, by name.
function State:ActiveNames()
    local _, names = self:Sources()
    return names
end

function State:Categories()
    if self.library == nil then
        return {}
    end
    return self.library:Categories()
end

-- Every category in tree order with its label ("Professions ›
-- Blacksmithing"), for pickers: Library:CategoryTree.
function State:CategoryTree()
    if self.library == nil then
        return {}
    end
    return self.library:CategoryTree()
end

function State:List(id)
    return self.library ~= nil and self.library:Get(id) or nil
end

function State:IsActive(id)
    return self.library ~= nil and self.library:IsActive(self.characterKey, id)
end

-- Creates a list in category `categoryId` (nil: Uncategorized), linked to
-- this character. Returns its id, or nil and why.
function State:CreateList(name, categoryId)
    if self.library == nil then
        return nil, "no library"
    end
    local id, reason = self.library:CreateList(name, self.characterKey, categoryId)
    if id ~= nil then
        self:Changed()
    end
    return id, reason
end

-- Switches one of this character's lists on or off.
function State:SetActive(id, on)
    if self.library == nil then
        return nil, "no library"
    end
    local ok, reason = self.library:SetActive(self.characterKey, id, on)
    if ok then
        self:Changed()
    end
    return ok, reason
end

-- The editor (EditableList) for a linked list, kept per list so its Undo
-- survives switching between lists. Nil when this character doesn't link it.
function State:ListEditor(id)
    if self.library == nil or not self.library:IsLinked(self.characterKey, id) then
        return nil
    end
    local list = self.library:Get(id)
    local editor = self.editors[id]
    if editor == nil or editor.entries ~= list.items then
        editor = EditableList.Create(list.items, function()
            self:Changed()
        end)
        self.editors[id] = editor
    end
    return editor
end

-- Links a library list to this character (Add existing). Linking twice
-- changes nothing.
function State:Link(id)
    if self.library == nil then
        return nil, "no library"
    end
    local wasLinked = self.library:IsLinked(self.characterKey, id)
    local ok, reason = self.library:Link(self.characterKey, id)
    if ok and not wasLinked then
        self:Changed()
    end
    return ok, reason
end

function State:IsLinked(id)
    return self.library ~= nil and self.library:IsLinked(self.characterKey, id)
end

-- Makes a copy of a library list for this character only (not linked to
-- the original). Returns the copy's id, or nil and why.
function State:CopyList(id)
    if self.library == nil then
        return nil, "no library"
    end
    local copyId, reason = self.library:CopyList(id, self.characterKey)
    if copyId ~= nil then
        self:Changed()
    end
    return copyId, reason
end

-- The other characters using list `id`, by name: a shared list's editor
-- names them.
function State:SharedWith(id)
    if self.library == nil then
        return {}
    end
    return self.library:UsedBy(id, self.characterKey)
end

-- Whether other characters use list `id` too.
function State:IsShared(id)
    return #self:SharedWith(id) > 0
end

-- Stop using: this character drops the list; others keep it.
function State:Unlink(id)
    if self.library == nil then
        return nil, "no library"
    end
    local ok, reason = self.library:Unlink(self.characterKey, id)
    if ok then
        self.editors[id] = nil
        self:Changed()
    end
    return ok, reason
end

-- Deletes a list from the library and every character. Returns the names
-- of the characters that used it, or nil and why.
function State:DeleteList(id)
    if self.library == nil then
        return nil, "no library"
    end
    local users, reason = self.library:DeleteList(id)
    if users ~= nil then
        self.editors[id] = nil
        self:Changed()
    end
    return users, reason
end

function State:RenameList(id, name)
    if self.library == nil then
        return nil, "no library"
    end
    local ok, reason = self.library:RenameList(id, name)
    if ok then
        self:Changed()
    end
    return ok, reason
end

function State:SetCategory(id, categoryId)
    if self.library == nil then
        return nil, "no library"
    end
    local ok, reason = self.library:SetCategory(id, categoryId)
    if ok then
        self:Changed()
    end
    return ok, reason
end

-- Every saved character, with `current` marking the one playing now.
function State:Characters()
    if self.library == nil then
        return {}
    end
    local characters = self.library:Characters()
    local index
    for index = 1, #characters do
        characters[index].current = characters[index].key == self.characterKey
    end
    return characters
end

function State:ForgetCharacter(key)
    if self.library == nil then
        return nil, "no library"
    end
    local ok, reason = self.library:ForgetCharacter(key, self.characterKey)
    if ok then
        self:Changed()
    end
    return ok, reason
end

-- Make a copy instead: this character stops using shared list `id` and
-- gets a copy of its own with the same name, items and on/off state. The
-- other characters keep the original. Returns the copy's id, or nil and why.
function State:CopyInstead(id)
    if self.library == nil then
        return nil, "no library"
    end
    if not self.library:IsLinked(self.characterKey, id) then
        return nil, "not linked"
    end
    local active = self.library:IsActive(self.characterKey, id)
    -- Unlink first, so the copy keeps the name rather than "(copy)".
    self.library:Unlink(self.characterKey, id)
    self.editors[id] = nil
    local copyId, reason = self.library:CopyList(id, self.characterKey)
    if copyId == nil then
        self.library:Link(self.characterKey, id)
        self.library:SetActive(self.characterKey, id, active)
        return nil, reason
    end
    self.library:SetActive(self.characterKey, copyId, active)
    self:Changed()
    return copyId
end

local function changedIf(state, ok, reason)
    if ok ~= nil then
        state:Changed()
    end
    return ok, reason
end

function State:AddCategory(name)
    if self.library == nil then
        return nil, "no library"
    end
    return changedIf(self, self.library:AddCategory(name))
end

-- Adds a subcategory under top-level category `parentId`.
function State:AddSubcategory(parentId, name)
    if self.library == nil then
        return nil, "no library"
    end
    return changedIf(self, self.library:AddSubcategory(parentId, name))
end

function State:RenameCategory(id, name)
    if self.library == nil then
        return nil, "no library"
    end
    return changedIf(self, self.library:RenameCategory(id, name))
end

function State:DeleteCategory(id)
    if self.library == nil then
        return nil, "no library"
    end
    return changedIf(self, self.library:DeleteCategory(id))
end

function State:CategoryCount(id)
    if self.library == nil then
        return 0
    end
    return self.library:CategoryCount(id)
end
