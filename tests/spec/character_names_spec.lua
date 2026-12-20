local test = require("tests.test_helper")

-- Forever names are "First Last": the key and display name stay the first
-- name (what UnitName gives), the full name is saved for the mailbox, and
-- characters sharing a first name are shown by their full names.

local function client(environment)
    local addon = test.newAddon("Adapters/Client.lua")
    return addon.Client.Create(environment)
end

local FOREVER = { twoPartNames = true }

test.test("Forever: the full name joins UnitFullName's first name and surname", function()
    local adapter = client({
        UnitFullName = function()
            return "Aria", "Box"
        end,
        GetRealmName = function()
            return ""
        end,
    })
    test.assertEqual("Aria Box", adapter:GetPlayerFullName(FOREVER))
    test.assertEqual(nil, adapter:GetPlayerFullName({ twoPartNames = false }), "Retail has no full name to add")
end)

test.test("Forever: a second value that's the realm, or missing, gives no full name", function()
    local realm = client({
        UnitFullName = function()
            return "Aria", "Camelot"
        end,
        GetRealmName = function()
            return "Camelot"
        end,
    })
    test.assertEqual(nil, realm:GetPlayerFullName(FOREVER))
    local missing = client({
        UnitFullName = function()
            return "Aria"
        end,
    })
    test.assertEqual(nil, missing:GetPlayerFullName(FOREVER))
    local whole = client({
        UnitFullName = function()
            return "Aria Box"
        end,
    })
    test.assertEqual("Aria Box", whole:GetPlayerFullName(FOREVER), "a name that's already whole stays")
end)

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/RouteMenus.lua",
    "Core/Persistence.lua", "Core/Library.lua")

test.test("logging in saves the full name and keeps it when the client can't say", function()
    local saved = { database = nil }
    function saved:GetAccountDatabase()
        return self.database
    end
    function saved:SetAccountDatabase(value)
        self.database = value
        return true
    end
    local store = addon.Persistence.Create(saved)
    test.assertTrue(store:Initialize())
    local character = store:RecordCharacter("aria", "Aria", "MAGE", 1000, "Aria Box")
    test.assertEqual("Aria", character.displayName, "the key's name stays the first name")
    test.assertEqual("Aria Box", character.fullName)
    store:RecordCharacter("aria", "Aria", "MAGE", 2000, nil)
    test.assertEqual("Aria Box", character.fullName)
end)

test.test("mail goes to the full name; the first name shows unless two characters share it", function()
    local data = addon.Persistence.NewDatabase()
    data.characters.aria = addon.Persistence.NewCharacter("Aria", "MAGE")
    data.characters.aria.fullName = "Aria Box"
    data.characters.brin = addon.Persistence.NewCharacter("Brin", "MAGE")
    local library = addon.Library.Create(data)

    test.assertEqual("Aria Box", library:MailName("aria"))
    test.assertEqual("Brin", library:MailName("brin"), "no full name saved yet: the first name")
    test.assertEqual("Aria", library:ShownName("aria"))

    data.characters["aria lark"] = addon.Persistence.NewCharacter("Aria", "PRIEST")
    data.characters["aria lark"].fullName = "Aria Lark"
    test.assertEqual("Aria Box", library:ShownName("aria"))
    test.assertEqual("Aria Lark", library:ShownName("aria lark"))
    local names = {}
    local characters = library:Characters()
    local index
    for index = 1, #characters do
        table.insert(names, characters[index].name)
    end
    test.assertEqual("Aria Box,Aria Lark,Brin", table.concat(names, ","))
end)
