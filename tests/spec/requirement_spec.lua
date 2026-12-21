local test = require("tests.test_helper")

local addon = test.newAddon("Core/Requirement.lua")
local Requirement = addon.Requirement

local function carry(itemID, count, allowExtras)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = allowExtras or false }
end

local function limit(itemID, count)
    return { itemID = itemID, mode = "limit", count = count, allowExtras = false }
end

local function build(...)
    return Requirement.Build({ ... })
end

test.test("a single Carry entry needs exactly its count", function()
    local requirement = build({ name = "Base", entries = { carry(100, 20) } })[100]

    test.assertEqual(20, requirement.min)
    test.assertEqual(20, requirement.max)
    test.assertFalse(requirement.extrasAllowed)
    test.assertEqual("Base", requirement.minSource)
    test.assertEqual("Base", requirement.maxSource)
    test.assertEqual("carry", requirement.maxMode)
end)

test.test("a Carry entry's status at every boundary", function()
    local requirement = build({ name = "Base", entries = { carry(100, 20) } })[100]

    test.assertEqual("missing", Requirement.Status(requirement, 0))
    test.assertEqual("missing", Requirement.Status(requirement, nil))
    test.assertEqual("short", Requirement.Status(requirement, 1))
    test.assertEqual("short", Requirement.Status(requirement, 19))
    test.assertEqual("ok", Requirement.Status(requirement, 20))
    test.assertEqual("over", Requirement.Status(requirement, 21))
end)

test.test("a Carry of 1 is missing at 0 and on target at 1", function()
    local requirement = build({ name = "Base", entries = { carry(100, 1) } })[100]

    test.assertEqual("missing", Requirement.Status(requirement, 0))
    test.assertEqual("ok", Requirement.Status(requirement, 1))
    test.assertEqual("over", Requirement.Status(requirement, 2))
end)

test.test("a Carry of 0 needs nothing and allows nothing", function()
    local requirement = build({ name = "Base", entries = { carry(100, 0) } })[100]

    test.assertEqual(0, requirement.min)
    test.assertEqual(nil, requirement.minSource)
    test.assertEqual("ok", Requirement.Status(requirement, 0))
    test.assertEqual("over", Requirement.Status(requirement, 1))
end)

test.test("a Limit entry never needs anything", function()
    local requirement = build({ name = "Base", entries = { limit(200, 5) } })[200]

    test.assertEqual(0, requirement.min)
    test.assertEqual(nil, requirement.minSource)
    test.assertEqual(5, requirement.max)
    test.assertEqual("limit", requirement.maxMode)
    test.assertEqual("ok", Requirement.Status(requirement, 0))
    test.assertEqual("ok", Requirement.Status(requirement, 5))
    test.assertEqual("over", Requirement.Status(requirement, 6))
end)

test.test("Allow extras removes the maximum", function()
    local requirement = build({ name = "Base", entries = { carry(100, 5, true) } })[100]

    test.assertTrue(requirement.extrasAllowed)
    test.assertEqual(Requirement.UNBOUNDED, requirement.max)
    test.assertEqual("short", Requirement.Status(requirement, 4))
    test.assertEqual("ok", Requirement.Status(requirement, 5000))
end)

test.test("across lists the highest Carry sets the need and the highest count the maximum", function()
    local requirements = build(
        { name = "Base", entries = { carry(100, 10), limit(200, 0), carry(300, 4) } },
        { name = "Healer", entries = { carry(100, 20), limit(200, 5), limit(300, 10) } }
    )

    test.assertEqual(20, requirements[100].min)
    test.assertEqual("Healer", requirements[100].minSource)
    test.assertEqual(20, requirements[100].max)

    test.assertEqual(0, requirements[200].min)
    test.assertEqual(5, requirements[200].max)
    test.assertEqual("Healer", requirements[200].maxSource)
    test.assertEqual("limit", requirements[200].maxMode)

    test.assertEqual(4, requirements[300].min)
    test.assertEqual("Base", requirements[300].minSource)
    test.assertEqual(10, requirements[300].max)
    test.assertEqual("limit", requirements[300].maxMode, "a higher Limit loosens a Carry's maximum")
end)

test.test("a tie between a Carry and a Limit maximum goes to the Carry", function()
    local requirement = build(
        { name = "Base", entries = { limit(100, 5) } },
        { name = "Raid", entries = { carry(100, 5) } }
    )[100]

    test.assertEqual(5, requirement.max)
    test.assertEqual("carry", requirement.maxMode)
    test.assertEqual("Raid", requirement.maxSource)
end)

test.test("extras on any list win over every other maximum", function()
    local requirement = build(
        { name = "Base", entries = { limit(100, 50) } },
        { name = "Raid", entries = { carry(100, 5, true) } }
    )[100]

    test.assertEqual(Requirement.UNBOUNDED, requirement.max)
    test.assertEqual("Raid", requirement.maxSource)
    test.assertEqual("carry", requirement.maxMode)
end)

test.test("malformed entries are skipped", function()
    local requirements = build({ name = "Base", entries = { "junk", { itemID = 5 }, carry(100, 2) } })

    test.assertEqual(nil, requirements[5])
    test.assertEqual(2, requirements[100].min)
    test.assertEqual(nil, next(Requirement.Build(nil)))
end)

test.test("a Limit entry flagged for extras (malformed) still caps the item", function()
    local requirement = build({ name = "Base", entries = {
        { itemID = 100, mode = "limit", count = 3, allowExtras = true },
    } })[100]

    test.assertFalse(requirement.extrasAllowed)
    test.assertEqual(3, requirement.max)
end)

test.test("the source comes from the row that set the minimum, the action from the row that set the maximum", function()
    local universal = carry(100, 5)
    universal.source, universal.action = "vendor", "destroy"
    local character = carry(100, 10)
    character.source = "gather"
    local modifier = limit(100, 20)
    modifier.action = "vendor"

    local requirement = build({ name = "Universal", entries = { universal } },
        { name = "Aria", entries = { character } },
        { name = "Healer", entries = { modifier } })[100]

    test.assertEqual(character, requirement.minEntry, "Aria's 10 sets the minimum")
    test.assertEqual(modifier, requirement.maxEntry, "Healer's limit of 20 sets the maximum")
end)

test.test("on a tie the earlier list's row decides: Universal, then the character list, then modifiers", function()
    local universal, character, modifier = carry(100, 5), carry(100, 5), carry(100, 5)

    local requirement = build({ name = "Universal", entries = { universal } },
        { name = "Aria", entries = { character } },
        { name = "Healer", entries = { modifier } })[100]
    test.assertEqual(universal, requirement.minEntry)
    test.assertEqual(universal, requirement.maxEntry)

    local tied = build({ name = "Aria", entries = { character } },
        { name = "Healer", entries = { modifier } })[100]
    test.assertEqual(character, tied.minEntry)
    test.assertEqual(character, tied.maxEntry)
end)

test.test("the first row allowing extras decides the action", function()
    local plain, extras = carry(100, 50), carry(100, 2, true)

    local requirement = build({ name = "Universal", entries = { plain } },
        { name = "Healer", entries = { extras } })[100]
    test.assertEqual(plain, requirement.minEntry)
    test.assertEqual(extras, requirement.maxEntry)
end)
