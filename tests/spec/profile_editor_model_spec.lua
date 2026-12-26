local test = require("tests.test_helper")

local addon = test.newAddon("Core/ProfileEditorModel.lua")
local Model = addon.ProfileEditorModel

local function entry(itemID, mode)
    return { itemID = itemID, mode = mode, count = 1, allowExtras = false, anyRank = false }
end

local function ids(group)
    local out = {}
    local index
    for index = 1, #group.entries do
        out[index] = group.entries[index].itemID
    end
    return out
end

test.test("the two sections are On Hand (Carry) and Leave Behind (Limit)", function()
    local sections = Model.Build({})

    test.assertEqual(2, #sections)
    test.assertEqual("On Hand", sections[1].title)
    test.assertEqual("carry", sections[1].mode)
    test.assertEqual("Leave Behind", sections[2].title)
    test.assertEqual("limit", sections[2].mode)
end)

test.test("a list with both kinds appears in both sections, each with its own entries", function()
    local sections = Model.Build({
        { id = "a", name = "Healer", entries = { entry(1, "carry"), entry(2, "limit"), entry(3, "carry") } },
    })

    test.assertEqual("Healer", sections[1].groups[1].name)
    test.assertEqual("1,3", table.concat(ids(sections[1].groups[1]), ","))
    test.assertEqual("Healer", sections[2].groups[1].name)
    test.assertEqual("2", table.concat(ids(sections[2].groups[1]), ","))
    test.assertEqual(2, sections[1].count)
    test.assertEqual(1, sections[2].count)
end)

test.test("a list with none of a kind still has its heading there, empty", function()
    local sections = Model.Build({
        { id = "a", name = "Healer", entries = { entry(1, "carry") } },
    })

    test.assertEqual(1, #sections[2].groups)
    test.assertEqual(0, #sections[2].groups[1].entries)
    test.assertEqual(0, sections[2].count)
end)

test.test("Universal and the character list come first, the rest keep their order", function()
    local sections = Model.Build({
        { id = "a", name = "Healer", entries = {} },
        { id = "universal", name = "Universal", entries = {}, fixed = true },
        { id = "b", name = "Raid", entries = {} },
        { id = "character", name = "Aria", entries = {}, fixed = true },
    })

    local names = {}
    local index
    for index = 1, #sections[1].groups do
        names[index] = sections[1].groups[index].name
    end
    test.assertEqual("Universal,Aria,Healer,Raid", table.concat(names, ","))
    test.assertTrue(sections[1].groups[1].fixed)
    test.assertFalse(sections[1].groups[3].fixed)
end)

test.test("an entry with no mode counts as Carry, and building changes nothing", function()
    local entries = { { itemID = 9, count = 1 }, entry(8, "limit") }
    Model.Build({ { id = "a", name = "A", entries = entries } })

    test.assertEqual(2, #entries)
    test.assertEqual(9, entries[1].itemID)
    test.assertEqual("1", tostring(#Model.Build({ { id = "a", name = "A", entries = entries } })[1].groups[1].entries))
end)

test.test("a drop under On Hand is a Carry entry, under Leave Behind a Limit entry", function()
    test.assertEqual("carry", Model.DropMode("onHand"))
    test.assertEqual("limit", Model.DropMode("leaveBehind"))
    test.assertEqual(nil, Model.DropMode("somewhere else"))
    test.assertEqual("onHand", Model.SectionOf("carry"))
    test.assertEqual("leaveBehind", Model.SectionOf("limit"))
end)

test.test("the shared line names other characters and other profiles using a list", function()
    test.assertEqual("List shared with Alfred, Stormblessed · Also in Raid, Gathering",
        Model.SharedLine({ "Alfred", "Stormblessed" }, { "Raid", "Gathering" }))
    test.assertEqual("List shared with Alfred", Model.SharedLine({ "Alfred" }, {}))
    test.assertEqual("Also in Raid", Model.SharedLine({}, { "Raid" }))
    test.assertEqual(nil, Model.SharedLine({}, {}))
    test.assertEqual(nil, Model.SharedLine(nil, nil))
end)

test.test("each group carries its shared line, in both sections", function()
    local sections = Model.Build({
        { id = "a", name = "A", entries = {}, sharedWith = { "Brin" }, alsoIn = { "Raid" } },
        { id = "b", name = "B", entries = {} },
    })
    test.assertEqual("List shared with Brin · Also in Raid", sections[1].groups[1].shared)
    test.assertEqual("List shared with Brin · Also in Raid", sections[2].groups[1].shared)
    test.assertEqual(nil, sections[1].groups[2].shared)
end)
