local _, addon = ...

-- Builds the stable key each character's data is saved under, and the name
-- it's shown by. Client name rules are passed in, never detected:
--   rules.twoPartNames  true on WoW Forever, where names are "First Last"
--                       and there are no realms
-- Forever keys come from the name alone; Retail keys are "<name>-<realm>",
-- so two characters with the same name on different realms stay apart.
-- Keys are case-folded with whitespace collapsed; realms lose their spaces
-- (the form the game reports realms in elsewhere).
local CharacterKey = {}
addon.CharacterKey = CharacterKey

local function trim(value)
    return (string.gsub(value, "^%s*(.-)%s*$", "%1"))
end

-- Lua's string.lower only folds ASCII. Character names may use accented
-- Latin letters, so also fold UTF-8 "À" (C3 80) through "Þ" (C3 9E), except
-- the multiplication sign (C3 97).
local function fold(value)
    value = string.lower(value)
    return (string.gsub(value, "\195([\128-\158])", function(byte)
        if byte == "\151" then
            return "\195" .. byte
        end
        return "\195" .. string.char(string.byte(byte) + 32)
    end))
end

CharacterKey.Fold = fold

-- Returns the key and the display name, or nil when the name (or, on Retail,
-- the realm) isn't usable yet.
function CharacterKey.Build(rules, name, realm)
    rules = rules or {}
    if type(name) ~= "string" then
        return nil
    end

    name = trim(string.gsub(name, "%s+", " "))
    if rules.twoPartNames == true then
        if name == "" then
            return nil
        end
        return fold(name), name
    end

    -- Retail names are one word; any space is noise.
    name = string.gsub(name, " ", "")
    realm = type(realm) == "string" and string.gsub(realm, "%s+", "") or ""
    if name == "" or realm == "" then
        return nil
    end
    return fold(name) .. "-" .. fold(realm), name .. "-" .. realm
end
