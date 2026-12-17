local _, addon = ...

-- Gathers what applies to a character right now: the Universal list and the
-- character's own list, always, then the lists its selected Mission Profile checks, by
-- name. Requirement.Build turns those sources into one requirement per
-- item; each source is named, so minSource and maxSource say which list
-- decided. On a tie the earlier source wins: Universal, then the character
-- list, then the modifiers in order. Items the character ignores on a list
-- (Ignores) are left out of that list only.
local ActiveRequirements = {
    BASE = "Base",
    UNIVERSAL = "Universal",
}
addon.ActiveRequirements = ActiveRequirements

-- options:
--   universal      the Universal list's entries (optional)
--   character      the character list's entries
--   characterName  what the character list is called in the sources
--                  (default "Base")
--   library        a Library, or nil for the Base kit only
--   characterKey   this character's key in the library
--   record         this character's saved record, for its ignores
--                  (optional)
-- Returns the sources ({ name, entries, id }) and the active modifier
-- list names, in order.
function ActiveRequirements.Sources(options)
    local characterName = options.characterName
    if type(characterName) ~= "string" or characterName == "" then
        characterName = ActiveRequirements.BASE
    end
    local sources = {
        { name = ActiveRequirements.UNIVERSAL, id = addon.Ignores.UNIVERSAL,
            entries = addon.Ignores.Filter(options.universal or {}, options.record, addon.Ignores.UNIVERSAL) },
        { name = characterName, id = addon.Ignores.CHARACTER,
            entries = addon.Ignores.Filter(options.character or {}, options.record, addon.Ignores.CHARACTER) },
    }
    local names = {}
    if options.library ~= nil then
        local active = options.library:Active(options.characterKey)
        local index
        for index = 1, #active do
            local entry = active[index]
            table.insert(sources, { name = entry.list.name, id = entry.id,
                entries = addon.Ignores.Filter(entry.list.items, options.record, entry.id) })
            table.insert(names, entry.list.name)
        end
    end
    return sources, names
end

-- The requirements by item ID, and the active modifier list names.
function ActiveRequirements.Build(options)
    local sources, names = ActiveRequirements.Sources(options)
    return addon.Requirement.Build(sources), names
end
