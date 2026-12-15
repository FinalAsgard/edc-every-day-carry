local test = require("tests.test_helper")

local addon = test.newAddon("Core/Requirement.lua", "Core/CarrySummary.lua")
local Requirement, CarrySummary = addon.Requirement, addon.CarrySummary

local NAMES = { [1] = "Morning Glory Dew", [2] = "Major Healing Potion", [3] = "Elixir of the Mongoose",
    [4] = "Fire Protection Potion", [5] = "Smoked Dumplings" }

local function summary(entries, carried)
    return CarrySummary.Build({
        requirements = Requirement.Build({ { name = "Base", entries = entries } }),
        carried = carried,
        nameOf = function(itemID)
            return NAMES[itemID]
        end,
        activeLists = { "Base" },
    })
end

local function carry(itemID, count)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = false }
end

test.test("still need lists missing items first, then short ones, each by name", function()
    local result = summary(
        { carry(1, 20), carry(2, 5), carry(3, 2), carry(4, 10), carry(5, 20) },
        { [1] = 12, [4] = 2, [5] = 20 }
    )

    local order = {}
    local index
    for index = 1, #result.stillNeed do
        local item = result.stillNeed[index]
        table.insert(order, item.name .. " " .. item.have .. "/" .. item.need .. " " .. item.status)
    end
    test.assertEqual(table.concat({
        "Elixir of the Mongoose 0/2 missing",
        "Major Healing Potion 0/5 missing",
        "Fire Protection Potion 2/10 short",
        "Morning Glory Dew 12/20 short",
    }, "; "), table.concat(order, "; "))
    test.assertEqual("Base", result.stillNeed[1].source)
    test.assertFalse(result.allSet)
    test.assertEqual("Base", result.activeLists[1])
end)

test.test("items with the same name keep a stable order by item ID", function()
    local result = CarrySummary.Build({
        requirements = Requirement.Build({ { name = "Base", entries = { carry(9, 1), carry(7, 1) } } }),
        carried = {},
        nameOf = function()
            return "Same"
        end,
    })

    test.assertEqual(7, result.stillNeed[1].itemID)
    test.assertEqual(9, result.stillNeed[2].itemID)
end)

test.test("on-target and over items stay out of still need", function()
    local result = summary({ carry(1, 20), carry(2, 5) }, { [1] = 20, [2] = 40 })

    test.assertEqual(0, #result.stillNeed)
    test.assertEqual(1, #result.leaveBehind, "the over one is left behind instead")
end)

test.test("an empty list is squared away", function()
    local result = summary({}, {})

    test.assertTrue(result.allSet)
    test.assertEqual(0, #result.stillNeed)
end)

test.test("an item the game hasn't named yet still sorts", function()
    local result = CarrySummary.Build({
        requirements = Requirement.Build({ { name = "Base", entries = { carry(1, 1), carry(2, 1) } } }),
        carried = {},
        nameOf = function(itemID)
            return itemID == 1 and "Water" or nil
        end,
    })

    test.assertEqual(2, #result.stillNeed)
    test.assertEqual(2, result.stillNeed[1].itemID)
end)

local function limit(itemID, count)
    return { itemID = itemID, mode = "limit", count = count, allowExtras = false }
end

local function names(items)
    local out = {}
    local index
    for index = 1, #items do
        table.insert(out, items[index].name .. " " .. items[index].have)
    end
    return table.concat(out, "; ")
end

test.test("Limit-only: never in still need; over the limit means leave behind", function()
    local result = summary({ limit(1, 0), limit(2, 5), limit(3, 5) }, { [1] = 12, [2] = 5, [3] = 6 })

    test.assertEqual(0, #result.stillNeed)
    test.assertEqual("Elixir of the Mongoose 6; Morning Glory Dew 12", names(result.leaveBehind))
    test.assertEqual(0, result.leaveBehind[2].max)
    test.assertEqual(12, result.leaveBehind[2].extra)
    test.assertEqual("limit", result.leaveBehind[2].mode)
    test.assertEqual(5, result.leaveBehind[1].max)
    test.assertEqual(1, result.leaveBehind[1].extra)
    test.assertEqual("Base", result.leaveBehind[1].source)
    test.assertFalse(result.allSet)
end)

test.test("Limit-only and under every limit is squared away", function()
    local result = summary({ limit(1, 0), limit(2, 5) }, { [2] = 3 })

    test.assertTrue(result.allSet)
    test.assertEqual(0, #result.leaveBehind)
end)

test.test("Carry-only: carrying more than the count means leaving the extra behind", function()
    local result = summary({ carry(1, 20), carry(2, 5) }, { [1] = 28, [2] = 5 })

    test.assertEqual(0, #result.stillNeed)
    test.assertEqual("Morning Glory Dew 28", names(result.leaveBehind))
    test.assertEqual(8, result.leaveBehind[1].extra)
    test.assertEqual(20, result.leaveBehind[1].max)
    test.assertEqual("carry", result.leaveBehind[1].mode)
    test.assertFalse(result.allSet)
end)

test.test("a Carry item with extras allowed is never left behind", function()
    local result = summary({ { itemID = 1, mode = "carry", count = 20, allowExtras = true } }, { [1] = 400 })

    test.assertEqual(0, #result.leaveBehind)
    test.assertTrue(result.allSet)
end)

test.test("mixed: still need and leave behind side by side", function()
    local result = summary({ carry(1, 20), limit(4, 0), carry(2, 5) }, { [1] = 3, [4] = 2, [2] = 5 })

    test.assertEqual("Morning Glory Dew 3", names(result.stillNeed))
    test.assertEqual("Fire Protection Potion 2", names(result.leaveBehind))
    test.assertFalse(result.allSet)
end)

test.test("leave behind uses the highest maximum across lists, and names the rule that set it", function()
    local requirements = Requirement.Build({
        { name = "Base", entries = { limit(1, 5), carry(2, 3), limit(3, 2) } },
        { name = "Raid", entries = { carry(1, 5), limit(2, 4), carry(3, 1) } },
    })
    local result = CarrySummary.Build({
        requirements = requirements,
        carried = { [1] = 9, [2] = 9, [3] = 9 },
        nameOf = function(itemID)
            return NAMES[itemID]
        end,
    })

    -- 1: tie at 5 goes to the Carry. 2: the Limit of 4 beats the Carry of
    -- 3. 3: the Limit of 2 beats the Carry of 1.
    test.assertEqual("Elixir of the Mongoose 9; Major Healing Potion 9; Morning Glory Dew 9",
        names(result.leaveBehind))
    test.assertEqual("carry", result.leaveBehind[3].mode)
    test.assertEqual(4, result.leaveBehind[3].extra)
    test.assertEqual(4, result.leaveBehind[2].max)
    test.assertEqual("limit", result.leaveBehind[2].mode)
    test.assertEqual("Raid", result.leaveBehind[2].source)
    test.assertEqual(7, result.leaveBehind[1].extra)
end)
