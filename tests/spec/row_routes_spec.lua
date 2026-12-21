local test = require("tests.test_helper")

local addon = test.newAddon("Core/RowRoutes.lua", "Core/ListEditing.lua")
local RowRoutes = addon.RowRoutes
local ListEditing = addon.ListEditing

local NAMES = { aria = "Aria", thrall = "Thrall", shaman = "Shaman" }

local function carry(itemID)
    return { itemID = itemID, mode = "carry", count = 1, allowExtras = false, anyRank = false }
end

test.test("a row with neither field has no source and acts as Bank, with no tag", function()
    local entry = carry(100)

    test.assertEqual(nil, RowRoutes.Source(entry))
    test.assertEqual("bank", RowRoutes.Action(entry))
    local routes = RowRoutes.Resolve(entry, "aria", NAMES)
    test.assertEqual(nil, routes.source)
    test.assertEqual("bank", routes.action)
    test.assertEqual(nil, RowRoutes.Tag(entry, "aria", NAMES))
end)

test.test("Bank picked outright behaves exactly like no action", function()
    local entry = carry(100)
    test.assertTrue(RowRoutes.SetAction(entry, "bank"))

    test.assertEqual("bank", RowRoutes.Action(entry))
    test.assertEqual("bank", RowRoutes.Resolve(entry, "aria", NAMES).action)
    test.assertEqual(nil, RowRoutes.Tag(entry, "aria", NAMES), "no tag for Bank")
end)

test.test("sources set and clear; Craft needs a character and Limit rows refuse a source", function()
    local entry = carry(100)
    test.assertTrue(RowRoutes.SetSource(entry, "vendor"))
    test.assertEqual("vendor", RowRoutes.Source(entry))

    test.assertEqual("no character", select(2, RowRoutes.SetSource(entry, "craft")))
    test.assertEqual("invalid source", select(2, RowRoutes.SetSource(entry, "mail")))
    test.assertEqual("vendor", RowRoutes.Source(entry), "a refused change keeps the old source")

    test.assertTrue(RowRoutes.SetSource(entry, "craft", "thrall", "Thrall"))
    local kind, key, name = RowRoutes.Source(entry)
    test.assertEqual("craft", kind)
    test.assertEqual("thrall", key)
    test.assertEqual("Thrall", name)

    test.assertTrue(RowRoutes.SetSource(entry, "gather"))
    test.assertEqual(nil, entry.sourceCharacter, "only Craft keeps a character")
    test.assertTrue(RowRoutes.SetSource(entry, nil))
    test.assertEqual(nil, RowRoutes.Source(entry))

    local limit = { itemID = 200, mode = "limit", count = 0 }
    test.assertEqual("limit rows have no source", select(2, RowRoutes.SetSource(limit, "vendor")))
end)

test.test("a Limit row's leftover source is ignored", function()
    local entry = carry(100)
    RowRoutes.SetSource(entry, "vendor")
    entry.mode = "limit"

    test.assertEqual(nil, RowRoutes.Source(entry))
    test.assertEqual(nil, RowRoutes.Tag(entry, "aria", NAMES))
end)

test.test("actions set and clear; Mail needs a character", function()
    local entry = carry(100)
    test.assertEqual("no character", select(2, RowRoutes.SetAction(entry, "mail")))
    test.assertEqual("invalid action", select(2, RowRoutes.SetAction(entry, "gather")))

    test.assertTrue(RowRoutes.SetAction(entry, "mail", "shaman", "Shaman"))
    local kind, key = RowRoutes.Action(entry)
    test.assertEqual("mail", kind)
    test.assertEqual("shaman", key)

    test.assertTrue(RowRoutes.SetAction(entry, "destroy"))
    test.assertEqual("destroy", RowRoutes.Action(entry))
    test.assertEqual(nil, entry.actionCharacter)
    test.assertTrue(RowRoutes.SetAction(entry, nil))
    test.assertEqual("bank", RowRoutes.Action(entry))
end)

test.test("Craft on this character resolves to Craft, on another to Crafted on <name>", function()
    local entry = carry(100)
    RowRoutes.SetSource(entry, "craft", "thrall", "Thrall")

    local onThrall = RowRoutes.Resolve(entry, "thrall", NAMES)
    test.assertEqual("craft", onThrall.source)
    local onAria = RowRoutes.Resolve(entry, "aria", NAMES)
    test.assertEqual("craftedOn", onAria.source)
    test.assertEqual("thrall", onAria.sourceCharacter)
    test.assertEqual("Thrall", onAria.sourceName)
end)

test.test("characters are shown by their current name, looked up by key", function()
    local entry = carry(100)
    RowRoutes.SetSource(entry, "craft", "thrall", "Old Name")

    test.assertEqual("Thrall", RowRoutes.Resolve(entry, "aria", NAMES).sourceName)
    test.assertEqual("Source: Craft on Thrall", RowRoutes.Tag(entry, "aria", NAMES))
end)

test.test("Mail to this character acts as Bank there, and as Mail elsewhere", function()
    local entry = carry(100)
    RowRoutes.SetAction(entry, "mail", "aria", "Aria")

    test.assertEqual("bank", RowRoutes.Resolve(entry, "aria", NAMES).action)
    local onThrall = RowRoutes.Resolve(entry, "thrall", NAMES)
    test.assertEqual("mail", onThrall.action)
    test.assertEqual("Aria", onThrall.actionName)
end)

test.test("a forgotten character keeps its name and acts as no source or Bank", function()
    local entry = carry(100)
    RowRoutes.SetSource(entry, "craft", "gone", "Gone")
    RowRoutes.SetAction(entry, "mail", "gone", "Gone")

    local routes = RowRoutes.Resolve(entry, "aria", NAMES)
    test.assertEqual(nil, routes.source)
    test.assertTrue(routes.sourceForgotten)
    test.assertEqual("Gone", routes.sourceName)
    test.assertEqual("bank", routes.action)
    test.assertTrue(routes.actionForgotten)
    local tag, forgotten = RowRoutes.Tag(entry, "aria", NAMES)
    test.assertEqual("Source: Craft on Gone (forgotten) · Disposition: Mail to Gone (forgotten)", tag)
    test.assertTrue(forgotten)
end)

test.test("tags show only what's off the defaults", function()
    local function tagFor(source, sourceKey, action, actionKey, current)
        local entry = carry(100)
        if source ~= nil then
            RowRoutes.SetSource(entry, source, sourceKey, sourceKey and NAMES[sourceKey])
        end
        if action ~= nil then
            RowRoutes.SetAction(entry, action, actionKey, actionKey and NAMES[actionKey])
        end
        return RowRoutes.Tag(entry, current or "aria", NAMES)
    end
    test.assertEqual("Source: Craft on Thrall", tagFor("craft", "thrall"))
    test.assertEqual("Source: Craft", tagFor("craft", "thrall", nil, nil, "thrall"))
    test.assertEqual("Source: Vendor", tagFor("vendor"))
    test.assertEqual("Source: AH", tagFor("ah"))
    test.assertEqual("Source: Gather", tagFor("gather"))
    test.assertEqual("Disposition: Mail to Shaman", tagFor(nil, nil, "mail", "shaman"))
    test.assertEqual("Disposition: Sell", tagFor(nil, nil, "vendor"))
    test.assertEqual("Disposition: Craft", tagFor(nil, nil, "craft"))
    test.assertEqual("Disposition: Destroy", tagFor(nil, nil, "destroy"))
    test.assertEqual("Disposition: AH", tagFor(nil, nil, "ah"))
    test.assertEqual("Source: Vendor · Disposition: Sell", tagFor("vendor", nil, "vendor"))
end)

test.test("pickers list this character first, then the rest alphabetically", function()
    local characters = {
        { key = "zed", name = "Zed" },
        { key = "thrall", name = "Thrall" },
        { key = "aria", name = "Aria" },
        { key = "bree", name = "bree" },
    }
    local picked = RowRoutes.PickerCharacters(characters, "thrall")
    local order = {}
    local index
    for index = 1, #picked do
        table.insert(order, picked[index].name)
    end
    test.assertEqual("Thrall,Aria,bree,Zed", table.concat(order, ","))
    test.assertTrue(picked[1].current)
    test.assertEqual(nil, picked[2].current)
end)

test.test("repair drops broken fields and adds nothing to older rows", function()
    local old = RowRoutes.Repair(carry(100))
    test.assertEqual(nil, old.source)
    test.assertEqual(nil, old.action)

    local broken = RowRoutes.Repair({ itemID = 1, mode = "carry", source = "craft", action = "teleport",
        actionCharacter = "aria" })
    test.assertEqual(nil, broken.source, "Craft without a character")
    test.assertEqual(nil, broken.action)
    test.assertEqual(nil, broken.actionCharacter)

    local good = RowRoutes.Repair({ itemID = 1, mode = "carry", source = "craft", sourceCharacter = "thrall",
        sourceCharacterName = 5, action = "mail", actionCharacter = "aria", actionCharacterName = "Aria" })
    test.assertEqual("craft", good.source)
    test.assertEqual("thrall", good.sourceCharacter)
    test.assertEqual(nil, good.sourceCharacterName, "a name that isn't text goes")
    test.assertEqual("mail", good.action)
    test.assertEqual("Aria", good.actionCharacterName)

    local stray = RowRoutes.Repair({ itemID = 1, mode = "carry", source = "vendor", sourceCharacter = "thrall" })
    test.assertEqual("vendor", stray.source)
    test.assertEqual(nil, stray.sourceCharacter, "only Craft keeps a character")
end)

test.test("ListEditing sets a row's source and action by item", function()
    local entries = { carry(100) }

    test.assertTrue(ListEditing.SetSource(entries, 100, "ah"))
    test.assertTrue(ListEditing.SetAction(entries, 100, "mail", "thrall", "Thrall"))
    test.assertEqual("ah", entries[1].source)
    test.assertEqual("thrall", entries[1].actionCharacter)
    test.assertEqual("not on the list", select(2, ListEditing.SetSource(entries, 999, "ah")))
    test.assertEqual("not on the list", select(2, ListEditing.SetAction(entries, 999, "ah")))
end)

test.test("Kit check labels: the source on Still need, the action (Bank by default) on Leave behind", function()
    local entry = carry(100)
    test.assertEqual(nil, RowRoutes.SourceLabel(RowRoutes.Resolve(entry, "aria", NAMES)))
    test.assertEqual("Bank", RowRoutes.ActionLabel(RowRoutes.Resolve(entry, "aria", NAMES)))
    test.assertEqual("Bank", RowRoutes.ActionLabel(RowRoutes.Resolve(nil, "aria", NAMES)), "no deciding row")

    RowRoutes.SetSource(entry, "craft", "thrall", "Thrall")
    RowRoutes.SetAction(entry, "mail", "thrall", "Thrall")
    test.assertEqual("Crafted on Thrall", RowRoutes.SourceLabel(RowRoutes.Resolve(entry, "aria", NAMES)))
    test.assertEqual("Craft", RowRoutes.SourceLabel(RowRoutes.Resolve(entry, "thrall", NAMES)))
    test.assertEqual("Mail to Thrall", RowRoutes.ActionLabel(RowRoutes.Resolve(entry, "aria", NAMES)))
    test.assertEqual("Bank", RowRoutes.ActionLabel(RowRoutes.Resolve(entry, "thrall", NAMES)))

    RowRoutes.SetSource(entry, "gather")
    RowRoutes.SetAction(entry, "vendor")
    test.assertEqual("Gather", RowRoutes.SourceLabel(RowRoutes.Resolve(entry, "aria", NAMES)))
    test.assertEqual("Sell", RowRoutes.ActionLabel(RowRoutes.Resolve(entry, "aria", NAMES)))
end)

test.test("Kit check rows group by where to get them, and by disposition", function()
    test.assertEqual("Bank", select(2, RowRoutes.NeedGroup({ source = "vendor" }, true)), "own bank covers it")
    test.assertEqual("Vendor", select(2, RowRoutes.NeedGroup({ source = "vendor" })))
    test.assertEqual("Crafted on Thrall", select(2, RowRoutes.NeedGroup({ source = "craftedOn",
        sourceCharacter = "thrall", sourceName = "Thrall" })))
    test.assertEqual("No source", select(2, RowRoutes.NeedGroup({})))
    test.assertEqual("Mail to Brin", select(2, RowRoutes.LeaveGroup({ action = "mail", actionCharacter = "brin",
        actionName = "Brin" })))
    test.assertEqual("Sell", select(2, RowRoutes.LeaveGroup({ action = "vendor" })))
    test.assertEqual("Bank", select(2, RowRoutes.LeaveGroup({ action = "bank" })))

    local items = { { id = 1, routes = {} }, { id = 2, routes = { source = "vendor" } },
        { id = 3, routes = { source = "craftedOn", sourceCharacter = "zed", sourceName = "Zed" } },
        { id = 4, routes = { source = "vendor" } }, { id = 5, routes = { source = "vendor" }, covered = true },
        { id = 6, routes = { source = "craftedOn", sourceCharacter = "ash", sourceName = "Ash" } } }
    local groups = RowRoutes.Groups(items, function(item)
        return RowRoutes.NeedGroup(item.routes, item.covered)
    end)
    local text = {}
    local index
    for index = 1, #groups do
        local ids = {}
        local itemIndex
        for itemIndex = 1, #groups[index].items do
            table.insert(ids, groups[index].items[itemIndex].id)
        end
        table.insert(text, groups[index].label .. "=" .. table.concat(ids, "+"))
    end
    test.assertEqual("Bank=5,Vendor=2+4,Crafted on Ash=6,Crafted on Zed=3,No source=1", table.concat(text, ","))
end)
