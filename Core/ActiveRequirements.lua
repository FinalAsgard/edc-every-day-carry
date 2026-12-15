local _, addon = ...

-- Gathers what applies to a character right now: the base list, always,
-- then every modifier it has switched on, by name. Requirement.Build turns
-- those sources into one requirement per item; each source is named, so
-- minSource and maxSource say which list decided. On a tie the earlier
-- source wins, so Base decides over a modifier with the same count.
local ActiveRequirements = {
    BASE = "Base",
}
addon.ActiveRequirements = ActiveRequirements

-- base: the base list's entries; library: a Library, or nil for Base only.
-- Returns the sources ({ name, entries, id }) and the active list names,
-- Base first.
function ActiveRequirements.Sources(base, library, characterKey)
    local sources = { { name = ActiveRequirements.BASE, entries = base or {} } }
    local names = { ActiveRequirements.BASE }
    if library ~= nil then
        local active = library:Active(characterKey)
        local index
        for index = 1, #active do
            local entry = active[index]
            table.insert(sources, { name = entry.list.name, entries = entry.list.items, id = entry.id })
            table.insert(names, entry.list.name)
        end
    end
    return sources, names
end

function ActiveRequirements.Build(base, library, characterKey)
    local sources, names = ActiveRequirements.Sources(base, library, characterKey)
    return addon.Requirement.Build(sources), names
end
