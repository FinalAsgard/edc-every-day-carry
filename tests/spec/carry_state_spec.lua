local test = require("tests.test_helper")

local addon = test.newAddon("Core/Requirement.lua", "Core/ListEditing.lua", "Core/CarrySummary.lua",
    "Core/CarryState.lua")

local function newState(base)
    local state = addon.CarryState.Create({ base = base })
    local changes = 0
    state:OnChange(function()
        changes = changes + 1
    end)
    return state, function()
        return changes
    end
end

local function carry(itemID, count)
    return { itemID = itemID, mode = "carry", count = count, allowExtras = false, anyRank = false }
end

test.test("undo after a remove puts the row back where it was", function()
    local base = { carry(100, 20), carry(200, 5), carry(300, 1) }
    local state, changes = newState(base)

    state:Remove(200)
    test.assertTrue(state:CanUndo())
    test.assertTrue(state:Undo())

    test.assertEqual(3, #base)
    test.assertEqual(200, base[2].itemID)
    test.assertEqual(5, base[2].count)
    test.assertFalse(state:CanUndo())
    test.assertEqual(2, changes())
end)

test.test("undo after a replace restores the old item", function()
    local base = { carry(100, 20) }
    local state = newState(base)

    state:Replace(100, 150)
    test.assertEqual(150, base[1].itemID)
    state:Undo()
    test.assertEqual(100, base[1].itemID)
    test.assertEqual(20, base[1].count)
end)

test.test("undo after clear brings the whole list back", function()
    local base = { carry(100, 20), carry(200, 5) }
    local state = newState(base)

    test.assertTrue(state:Clear())
    test.assertEqual(0, #base)
    state:Undo()
    test.assertEqual(2, #base)
    test.assertEqual("already empty", select(2, newState({}):Clear()))
end)

test.test("any other edit makes the undo stale, and a refused edit keeps it", function()
    local base = { carry(100, 20), carry(200, 5) }
    local state = newState(base)

    state:Remove(200)
    state:Replace(100, 100)
    test.assertTrue(state:CanUndo(), "a refused replace keeps the undo")
    state:SetCount(100, 3)
    test.assertFalse(state:CanUndo())
    test.assertEqual("nothing to undo", select(2, state:Undo()))
end)
