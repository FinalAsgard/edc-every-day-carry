local _, addon = ...

-- The "Source ›" and "Action ›" submenus, shared by the list editor and the
-- Kit check so both offer the same choices. Each returns menu actions in
-- the views' shape: { label, action, checked }, with `submenu` (function ->
-- actions) on a choice that opens another level ("Craft on ›").
local RowRoutes = addon.RowRoutes

local RouteMenus = {
    -- Characters per page of a picker: past it "More ›" opens the next page,
    -- so a long roster never runs off the screen.
    PAGE = 12,
    NO_MATCH = "No recipes match",
}
addon.RouteMenus = RouteMenus

-- A character picker: this character first as "<selfLabel> (me)", then the
-- rest by name; `checkedKey` checked. choose(character) picks one. first:
-- where the page starts (default 1).
function RouteMenus.Characters(characters, selfLabel, checkedKey, choose, first)
    local actions = {}
    first = first or 1
    local last = math.min(#characters, first + RouteMenus.PAGE - 1)
    local index
    for index = first, last do
        local character = characters[index]
        local label = character.current and (selfLabel .. " (me)") or character.name
        table.insert(actions, { label, function()
            choose(character)
        end, character.key == checkedKey })
    end
    if last < #characters then
        table.insert(actions, { "More ›", nil, false, submenu = function()
            return RouteMenus.Characters(characters, selfLabel, checkedKey, choose, last + 1)
        end })
    end
    return actions
end

-- The kind and key of a character's current choice (CharacterRoutes'
-- { kind, character } shape), or nil.
local function choice(current)
    if type(current) ~= "table" then
        return nil
    end
    return current.kind, current.character
end

-- None, Vendor, AH, Gather, "Craft (self)", "Craft on ›" and "From ›" (the
-- other characters), the character's current source (`current`: { kind,
-- character } or nil) checked. characters: RowRoutes.PickerCharacters'
-- list (this character first, flagged `current`). set(kind, key, name)
-- changes this character's source (kind nil clears it).
function RouteMenus.Source(current, characters, set)
    local currentKey
    current, currentKey = choice(current)
    local me
    local others = {}
    local index
    for index = 1, #characters do
        if characters[index].current then
            me = characters[index]
        else
            table.insert(others, characters[index])
        end
    end
    local craftSelf = current == "craft" and me ~= nil and currentKey == me.key
    local actions = {
        { "None", function()
            set(nil)
        end, current == nil },
    }
    for index = 1, #RowRoutes.SOURCES do
        local kind = RowRoutes.SOURCES[index]
        if kind ~= "craft" and kind ~= "from" then
            table.insert(actions, { RowRoutes.SOURCE_NAMES[kind], function()
                set(kind)
            end, current == kind })
        end
    end
    if me ~= nil then
        table.insert(actions, { "Craft (self)", function()
            set("craft", me.key, me.name)
        end, craftSelf })
    end
    if #others > 0 then
        table.insert(actions, { "Craft on ›", nil, current == "craft" and not craftSelf, submenu = function()
            return RouteMenus.Characters(others, "Craft", current == "craft" and currentKey or nil,
                function(character)
                    set("craft", character.key, character.name)
                end)
        end })
    end
    if #others > 0 then
        table.insert(actions, { "From ›", nil, current == "from", submenu = function()
            return RouteMenus.Characters(others, "From", current == "from" and currentKey or nil,
                function(character)
                    set("from", character.key, character.name)
                end)
        end })
    end
    return actions
end

-- Recipes (or any { label = ... } entries) whose label holds `query`,
-- case-insensitive, as plain text (no patterns). A blank query keeps all.
function RouteMenus.Filter(entries, query)
    entries = entries or {}
    query = tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if query == "" then
        return entries
    end
    local kept = {}
    local index
    for index = 1, #entries do
        if tostring(entries[index].label):lower():find(query, 1, true) ~= nil then
            table.insert(kept, entries[index])
        end
    end
    return kept
end

-- A menu's width from its widest label's pixel width: that plus `padding`,
-- never under `min` or over `max`.
function RouteMenus.MenuWidth(widest, padding, min, max)
    local width = (tonumber(widest) or 0) + (padding or 0)
    return math.max(min, math.min(max, math.ceil(width)))
end

-- The Craft submenu: "No recipe", then "Craft into <label>" per recipe, the
-- saved recipe (`currentRecipe`) checked. Past PAGE recipes "More ›" opens
-- the next page, so a long list never runs off the screen. first: where
-- the page starts (default 1; later pages have no "No recipe").
-- The first page also carries `search` for views that can show a search
-- box: { top = actions kept above the list ("No recipe"), entries = every
-- recipe as { label = "Craft into <label>", [1] = label, [2] = action, [3]
-- = checked }, emptyText }. Those views list `entries` filtered by
-- RouteMenus.Filter in a scrollable list instead of paging.
function RouteMenus.CraftRecipes(currentRecipe, recipes, set, first)
    recipes = recipes or {}
    first = first or 1
    local actions = {}
    if first == 1 then
        table.insert(actions, { "No recipe", function()
            set("craft")
        end, currentRecipe == nil })
    end
    local last = math.min(#recipes, first + RouteMenus.PAGE - 1)
    local index
    for index = first, last do
        local recipe = recipes[index]
        table.insert(actions, { "Craft into " .. tostring(recipe.label), function()
            set("craft", nil, nil, recipe.recipeID)
        end, currentRecipe == recipe.recipeID })
    end
    if last < #recipes then
        table.insert(actions, { "More ›", nil, false, submenu = function()
            return RouteMenus.CraftRecipes(currentRecipe, recipes, set, last + 1)
        end })
    end
    if first == 1 then
        local entries = {}
        for index = 1, #recipes do
            local recipe = recipes[index]
            local label = "Craft into " .. tostring(recipe.label)
            table.insert(entries, { label, function()
                set("craft", nil, nil, recipe.recipeID)
            end, currentRecipe == recipe.recipeID, label = label })
        end
        actions.search = { top = { actions[1] }, entries = entries, emptyText = RouteMenus.NO_MATCH }
    end
    return actions
end

-- Bank (also what no action means), "Mail to ›", Vendor, AH, "Craft ›" and
-- Destroy, the character's current disposition (`current`: { kind,
-- character, recipe }, or nil for Bank) checked. "Craft ›" lists "No recipe"
-- (label only) and "Craft into <name>" for each of `recipes` ({ { recipeID,
-- label } ... }, the recipes the character knows for the item; may be nil).
-- set(kind, key, name, recipeID).
function RouteMenus.Action(current, characters, set, recipes)
    local currentRecipe = type(current) == "table" and current.recipe or nil
    local currentKey
    current, currentKey = choice(current)
    current = current or RowRoutes.DEFAULT_ACTION
    local actions = {}
    local index
    for index = 1, #RowRoutes.ACTIONS do
        local kind = RowRoutes.ACTIONS[index]
        if kind == "mail" then
            if #characters > 0 then
                table.insert(actions, { "Mail to ›", nil, current == "mail", submenu = function()
                    return RouteMenus.Characters(characters, "Bank", current == "mail" and currentKey or nil,
                        function(character)
                            set("mail", character.key, character.name)
                        end)
                end })
            end
        elseif kind == "craft" then
            table.insert(actions, { RowRoutes.ACTION_NAMES[kind] .. " ›", nil, current == "craft", submenu = function()
                return RouteMenus.CraftRecipes(current == "craft" and currentRecipe or nil, recipes, set)
            end })
        else
            table.insert(actions, { RowRoutes.ACTION_NAMES[kind], function()
                set(kind)
            end, current == kind })
        end
    end
    return actions
end
