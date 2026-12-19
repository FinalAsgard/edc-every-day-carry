local test = require("tests.test_helper")

local addon = test.newAddon("Core/Requirement.lua", "Core/OutlineAllocation.lua", "Core/TooltipLine.lua")
local OutlineAllocation, TooltipLine = addon.OutlineAllocation, addon.TooltipLine
local UNBOUNDED = addon.Requirement.UNBOUNDED

local function stacks(itemID, counts)
    local slots = {}
    local index
    for index = 1, #counts do
        table.insert(slots, { bag = 0, slot = index, itemID = itemID, count = counts[index] })
    end
    return slots
end

local function colors(outlines, n)
    local list = {}
    local index
    for index = 1, n do
        list[index] = outlines["0:" .. index] or "none"
    end
    return table.concat(list, ",")
end

test.test("4 × 20 against Carry 20: one blue, three red", function()
    local outlines = OutlineAllocation.Allocate({ [1] = { min = 20, max = 20 } }, stacks(1, { 20, 20, 20, 20 }))
    test.assertEqual("blue,red,red,red", colors(outlines, 4))
end)

test.test("20 and 5 against 20 marks the 5; 15 against 20 is gold", function()
    test.assertEqual("blue,red", colors(OutlineAllocation.Allocate({ [1] = { min = 20, max = 20 } },
        stacks(1, { 20, 5 })), 2))
    test.assertEqual("gold", colors(OutlineAllocation.Allocate({ [1] = { min = 20, max = 20 } },
        stacks(1, { 15 })), 1))
end)

test.test("stacks are kept largest-first while they fit: Limit 5 with 15 and 5 keeps the 5", function()
    test.assertEqual("red,blue", colors(OutlineAllocation.Allocate({ [1] = { min = 0, max = 5 } },
        stacks(1, { 15, 5 })), 2))
end)

test.test("Limit 0 is all red; Allow extras is never red; untracked has no outline", function()
    test.assertEqual("red,red", colors(OutlineAllocation.Allocate({ [1] = { min = 0, max = 0 } },
        stacks(1, { 3, 9 })), 2))
    test.assertEqual("blue,blue", colors(OutlineAllocation.Allocate({ [1] = { min = 20, max = UNBOUNDED } },
        stacks(1, { 20, 20 })), 2))
    test.assertEqual("none", colors(OutlineAllocation.Allocate({}, stacks(1, { 20 })), 1))
end)

test.test("markers: + on short stacks, − on excess, > on needed bank stacks, none on kept", function()
    test.assertEqual("+", OutlineAllocation.Marker("gold"))
    test.assertEqual("−", OutlineAllocation.Marker("red"))
    test.assertEqual(">", OutlineAllocation.Marker("bank"))
    test.assertEqual(nil, OutlineAllocation.Marker("blue"))
end)

test.test("the tooltip line covers every format, naming the deciding source", function()
    test.assertEqual("EDC: 80 / 20 · 60 over (Base)",
        TooltipLine.Build({ min = 20, max = 20, minSource = "Base", maxSource = "Base" }, 80))
    test.assertEqual("EDC: 5 / 20 · 15 short (Healer)",
        TooltipLine.Build({ min = 20, max = 20, minSource = "Healer" }, 5))
    test.assertEqual("EDC: 30 / 20 · extras allowed (Base)",
        TooltipLine.Build({ min = 20, max = UNBOUNDED, minSource = "Base" }, 30))
    test.assertEqual("EDC: 20 / 20 (Base)", TooltipLine.Build({ min = 20, max = 20, minSource = "Base" }, 20))
    test.assertEqual("EDC: Limit 5 (Raid)", TooltipLine.Build({ min = 0, max = 5, maxSource = "Raid" }, 2))
    test.assertEqual("EDC: Limit 0 · 12 over (Base)", TooltipLine.Build({ min = 0, max = 0, maxSource = "Base" }, 12))
    test.assertEqual(nil, TooltipLine.Build(nil, 4), "untracked: no line")
end)

test.test("the tooltip line ends with · N in bank when the snapshot has some", function()
    test.assertEqual("EDC: 5 / 20 · 15 short (Base) · 40 in bank",
        TooltipLine.Build({ min = 20, max = 20, minSource = "Base" }, 5, 40))
    test.assertEqual("EDC: 20 / 20 (Base)", TooltipLine.Build({ min = 20, max = 20, minSource = "Base" }, 20, 0))
    test.assertEqual("EDC: Limit 5 (Base)", TooltipLine.Build({ min = 0, max = 5, maxSource = "Base" }, 1, nil))
end)

test.test("a worn item (pseudo bag -100) is kept first, so the spare in the bag is the extra", function()
    local slots = {
        { bag = 0, slot = 1, itemID = 6256, count = 1 },
        { bag = -100, slot = 16, itemID = 6256, count = 1 },
    }
    local outlines = OutlineAllocation.Allocate({ [6256] = { min = 1, max = 1 } }, slots)
    test.assertEqual("blue", outlines[OutlineAllocation.Key(-100, 16)])
    test.assertEqual("red", outlines["0:1"])
end)
