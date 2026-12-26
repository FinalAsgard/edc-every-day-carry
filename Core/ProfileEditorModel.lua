local _, addon = ...

-- What the Mission Profile editor shows, worked out from the lists the
-- viewed profile uses. Two sections, On Hand (the Carry entries) and Leave
-- Behind (the Limit entries); under each, a group per list, in the order
-- the lists are given (the always-on Universal and character lists first).
-- A list with entries of both kinds is in both sections; a list with none
-- of a kind still has its group in that section, empty, so there is
-- somewhere to drop. Pure: no game API.
local ProfileEditorModel = {
    SECTIONS = {
        { key = "onHand", title = "On Hand", mode = "carry" },
        { key = "leaveBehind", title = "Leave Behind", mode = "limit" },
    },
}
addon.ProfileEditorModel = ProfileEditorModel

local function modeOf(entry)
    return entry.mode == "limit" and "limit" or "carry"
end

-- The small line under a list's heading naming who an edit also reaches:
-- "List shared with Alfred, Stormblessed · Also in Raid, Gathering". `sharedWith`
-- is the other characters that link the list, `alsoIn` this character's
-- other profiles that use it (arrays of names). Nil when both are empty.
function ProfileEditorModel.SharedLine(sharedWith, alsoIn)
    local parts = {}
    if type(sharedWith) == "table" and #sharedWith > 0 then
        table.insert(parts, "List shared with " .. table.concat(sharedWith, ", "))
    end
    if type(alsoIn) == "table" and #alsoIn > 0 then
        table.insert(parts, "Also in " .. table.concat(alsoIn, ", "))
    end
    if #parts == 0 then
        return nil
    end
    return table.concat(parts, " · ")
end

-- lists: array of { id, name, entries, fixed, sharedWith, alsoIn }, `fixed` marking Universal
-- and the character list, which always sort first (in the order given).
-- Returns an array of sections: { key, title, mode, count, groups }, each
-- group { id, name, fixed, entries } holding only that section's entries.
function ProfileEditorModel.Build(lists)
    local ordered = {}
    local index
    for index = 1, #lists do
        if lists[index].fixed then
            table.insert(ordered, lists[index])
        end
    end
    for index = 1, #lists do
        if not lists[index].fixed then
            table.insert(ordered, lists[index])
        end
    end
    local sections = {}
    local sectionIndex
    for sectionIndex = 1, #ProfileEditorModel.SECTIONS do
        local def = ProfileEditorModel.SECTIONS[sectionIndex]
        local section = { key = def.key, title = def.title, mode = def.mode, count = 0, groups = {} }
        for index = 1, #ordered do
            local list = ordered[index]
            local group = { id = list.id, name = list.name, fixed = list.fixed == true, entries = {},
                shared = ProfileEditorModel.SharedLine(list.sharedWith, list.alsoIn) }
            local entryIndex
            for entryIndex = 1, #list.entries do
                local entry = list.entries[entryIndex]
                if modeOf(entry) == def.mode then
                    table.insert(group.entries, entry)
                end
            end
            section.count = section.count + #group.entries
            table.insert(section.groups, group)
        end
        table.insert(sections, section)
    end
    return sections
end

-- The entry mode an item dropped under a section becomes: Carry under On
-- Hand, Limit under Leave Behind. Nil for anything else.
function ProfileEditorModel.DropMode(sectionKey)
    local index
    for index = 1, #ProfileEditorModel.SECTIONS do
        if ProfileEditorModel.SECTIONS[index].key == sectionKey then
            return ProfileEditorModel.SECTIONS[index].mode
        end
    end
    return nil
end

-- The section an entry of `mode` is shown under.
function ProfileEditorModel.SectionOf(mode)
    return mode == "limit" and "leaveBehind" or "onHand"
end
