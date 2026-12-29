local _, addon = ...

-- Learns this character's recipes from the profession window and saves them
-- (RecipeBook) in characters[key].recipes. One reader, C_TradeSkillUI, on
-- both clients; found at runtime, never by client name. Checked on Forever
-- with /edc probe tradeskill (2026-12-25):
--   * GetAllRecipeIDs lists only the profession loaded right now, so a scan
--     happens only while the player's own profession window is open and is
--     filed under that profession's id. A scan never covers other professions.
--   * Only recipes with GetRecipeInfo(id).learned are kept.
--   * The yield is the schematic's quantityMin.
--   * Only basic reagent slots (type 1) are kept; every item ID in a slot goes
--     into the reagent's itemIDs (more than one only on Retail's quality ranks).
--   * Requirements (tools carried, places such as Anvil or Forge) come from
--     C_TradeSkillUI.GetRecipeRequirements, whose shape on Forever is not
--     confirmed yet (/edc probe tradeskill dumps it). An entry typed as a
--     tool/totem or as a focus/area is taken as typed; an untyped one is a
--     tool when its name matches an item seen in the bags or bank, else a
--     place. A missing or failing call just means no requirements.
-- A recipe list opened from a link, or a guild's, is ignored. When a call is
-- missing, recipes are unavailable and nothing is ever raised.
local RecipeBook = addon.RecipeBook

local RecipeScanner = {
    EVENTS = { "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
        "TRADE_SKILL_CLOSE", "NEW_RECIPE_LEARNED", "SKILL_LINES_CHANGED" },
    DELAY = 0.3,
    BASIC_REAGENT = 1,
}
addon.RecipeScanner = RecipeScanner

local unpack = unpack or table.unpack

local function call(fn, ...)
    if type(fn) ~= "function" then
        return
    end
    local results = { pcall(fn, ...) }
    if not results[1] then
        return
    end
    return unpack(results, 2, table.maxn(results))
end

local Scanner = {}
Scanner.__index = Scanner

-- options: environment, recipes (the character's saved recipe cache),
-- onChange (function, after each change to the cache), now (function -> seconds)
function RecipeScanner.Create(options)
    return setmetatable({
        environment = options.environment,
        recipes = options.recipes,
        onChange = options.onChange or function() end,
        now = options.now or function()
            return 0
        end,
        seenItems = options.seenItems,
        open = false,
        events = {},
    }, Scanner)
end

function Scanner:Api()
    local api = self.environment.C_TradeSkillUI
    return type(api) == "table" and api or nil
end

-- Whether this client can read recipes at all.
function Scanner:Available()
    local api = self:Api()
    return api ~= nil and type(api.GetAllRecipeIDs) == "function" and type(api.GetRecipeInfo) == "function"
        and type(api.GetRecipeSchematic) == "function"
end

-- The character's professions, { { key, name } ... } (key is the skill line
-- ID when the client gives one, else the name), or nil when they can't be read.
function Scanner:Professions()
    local environment = self.environment
    if type(environment.GetProfessions) ~= "function" or type(environment.GetProfessionInfo) ~= "function" then
        return nil
    end
    local indexes = { call(environment.GetProfessions) }
    local professions = {}
    local slot
    for slot = 1, 5 do
        if indexes[slot] ~= nil then
            local name, _, _, _, _, _, skillLine = call(environment.GetProfessionInfo, indexes[slot])
            if type(name) == "string" and name ~= "" then
                local key = type(skillLine) == "number" and skillLine > 0 and tostring(skillLine) or name
                table.insert(professions, { key = key, name = name })
            end
        end
    end
    return professions
end

local TOOL_TYPES = { tool = true, tools = true, totem = true, totems = true, item = true }
local PLACE_TYPES = { focus = true, spellfocus = true, area = true, place = true, location = true, zone = true,
    spell = true }

local function typeKey(value)
    if type(value) ~= "string" then
        return nil
    end
    return (string.lower(value):gsub("[%s_%-]", ""))
end

-- Item name -> itemID for the items this character has seen in the bags and
-- bank (options.seenItems returns their IDs). Used only by the name-match
-- fallback.
function Scanner:SeenNames()
    local names = {}
    local ids = type(self.seenItems) == "function" and call(self.seenItems) or nil
    if type(ids) ~= "table" then
        return names
    end
    local environment = self.environment
    local index
    for index = 1, #ids do
        local itemID = ids[index]
        local name
        if type(environment.C_Item) == "table" then
            name = call(environment.C_Item.GetItemNameByID, itemID)
        end
        if type(name) ~= "string" then
            name = call(environment.GetItemInfo, itemID)
        end
        if type(name) == "string" and name ~= "" and names[name] == nil then
            names[name] = itemID
        end
    end
    return names
end

-- The raw requirement entries of a recipe, or nil when the call is missing,
-- raises or returns something unusable.
function Scanner:RawRequirements(recipeID)
    local api = self:Api()
    if api == nil then
        return nil
    end
    local raw = call(api.GetRecipeRequirements, recipeID)
    return type(raw) == "table" and raw or nil
end

-- Splits raw requirements into tools ({ name, itemID } ...) and places
-- (names). `names` is SeenNames(). Entries may be tables or bare strings.
function Scanner:Classify(raw, names)
    local tools, places = {}, {}
    local index
    for index = 1, #(raw or {}) do
        local entry = raw[index]
        if type(entry) == "string" then
            entry = { name = entry }
        end
        if type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
            local kind = typeKey(entry.type or entry.requirementType or entry.kind)
            local itemID = type(entry.itemID) == "number" and entry.itemID or names[entry.name]
            if kind ~= nil and TOOL_TYPES[kind] then
                table.insert(tools, { name = entry.name, itemID = itemID })
            elseif kind ~= nil and PLACE_TYPES[kind] then
                table.insert(places, entry.name)
            elseif itemID ~= nil then
                table.insert(tools, { name = entry.name, itemID = itemID })
            else
                table.insert(places, entry.name)
            end
        end
    end
    return tools, places
end

local function openProfession(api)
    local base = call(api.GetBaseProfessionInfo)
    local child = call(api.GetChildProfessionInfo)
    base = type(base) == "table" and base or {}
    child = type(child) == "table" and child or {}
    local id = base.professionID or child.professionID
    if type(id) ~= "number" or id <= 0 then
        return nil
    end
    return tostring(id), base.professionName or child.professionName
end

local function owns(professions, key, name)
    local index
    for index = 1, #professions do
        if professions[index].key == key or (name ~= nil and professions[index].name == name) then
            return true
        end
    end
    return false
end

-- The open window as RecipeBook's scan shape, or nil and why not
-- ("unavailable", "linked", "no profession", "not yours", "no recipes").
function Scanner:Read()
    if not self:Available() then
        return nil, "unavailable"
    end
    local api = self:Api()
    if call(api.IsTradeSkillLinked) or call(api.IsTradeSkillGuild) then
        return nil, "linked"
    end
    local key, name = openProfession(api)
    if key == nil then
        return nil, "no profession"
    end
    local professions = self:Professions()
    if professions ~= nil and not owns(professions, key, name) then
        return nil, "not yours"
    end
    local ids = call(api.GetAllRecipeIDs)
    if type(ids) ~= "table" or #ids == 0 then
        return nil, "no recipes"
    end
    local recipes = {}
    local names = self:SeenNames()
    local index
    for index = 1, #ids do
        local info = call(api.GetRecipeInfo, ids[index])
        if type(info) == "table" and info.learned then
            local schematic = call(api.GetRecipeSchematic, ids[index], false)
            if type(schematic) == "table" and type(schematic.outputItemID) == "number"
                and type(schematic.quantityMin) == "number"
            then
                local reagents = {}
                local slots = type(schematic.reagentSlotSchematics) == "table" and schematic.reagentSlotSchematics or {}
                local slotIndex
                for slotIndex = 1, #slots do
                    local slot = slots[slotIndex]
                    if type(slot) == "table" and slot.reagentType == RecipeScanner.BASIC_REAGENT
                        and type(slot.reagents) == "table"
                    then
                        local itemIDs = {}
                        local reagentIndex
                        for reagentIndex = 1, #slot.reagents do
                            local itemID = type(slot.reagents[reagentIndex]) == "table"
                                and slot.reagents[reagentIndex].itemID
                            if type(itemID) == "number" then
                                table.insert(itemIDs, itemID)
                            end
                        end
                        if #itemIDs > 0 then
                            table.insert(reagents, { itemIDs = itemIDs, count = slot.quantityRequired })
                        end
                    end
                end
                local tools, places = self:Classify(self:RawRequirements(ids[index]), names)
                table.insert(recipes, { itemID = schematic.outputItemID, recipeID = ids[index],
                    minYield = schematic.quantityMin, reagents = reagents, tools = tools, places = places })
            end
        end
    end
    return { key = key, name = name, recipes = recipes }
end

-- Reads the open window and replaces that profession's cache. Returns true
-- when it saved a scan.
function Scanner:Scan()
    local scan = self:Read()
    if scan == nil then
        return false
    end
    RecipeBook.Record(self.recipes, scan, self.now())
    self.onChange()
    return true
end

-- Forgets the cache of a profession the character no longer has. Does
-- nothing when the professions can't be read.
function Scanner:Prune(professions)
    professions = professions or self:Professions()
    if professions == nil then
        return false
    end
    local stale = {}
    local key, profession
    for key, profession in pairs(self.recipes) do
        if not owns(professions, key, type(profession) == "table" and profession.name or nil) then
            table.insert(stale, key)
        end
    end
    local index
    for index = 1, #stale do
        RecipeBook.Forget(self.recipes, stale[index])
    end
    if #stale > 0 then
        self.onChange()
    end
    return #stale > 0
end

-- Whether the player's own profession window is open right now.
function Scanner:IsOpen()
    return self.open == true
end

-- The open window's profession key, or nil when it is closed, linked, a
-- guild's or can't be read.
function Scanner:OpenKey()
    if not self.open or not self:Available() then
        return nil
    end
    local api = self:Api()
    if call(api.IsTradeSkillLinked) or call(api.IsTradeSkillGuild) then
        return nil
    end
    return (openProfession(api))
end

function Scanner:Schedule()
    if self.scheduled then
        return
    end
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        self.scheduled = true
        timer.After(RecipeScanner.DELAY, function()
            self.scheduled = false
            if self.open then
                self:Scan()
            end
        end)
    else
        self:Scan()
    end
end

function Scanner:OnEvent(event)
    self.events[event] = (self.events[event] or 0) + 1
    if event == "TRADE_SKILL_SHOW" then
        self.open = true
        self:Scan()
    elseif event == "TRADE_SKILL_CLOSE" then
        self.open = false
        -- The Craft button hides with the window.
        self.onChange()
    elseif event == "SKILL_LINES_CHANGED" then
        self:Prune()
    elseif event == "NEW_RECIPE_LEARNED" then
        local key
        for key in pairs(self.recipes) do
            RecipeBook.MarkStale(self.recipes, key)
        end
        if self.open then
            self:Schedule()
        end
    elseif self.open then
        self:Schedule()
    end
end

function Scanner:Start()
    -- The login read of the professions never wipes the cache by itself
    -- unless there are some to compare against.
    local professions = self:Professions()
    if professions ~= nil and #professions > 0 then
        self:Prune(professions)
    end
    if type(self.environment.CreateFrame) ~= "function" then
        return
    end
    local frame = self.environment.CreateFrame("Frame")
    local index
    for index = 1, #RecipeScanner.EVENTS do
        pcall(frame.RegisterEvent, frame, RecipeScanner.EVENTS[index])
    end
    frame:SetScript("OnEvent", function(_, event)
        self:OnEvent(event)
    end)
    self.frame = frame
end

-- `/edc probe tradeskill`: what EDC has cached.
function Scanner:ProbeLines()
    local lines = {}
    if not self:Available() then
        table.insert(lines, "EDC recipes: unavailable on this client")
        return lines
    end
    local keys = {}
    local key
    for key in pairs(self.recipes) do
        table.insert(keys, key)
    end
    table.sort(keys)
    local parts = {}
    local index
    for index = 1, #keys do
        local profession = self.recipes[keys[index]]
        local count = 0
        for _ in pairs(profession.recipes or {}) do
            count = count + 1
        end
        table.insert(parts, tostring(profession.name) .. " (id " .. keys[index] .. "): " .. count .. " recipes"
            .. (profession.stale and ", rescan on next open" or "")
            .. (profession.scannedAt and (", scanned at " .. profession.scannedAt) or ""))
    end
    table.insert(lines, "EDC recipe cache: " .. (#parts > 0 and table.concat(parts, "; ")
        or "empty (open each profession window once)"))
    local professions = self:Professions()
    local names = {}
    if professions ~= nil then
        for index = 1, #professions do
            table.insert(names, professions[index].name .. (RecipeBook.Scanned(self.recipes, professions[index].key)
                and "" or " (not scanned)"))
        end
    end
    table.insert(lines, "EDC recipe professions: " .. (#names > 0 and table.concat(names, ", ") or "none found"))
    local seen = {}
    local event, count
    for event, count in pairs(self.events) do
        table.insert(seen, event .. " x" .. count)
    end
    table.sort(seen)
    table.insert(lines, "EDC recipe window: " .. (self.open and "open" or "closed") .. ", events "
        .. (#seen > 0 and table.concat(seen, ", ") or "none yet"))
    return lines
end
