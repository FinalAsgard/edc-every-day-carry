local test = require("tests.test_helper")

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua",
    "Core/RouteMenus.lua", "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Requirement.lua", "Core/Library.lua",
    "Core/ActiveRequirements.lua")
local CharacterRoutes = addon.CharacterRoutes
local Persistence = addon.Persistence
local RowRoutes = addon.RowRoutes

local NAMES = { aria = "Aria", thrall = "Thrall", shaman = "Shaman" }

local function row(itemID, mode, count, fields)
    local entry = { itemID = itemID, mode = mode, count = count, allowExtras = false, anyRank = false }
    local field, value
    for field, value in pairs(fields or {}) do
        entry[field] = value
    end
    return entry
end

local function character(name, characterList, linked, profileLists)
    return {
        displayName = name,
        class = "WARRIOR",
        characterList = characterList or {},
        linkedLists = linked or {},
        profiles = { { id = "custom", name = "Custom", lists = profileLists or {} } },
        selectedProfile = "custom",
        ignores = {},
        bank = {},
        bags = {},
        settings = {},
        lastSeen = 1700000000,
    }
end

-- A realistic v3 save, as PRD #85 left it: routes on list rows.
--   aria    Universal + own list + Consumables (checked) + Junk (linked, unchecked)
--   thrall  Universal + own list + Consumables (checked), crafts the food
--   brin    Universal + own list only
--   Old Raid: a list nobody links
local function v3Save()
    return {
        schemaVersion = 3,
        settings = {},
        categories = { { id = "cat1", name = "Role" } },
        exclusions = {},
        universalList = {
            row(6948, "carry", 1, { source = "vendor", action = "bank" }), -- Hearthstone
            row(2589, "limit", 0, { action = "vendor" }), -- Linen Cloth: sell
        },
        lists = {
            consumables = { name = "Consumables", items = {
                row(4592, "carry", 20, { source = "craft", sourceCharacter = "thrall",
                    sourceCharacterName = "Thrall", action = "mail", actionCharacter = "thrall",
                    actionCharacterName = "Thrall" }), -- Cooked Fish
                row(159, "carry", 10, { source = "vendor" }), -- Refreshing Spring Water
                row(2589, "carry", 5, {}), -- Linen Cloth, no route of its own
            } },
            junk = { name = "junk", items = {
                row(2589, "limit", 0, { action = "destroy" }),
                row(4306, "limit", 0, { action = "ah" }), -- Silk Cloth
            } },
            oldraid = { name = "Old Raid", items = {
                row(13444, "carry", 5, { source = "ah", action = "vendor" }),
            } },
        },
        characters = {
            aria = character("Aria", {
                row(159, "carry", 5, { source = "gather", action = "craft" }),
                row(8079, "carry", 2, { source = "craft", sourceCharacter = "gone",
                    sourceCharacterName = "Gone" }),
                row(8080, "limit", 0, { action = "mail", actionCharacter = "gone", actionCharacterName = "Gone" }),
            }, { consumables = true, junk = true }, { consumables = true }),
            thrall = character("Thrall", {
                row(4306, "carry", 2, { source = "ah" }),
            }, { consumables = true }, { consumables = true }),
            brin = character("Brin", {}),
        },
    }
end

local function migrate(database)
    local migrated, reason = Persistence.Migrate(database, Persistence.MIGRATIONS, Persistence.SCHEMA_VERSION)
    test.assertTrue(migrated, reason)
    return Persistence.Repair(database)
end

local function sourceText(record, itemID)
    local kind, key = CharacterRoutes.Source(record, itemID)
    if kind == nil then
        return "none"
    end
    return key ~= nil and (kind .. ":" .. key) or kind
end

local function actionText(record, itemID)
    local kind, key = CharacterRoutes.Action(record, itemID)
    return key ~= nil and (kind .. ":" .. key) or kind
end

local function eachRow(database, visit)
    local function walk(items)
        local index
        for index = 1, #(items or {}) do
            visit(items[index])
        end
    end
    walk(database.universalList)
    local _, list
    for _, list in pairs(database.lists) do
        walk(list.items)
    end
    local _, record
    for _, record in pairs(database.characters) do
        walk(record.characterList)
    end
end

-- Schema v4 migration ------------------------------------------------------

test.test("v4: a Universal row's source and disposition go to every character", function()
    local database = migrate(v3Save())
    local key
    for _, key in ipairs({ "aria", "thrall", "brin" }) do
        test.assertEqual("vendor", sourceText(database.characters[key], 6948), key .. " Hearthstone source")
        test.assertEqual("bank", actionText(database.characters[key], 6948), key .. " Hearthstone disposition")
        test.assertEqual("bank", database.characters[key].actions[6948].kind, "an explicit Bank is written")
    end
    test.assertEqual("vendor", actionText(database.characters.brin, 2589), "Brin sells Linen from Universal")
end)

test.test("v4: a character-list row's routes go to its owner only", function()
    local database = migrate(v3Save())
    test.assertEqual("ah", sourceText(database.characters.thrall, 4306))
    test.assertEqual("none", sourceText(database.characters.aria, 4306), "Aria's Silk comes from Junk only")
    test.assertEqual("none", sourceText(database.characters.brin, 4306))
end)

test.test("v4: a linked list's routes go to each linking character, checked or not", function()
    local database = migrate(v3Save())
    test.assertEqual("craft:thrall", sourceText(database.characters.aria, 4592))
    test.assertEqual("craft:thrall", sourceText(database.characters.thrall, 4592))
    test.assertEqual("none", sourceText(database.characters.brin, 4592), "Brin doesn't link Consumables")
    test.assertEqual("ah", actionText(database.characters.aria, 4306), "Junk is linked but unchecked")
    test.assertEqual("bank", actionText(database.characters.thrall, 4306), "Thrall doesn't link Junk")
end)

test.test("v4: a source conflict goes to the highest Carry, as the Kit check showed", function()
    local database = migrate(v3Save())
    -- Spring Water: Consumables Carry 10 Vendor beats Aria's list Carry 5 Gather.
    test.assertEqual("vendor", sourceText(database.characters.aria, 159))
    local before = addon.Requirement.Build(addon.ActiveRequirements.Sources({
        universal = v3Save().universalList, character = v3Save().characters.aria.characterList,
        library = addon.Library.Create(v3Save()), characterKey = "aria" }))
    test.assertEqual("vendor", before[159].minEntry.source, "the Kit check's source before the update")
end)

test.test("v4: a source tie goes to the earlier list: Universal, own list, then linked by name", function()
    local database = v3Save()
    table.insert(database.universalList, row(1, "carry", 3, { source = "gather" }))
    table.insert(database.characters.aria.characterList, row(1, "carry", 3, { source = "ah" }))
    table.insert(database.characters.aria.characterList, row(2, "carry", 3, { source = "ah" }))
    table.insert(database.lists.junk.items, row(3, "carry", 3, { source = "gather" }))
    table.insert(database.lists.consumables.items, row(3, "carry", 3, { source = "vendor" }))
    table.insert(database.lists.consumables.items, row(2, "carry", 3, { source = "vendor" }))
    migrate(database)
    test.assertEqual("gather", sourceText(database.characters.aria, 1), "Universal first")
    test.assertEqual("ah", sourceText(database.characters.aria, 2), "own list before linked")
    test.assertEqual("vendor", sourceText(database.characters.aria, 3), "Consumables before junk, ignoring case")
end)

test.test("v4: a disposition conflict goes to the row that decides the maximum", function()
    local database = v3Save()
    -- Linen for Aria: Universal Limit 0 Sell, Junk Limit 0 Destroy, Consumables Carry 5 (no disposition).
    migrate(database)
    test.assertEqual("vendor", actionText(database.characters.aria, 2589), "a tie goes to Universal")

    database = v3Save()
    table.insert(database.characters.aria.characterList, row(2589, "limit", 3, { action = "craft" }))
    migrate(database)
    test.assertEqual("craft", actionText(database.characters.aria, 2589), "the highest count wins")

    database = v3Save()
    table.insert(database.characters.aria.characterList, row(2589, "limit", 3, { action = "craft" }))
    table.insert(database.lists.junk.items, row(2589, "carry", 3, { action = "ah" }))
    database.lists.junk.items[1] = row(5, "limit", 0, {})
    migrate(database)
    test.assertEqual("ah", actionText(database.characters.aria, 2589), "a Carry beats a Limit at the same count")

    database = v3Save()
    table.insert(database.characters.aria.characterList, row(2589, "limit", 30, { action = "craft" }))
    table.insert(database.lists.junk.items, row(2589, "carry", 1, { allowExtras = true, action = "mail",
        actionCharacter = "brin", actionCharacterName = "Brin" }))
    migrate(database)
    test.assertEqual("mail:brin", actionText(database.characters.aria, 2589), "a Carry with extras beats any count")
end)

test.test("v4: the disposition matches what the Kit check showed before, for the picked profile", function()
    local save = v3Save()
    save.characters.aria.linkedLists.junk = nil
    local before = addon.Requirement.Build(addon.ActiveRequirements.Sources({
        universal = save.universalList, character = save.characters.aria.characterList,
        library = addon.Library.Create(save), characterKey = "aria" }))
    local fish = before[4592].maxEntry.action .. ":" .. before[4592].maxEntry.actionCharacter
    local hearth = before[6948].maxEntry.action
    local crafter = before[4592].minEntry.sourceCharacter
    migrate(save)
    test.assertEqual(fish, actionText(save.characters.aria, 4592))
    test.assertEqual(hearth, actionText(save.characters.aria, 6948))
    test.assertEqual("thrall", crafter)
    test.assertEqual("craft:thrall", sourceText(save.characters.aria, 4592))
end)

test.test("v4: a row with no route never hides another row's", function()
    local database = migrate(v3Save())
    -- Consumables' Linen row (Carry 5, nothing set) decides Thrall's max but sets nothing.
    test.assertEqual("vendor", actionText(database.characters.thrall, 2589))
    test.assertEqual("none", sourceText(database.characters.thrall, 2589))
end)

test.test("v4: Craft on <self> becomes Craft (self); Mail to <self> still acts as Bank", function()
    local database = migrate(v3Save())
    local thrall = database.characters.thrall
    test.assertEqual("craft:thrall", sourceText(thrall, 4592))
    local routes = CharacterRoutes.Resolve(thrall, 4592, "thrall", NAMES)
    test.assertEqual("craft", routes.source, "Craft (self) on the crafter")
    test.assertEqual("bank", routes.action, "Mail to Thrall acts as Bank on Thrall")
    local onAria = CharacterRoutes.Resolve(database.characters.aria, 4592, "aria", NAMES)
    test.assertEqual("craftedOn", onAria.source)
    test.assertEqual("mail", onAria.action)
end)

test.test("v4: a forgotten character keeps its name and acts as no source or Bank", function()
    local database = migrate(v3Save())
    local aria = database.characters.aria
    test.assertEqual("craft:gone", sourceText(aria, 8079))
    test.assertEqual("Gone", aria.sources[8079].characterName)
    test.assertEqual("mail:gone", actionText(aria, 8080))
    local routes = CharacterRoutes.Resolve(aria, 8079, "aria", NAMES)
    test.assertEqual(nil, routes.source)
    test.assertTrue(routes.sourceForgotten)
    test.assertEqual("Gone", routes.sourceName)
    local mail = CharacterRoutes.Resolve(aria, 8080, "aria", NAMES)
    test.assertEqual("bank", mail.action)
    test.assertTrue(mail.actionForgotten)
end)

test.test("v4: routes on lists nobody uses are dropped", function()
    local database = migrate(v3Save())
    local _, record
    for _, record in pairs(database.characters) do
        test.assertEqual(nil, record.sources[13444])
        test.assertEqual(nil, record.actions[13444])
    end
    test.assertEqual(1, #database.lists.oldraid.items, "the list and its rows stay")
end)

test.test("v4: every route field is gone from every row afterwards", function()
    local database = migrate(v3Save())
    local rows = 0
    eachRow(database, function(entry)
        rows = rows + 1
        local index
        for index = 1, #CharacterRoutes.ROW_FIELDS do
            test.assertEqual(nil, entry[CharacterRoutes.ROW_FIELDS[index]], CharacterRoutes.ROW_FIELDS[index])
        end
    end)
    test.assertEqual(12, rows, "no row was lost")
    test.assertEqual(5, database.schemaVersion)
end)

test.test("v4: no source or disposition disappears for any character using the list", function()
    local save = v3Save()
    -- Every route each character could see on a row it uses, before.
    local expected = {}
    local key
    for key in pairs(save.characters) do
        local lists = CharacterRoutes.ListsFor(save, key)
        local sources, actions = {}, {}
        local listIndex
        for listIndex = 1, #lists do
            local rowIndex
            for rowIndex = 1, #lists[listIndex] do
                local entry = lists[listIndex][rowIndex]
                if entry.source ~= nil and entry.mode ~= "limit" then
                    sources[entry.itemID] = true
                end
                if entry.action ~= nil then
                    actions[entry.itemID] = true
                end
            end
        end
        expected[key] = { sources = sources, actions = actions }
    end
    migrate(save)
    local checked = 0
    for key, want in pairs(expected) do
        local record = save.characters[key]
        local itemID
        for itemID in pairs(want.sources) do
            test.assertTrue(CharacterRoutes.Source(record, itemID) ~= nil, key .. " lost the source of " .. itemID)
            checked = checked + 1
        end
        for itemID in pairs(want.actions) do
            test.assertTrue(record.actions[itemID] ~= nil, key .. " lost the disposition of " .. itemID)
            checked = checked + 1
        end
    end
    test.assertEqual(20, checked)
end)

test.test("v4: running the migration twice changes nothing", function()
    local database = migrate(v3Save())
    local aria = database.characters.aria
    CharacterRoutes.SetSource(aria, 159, "ah")
    local before = sourceText(aria, 159) .. "/" .. sourceText(aria, 4592) .. "/" .. actionText(aria, 2589)

    Persistence.MIGRATIONS[4](database)
    Persistence.Repair(database)

    test.assertEqual(before, sourceText(aria, 159) .. "/" .. sourceText(aria, 4592) .. "/" .. actionText(aria, 2589))
    test.assertEqual("ah", sourceText(aria, 159), "a choice made after the update stays")
end)

test.test("v4: a second run with route fields still on rows never overwrites a choice", function()
    local database = v3Save()
    database.characters.aria.sources = { [159] = { kind = "ah" } }
    Persistence.MIGRATIONS[4](database)
    test.assertEqual("ah", sourceText(database.characters.aria, 159))
end)

test.test("v4: a save with no routes at all gives every character empty tables", function()
    local database = v3Save()
    eachRow(database, CharacterRoutes.StripRow)
    migrate(database)
    local _, record
    for _, record in pairs(database.characters) do
        test.assertEqual(nil, next(record.sources))
        test.assertEqual(nil, next(record.actions))
    end
end)

test.test("v4: a damaged save migrates without raising", function()
    local database = { schemaVersion = 3, lists = "broken", universalList = { "junk", row(1, "carry", 1,
        { source = "vendor" }) }, characters = { aria = { displayName = "Aria", linkedLists = "x",
        characterList = 5 }, [7] = "bad" } }
    migrate(database)
    test.assertEqual("vendor", sourceText(database.characters.aria, 1))
end)

test.test("v4: a row after a hole in a damaged list keeps its routes", function()
    local database = v3Save()
    database.characters.brin.characterList = { [1] = row(1, "carry", 1, { source = "vendor" }),
        [3] = row(2, "carry", 1, { source = "ah", action = "vendor" }) }
    migrate(database)
    test.assertEqual("vendor", sourceText(database.characters.brin, 1))
    test.assertEqual("ah", sourceText(database.characters.brin, 2), "the row after the hole")
    test.assertEqual("vendor", actionText(database.characters.brin, 2))
end)

test.test("v4: a fresh install's characters start with empty tables", function()
    local record = Persistence.NewCharacter("Aria", "MAGE")
    test.assertEqual("table", type(record.sources))
    test.assertEqual("table", type(record.actions))
end)

-- Get, Set, Resolve ----------------------------------------------------------

test.test("no entry: no source and Bank", function()
    local record = {}
    test.assertEqual(nil, CharacterRoutes.Source(record, 100))
    test.assertEqual("bank", CharacterRoutes.Action(record, 100))
    local routes = CharacterRoutes.Resolve(record, 100, "aria", NAMES)
    test.assertEqual(nil, routes.source)
    test.assertEqual("bank", routes.action)
end)

test.test("sources set and clear; Craft needs a character", function()
    local record = {}
    test.assertTrue(CharacterRoutes.SetSource(record, 100, "vendor"))
    test.assertEqual("vendor", CharacterRoutes.Source(record, 100))
    test.assertEqual("no character", select(2, CharacterRoutes.SetSource(record, 100, "craft")))
    test.assertEqual("invalid source", select(2, CharacterRoutes.SetSource(record, 100, "mail")))
    test.assertEqual("invalid item", select(2, CharacterRoutes.SetSource(record, 0, "vendor")))
    test.assertEqual("vendor", CharacterRoutes.Source(record, 100), "a refused change keeps the old source")

    test.assertTrue(CharacterRoutes.SetSource(record, 100, "craft", "thrall", "Thrall"))
    local kind, key, name = CharacterRoutes.Source(record, 100)
    test.assertEqual("craft", kind)
    test.assertEqual("thrall", key)
    test.assertEqual("Thrall", name)

    test.assertTrue(CharacterRoutes.SetSource(record, 100, "gather"))
    test.assertEqual(nil, record.sources[100].character, "only Craft keeps a character")
    test.assertTrue(CharacterRoutes.SetSource(record, 100, nil))
    test.assertEqual(nil, CharacterRoutes.Source(record, 100))
end)

test.test("dispositions set and clear; Mail needs a character", function()
    local record = {}
    test.assertEqual("no character", select(2, CharacterRoutes.SetAction(record, 100, "mail")))
    test.assertEqual("invalid action", select(2, CharacterRoutes.SetAction(record, 100, "gather")))
    test.assertTrue(CharacterRoutes.SetAction(record, 100, "mail", "shaman", "Shaman"))
    local kind, key = CharacterRoutes.Action(record, 100)
    test.assertEqual("mail", kind)
    test.assertEqual("shaman", key)
    test.assertTrue(CharacterRoutes.SetAction(record, 100, "destroy"))
    test.assertEqual("destroy", CharacterRoutes.Action(record, 100))
    test.assertTrue(CharacterRoutes.SetAction(record, 100, nil))
    test.assertEqual("bank", CharacterRoutes.Action(record, 100))
end)

test.test("two characters sharing a list keep their own choices", function()
    local aria, thrall = {}, {}
    CharacterRoutes.SetSource(aria, 100, "vendor")
    CharacterRoutes.SetSource(thrall, 100, "craft", "thrall", "Thrall")
    CharacterRoutes.SetAction(aria, 200, "vendor")
    test.assertEqual("vendor", CharacterRoutes.Resolve(aria, 100, "aria", NAMES).source)
    test.assertEqual("craft", CharacterRoutes.Resolve(thrall, 100, "thrall", NAMES).source)
    test.assertEqual("bank", CharacterRoutes.Resolve(thrall, 200, "thrall", NAMES).action)
end)

test.test("characters are shown by their current name, looked up by key", function()
    local record = {}
    CharacterRoutes.SetSource(record, 100, "craft", "thrall", "Old Name")
    test.assertEqual("Thrall", CharacterRoutes.Resolve(record, 100, "aria", NAMES).sourceName)
    test.assertEqual("Source: Craft on Thrall", RowRoutes.Tag(CharacterRoutes.Resolve(record, 100, "aria", NAMES)))
end)

-- Repair and rekey -------------------------------------------------------------

test.test("repair keeps well-formed choices and drops the rest", function()
    local record = {
        sources = { [1] = { kind = "vendor" }, [2] = { kind = "craft" }, [3] = { kind = "teleport" },
            [4] = { kind = "craft", character = "thrall", characterName = 5, extra = true }, [0] = { kind = "ah" },
            [1.5] = { kind = "ah" }, bad = { kind = "ah" }, [6] = "vendor",
            [7] = { kind = "gather", character = "thrall" } },
        actions = { [1] = { kind = "mail" }, [2] = { kind = "mail", character = "aria", characterName = "Aria" },
            [3] = { kind = "bank" }, [4] = { kind = "steal" } },
    }
    CharacterRoutes.Repair(record)
    test.assertEqual("vendor", sourceText(record, 1))
    test.assertEqual(nil, record.sources[2], "Craft without a character")
    test.assertEqual(nil, record.sources[3])
    test.assertEqual("craft:thrall", sourceText(record, 4))
    test.assertEqual(nil, record.sources[4].characterName, "a name that isn't text goes")
    test.assertEqual(nil, record.sources[0])
    test.assertEqual(nil, record.sources[1.5])
    test.assertEqual(nil, record.sources.bad)
    test.assertEqual(nil, record.sources[6])
    test.assertEqual(nil, record.sources[7].character, "only Craft keeps a character")
    test.assertEqual(nil, record.actions[1], "Mail without a character")
    test.assertEqual("mail:aria", actionText(record, 2))
    test.assertEqual("bank", record.actions[3].kind)
    test.assertEqual(nil, record.actions[4])

    local empty = CharacterRoutes.Repair({ sources = "broken" })
    test.assertEqual("table", type(empty.sources))
    test.assertEqual("table", type(empty.actions))
end)

test.test("Persistence repair drops route fields left on rows and repairs the character tables", function()
    local database = Persistence.NewDatabase()
    database.universalList = { row(1, "carry", 1, { source = "vendor", action = "bank" }) }
    database.characters = { aria = character("Aria") }
    database.characters.aria.sources = { [5] = { kind = "nope" }, [6] = { kind = "ah" } }
    Persistence.Repair(database)
    test.assertEqual(nil, database.universalList[1].source)
    test.assertEqual(nil, database.universalList[1].action)
    test.assertEqual(nil, database.characters.aria.sources[5])
    test.assertEqual("ah", sourceText(database.characters.aria, 6))
end)

test.test("rekey moves Craft and Mail keys and leaves other characters alone", function()
    local record = {}
    CharacterRoutes.SetSource(record, 1, "craft", "aria", "Aria")
    CharacterRoutes.SetAction(record, 2, "mail", "aria", "Aria")
    CharacterRoutes.SetAction(record, 3, "mail", "brin", "Brin")
    CharacterRoutes.Rekey(record, "aria", "aria box")
    test.assertEqual("craft:aria box", sourceText(record, 1))
    test.assertEqual("mail:aria box", actionText(record, 2))
    test.assertEqual("mail:brin", actionText(record, 3))
    CharacterRoutes.Rekey({}, "aria", "x")
end)

test.test("From: needs another character, never the record's own", function()
    local record = {}
    test.assertEqual("no character", select(2, CharacterRoutes.SetSource(record, 100, "from")))
    test.assertEqual("own character", select(2, CharacterRoutes.SetSource(record, 100, "from", "aria", "Aria", "aria")))
    test.assertEqual(nil, CharacterRoutes.Source(record, 100))
    test.assertTrue(CharacterRoutes.SetSource(record, 100, "from", "banker", "Banker", "aria"))
    local kind, key, name = CharacterRoutes.Source(record, 100)
    test.assertEqual("from", kind)
    test.assertEqual("banker", key)
    test.assertEqual("Banker", name)
    local routes = CharacterRoutes.Resolve(record, 100, "aria", { aria = "Aria", banker = "Banker" })
    test.assertEqual("from", routes.source)
    test.assertEqual("banker", routes.sourceCharacter)
    test.assertEqual("Banker", routes.sourceName)
    local gone = CharacterRoutes.Resolve(record, 100, "aria", { aria = "Aria" })
    test.assertEqual(nil, gone.source, "a forgotten character is no source")
    test.assertTrue(gone.sourceForgotten)
    test.assertEqual("Banker", gone.sourceName, "keeps its name")
    record.sources[100].character = "aria"
    test.assertEqual(nil, CharacterRoutes.Resolve(record, 100, "aria", { aria = "Aria" }).source,
        "From naming itself reads as no source")
end)

test.test("From survives repair and rekey; a From naming the record itself is dropped", function()
    local record = { sources = { [1] = { kind = "from", character = "banker", characterName = "Banker" },
        [2] = { kind = "from" }, [3] = { kind = "from", character = "aria" } } }
    CharacterRoutes.Repair(record, "aria")
    test.assertEqual("banker", record.sources[1].character)
    test.assertEqual("Banker", record.sources[1].characterName)
    test.assertEqual(nil, record.sources[2], "From without a character")
    test.assertEqual(nil, record.sources[3], "From naming the record itself")
    CharacterRoutes.Rekey(record, "banker", "banker-realm")
    test.assertEqual("banker-realm", record.sources[1].character)
end)

-- Craft into a recipe -------------------------------------------------------

test.test("a Craft disposition saves its recipe; other kinds and bad IDs keep none", function()
    local record = {}
    test.assertTrue(CharacterRoutes.SetAction(record, 100, "craft", nil, nil, 555))
    test.assertEqual(555, CharacterRoutes.ActionRecipe(record, 100))
    test.assertEqual(555, CharacterRoutes.Resolve(record, 100, "aria", NAMES).actionRecipe)
    test.assertTrue(CharacterRoutes.SetAction(record, 100, "craft"))
    test.assertEqual(nil, CharacterRoutes.ActionRecipe(record, 100), "No recipe is label-only Craft")
    test.assertEqual("craft", CharacterRoutes.Action(record, 100))
    test.assertTrue(CharacterRoutes.SetAction(record, 100, "vendor", nil, nil, 555))
    test.assertEqual(nil, record.actions[100].recipe, "only Craft keeps a recipe")
    test.assertTrue(CharacterRoutes.SetAction(record, 100, "craft", nil, nil, -3))
    test.assertEqual(nil, record.actions[100].recipe)
end)

test.test("Repair keeps a Craft recipe and drops it from other kinds", function()
    local record = { actions = { [1] = { kind = "craft", recipe = 7 }, [2] = { kind = "bank", recipe = 7 },
        [3] = { kind = "craft", recipe = "x" } } }
    CharacterRoutes.Repair(record, "aria")
    test.assertEqual(7, record.actions[1].recipe)
    test.assertEqual(nil, record.actions[2].recipe)
    test.assertEqual(nil, record.actions[3].recipe)
    test.assertEqual("craft", record.actions[3].kind)
end)

test.test("v5: existing Craft choices stay label-only and stray recipes go", function()
    local database = { schemaVersion = 4, characters = {
        aria = { actions = { [1] = { kind = "craft" }, [2] = { kind = "craft", recipe = 9 },
            [3] = { kind = "bank", recipe = 9 }, [4] = { kind = "craft", recipe = "bad" } } },
        thrall = {}, junk = "x" } }
    test.assertTrue(Persistence.Migrate(database, Persistence.MIGRATIONS, 5))
    test.assertEqual(5, database.schemaVersion)
    local actions = database.characters.aria.actions
    test.assertEqual("craft", actions[1].kind)
    test.assertEqual(nil, actions[1].recipe)
    test.assertEqual(9, actions[2].recipe, "a valid recipe is kept")
    test.assertEqual(nil, actions[3].recipe)
    test.assertEqual(nil, actions[4].recipe)
    test.assertEqual("table", type(database.characters.thrall.actions))
    Persistence.MIGRATIONS[5](database)
    test.assertEqual(9, actions[2].recipe, "running it again changes nothing")
end)

test.test("Action menu: Craft opens No recipe and Craft into <recipe>, the saved one checked", function()
    local set = {}
    local recipes = { { recipeID = 31, label = "Heavy Armor Kit" }, { recipeID = 32, label = "Rugged Armor Kit" } }
    local actions = addon.RouteMenus.Action({ kind = "craft", recipe = 32 }, {}, function(...)
        set = { ... }
    end, recipes)
    local craft
    local index
    for index = 1, #actions do
        if actions[index][1] == "Craft ›" then
            craft = actions[index]
        end
    end
    test.assertTrue(craft ~= nil and craft[3], "Craft is checked")
    local submenu = craft.submenu()
    test.assertEqual("No recipe", submenu[1][1])
    test.assertEqual(false, submenu[1][3])
    test.assertEqual("Craft into Heavy Armor Kit", submenu[2][1])
    test.assertEqual(true, submenu[3][3])
    submenu[2][2]()
    test.assertEqual("craft", set[1])
    test.assertEqual(31, set[4])
    submenu[1][2]()
    test.assertEqual("craft", set[1])
    test.assertEqual(nil, set[4])
end)
