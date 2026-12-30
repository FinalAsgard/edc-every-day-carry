local test = require("tests.test_helper")
local Support = require("tests.requests_support")

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Requirement.lua", "Core/ListEditing.lua", "Core/EditableList.lua",
    "Core/CarrySummary.lua", "Core/Library.lua", "Core/ActiveRequirements.lua", "Core/CarryState.lua", "Core/SupplyPlan.lua", "Core/SupplyGroups.lua", "Core/BankSnapshot.lua", "Core/CharacterSnapshot.lua",
    "Core/TooltipLine.lua", "Core/PlaceJobs.lua")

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

-- A state with a library and one character, "aria".
local function newLibraryState(base)
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    local library = addon.Library.Create(database)
    local state = addon.CarryState.Create({ base = base or {}, library = library, characterKey = "aria" })
    local changes = 0
    state:OnChange(function()
        changes = changes + 1
    end)
    return state, database, function()
        return changes
    end
end

test.test("a modifier list is edited with the same features as the base list", function()
    local state, database, changes = newLibraryState()
    local id = state:CreateList("Healer", "cat1")
    local list = state:ListEditor(id)

    test.assertTrue(list:Add(200))
    test.assertTrue(list:SetCount(200, 5))
    test.assertTrue(list:Add(300))
    test.assertTrue(list:SetMode(300, "limit"))
    test.assertTrue(list:SetAllowExtras(200, true))
    test.assertTrue(list:Replace(200, 250))
    test.assertTrue(list:Undo())
    test.assertTrue(list:Remove(300))

    local items = database.lists[id].items
    test.assertEqual(1, #items)
    test.assertEqual(200, items[1].itemID)
    test.assertEqual(5, items[1].count)
    test.assertTrue(items[1].allowExtras)
    test.assertTrue(changes() >= 9, "every edit announces a change")
    test.assertTrue(state:ListEditor(id) == list, "the editor, and its undo, are kept per list")
    test.assertTrue(list:CanUndo())
    test.assertFalse(state:BaseList():CanUndo(), "the base list has its own undo")
end)

test.test("switching a list on adds it to the summary, named as the deciding list", function()
    local state = newLibraryState({ carry(100, 5) })
    local id = state:CreateList("Molten Core", "cat3")
    state:ListEditor(id):Add(100)
    state:ListEditor(id):SetCount(100, 20)
    state:ListEditor(id):Add(300)
    state:SetCounts({ [100] = 6 })

    local before = state:Summary()
    test.assertEqual(0, #before.stillNeed, "the list is off")
    test.assertEqual(1, #before.leaveBehind, "Base alone caps it at 5")

    test.assertTrue(state:SetChecked("custom", id, true))
    local after = state:Summary()
    test.assertEqual("Molten Core", table.concat(after.activeLists, ","))
    test.assertEqual("Molten Core", table.concat(state:ActiveNames(), ","))
    test.assertEqual(2, #after.stillNeed)
    test.assertEqual(0, #after.leaveBehind)
    local index
    for index = 1, #after.stillNeed do
        test.assertEqual("Molten Core", after.stillNeed[index].source)
    end
end)

test.test("a list this character doesn't link has no editor and can't be switched on", function()
    local state, database = newLibraryState()
    database.characters.bryn = addon.Persistence.NewCharacter("Bryn")
    local other = addon.Library.Create(database):CreateList("Bryn's", "bryn", "cat5")

    test.assertEqual(nil, state:ListEditor(other))
    test.assertEqual("not linked", select(2, state:SetChecked("custom", other, true)))
end)

test.test("without a library there are no lists, and creating one is refused", function()
    local state = newState({})

    test.assertEqual(0, #state:Groups())
    test.assertEqual(0, #state:ActiveNames())
    test.assertEqual("no library", select(2, state:CreateList("Healer", "cat1")))
end)

test.test("an edit on one character shows on every character linked to the list", function()
    local aria, database = newLibraryState()
    database.characters.bryn = addon.Persistence.NewCharacter("Bryn")
    local bryn = addon.CarryState.Create({ base = {}, library = aria.library, characterKey = "bryn" })
    local id = aria:CreateList("Molten Core", "cat3")

    test.assertTrue(bryn:Link(id))
    test.assertTrue(bryn:IsLinked(id))
    aria:ListEditor(id):Add(300)
    aria:ListEditor(id):SetCount(300, 2)

    test.assertEqual(1, #bryn:ListEditor(id).entries)
    test.assertEqual(2, bryn:ListEditor(id).entries[1].count)
    bryn:ListEditor(id):SetCount(300, 4)
    test.assertEqual(4, database.lists[id].items[1].count)
    test.assertEqual(4, aria:ListEditor(id).entries[1].count)
end)

test.test("linking announces a change once; linking again changes nothing", function()
    local state, database, changes = newLibraryState()
    database.characters.bryn = addon.Persistence.NewCharacter("Bryn")
    local id = addon.Library.Create(database):CreateList("Fishing", "bryn", "cat4")
    local before = changes()

    test.assertTrue(state:Link(id))
    test.assertTrue(state:Link(id))

    test.assertEqual(before + 1, changes())
    test.assertEqual(1, #state:Groups())
end)

test.test("the Universal list counts with the character list and is named Universal", function()
    local universal = { carry(100, 4) }
    local state = addon.CarryState.Create({ base = { carry(200, 2) }, universal = universal, characterName = "Aria" })
    state:SetCounts({ [100] = 1, [200] = 2 })

    local requirements = state:Requirements()
    test.assertEqual("Universal", requirements[100].minSource)
    test.assertEqual("Aria", requirements[200].minSource)
    local summary = state:Summary()
    test.assertEqual(1, #summary.stillNeed)
    test.assertEqual(100, summary.stillNeed[1].itemID)
    test.assertEqual("EDC: 1 / 4 · 3 short (Universal)", addon.TooltipLine.Build(requirements[100], 1))
    test.assertEqual("EDC: 2 / 2 (Aria)", addon.TooltipLine.Build(requirements[200], 2))
end)

test.test("an edit to Universal on one character shows for every character", function()
    local universal = {}
    local aria = addon.CarryState.Create({ base = {}, universal = universal, characterName = "Aria" })
    local bryn = addon.CarryState.Create({ base = {}, universal = universal, characterName = "Bryn" })

    test.assertTrue(aria:UniversalList():Add(100))
    aria:UniversalList():SetCount(100, 3)

    test.assertEqual(3, bryn:Requirements()[100].min)
    test.assertEqual(0, #bryn.base, "Bryn's own list is untouched")
    test.assertFalse(bryn:BaseKitEmpty())
end)

test.test("Universal edits announce a change, and undo works there too", function()
    local universal = { carry(100, 4) }
    local state = addon.CarryState.Create({ base = {}, universal = universal })
    local changes = 0
    state:OnChange(function()
        changes = changes + 1
    end)

    state:UniversalList():Remove(100)
    test.assertEqual(1, changes)
    test.assertEqual(0, #universal)
    test.assertTrue(state:UniversalList():Undo())
    test.assertEqual(100, universal[1].itemID)
    test.assertFalse(state:CanUndo(), "the character list's undo is its own")
end)

test.test("ignoring locks when carried; a bag scan ends an unlocked ignore once picked up", function()
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.universalList = { { itemID = 100, mode = "carry", count = 2, allowExtras = false, anyRank = false },
        { itemID = 200, mode = "carry", count = 1, allowExtras = false, anyRank = false } }
    local state = addon.CarryState.Create({
        base = database.characters.aria.characterList,
        universal = database.universalList,
        library = addon.Library.Create(database),
        characterKey = "aria",
    })
    state:SetCounts({ [200] = 1 })
    test.assertEqual(1, #state:Summary().stillNeed)

    test.assertTrue(state:Ignore("universal", 100))
    test.assertTrue(state:Ignore("universal", 200))
    test.assertEqual("not linked", select(2, state:Ignore("list99", 100)))
    test.assertTrue(state:Summary().allSet, "ignored items aren't short")
    test.assertEqual(2, #state:Ignored())
    test.assertEqual("Universal", state:Ignored()[1].listName)

    state:SetCounts({ [100] = 1, [200] = 1 })
    test.assertFalse(state:IsIgnored("universal", 100), "picked up: the ignore ends")
    test.assertTrue(state:IsIgnored("universal", 200), "set while carried: it stays")
    test.assertEqual(100, state:Summary().stillNeed[1].itemID, "and it counts again")

    state:Unignore("universal", 200)
    test.assertFalse(state:IsIgnored("universal", 200))
end)

-- Two characters sharing one library list, each with its own state.
local function sharedWorld()
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.thrall = addon.Persistence.NewCharacter("Thrall")
    local library = addon.Library.Create(database)
    local id = library:CreateList("Cloth", "aria")
    library:Link("thrall", id)
    table.insert(database.lists[id].items, { itemID = 2589, mode = "limit", count = 0, allowExtras = false,
        anyRank = false })
    table.insert(database.lists[id].items, carry(159, 5))
    local function stateFor(key)
        local record = database.characters[key]
        addon.Profiles.SetChecked(record, "custom", id, true)
        local state = addon.CarryState.Create({ base = record.characterList, library = library,
            characterKey = key, characterName = record.displayName })
        state:SetCounts({ [2589] = 4, [159] = 1 })
        return state
    end
    return database, stateFor("aria"), stateFor("thrall")
end

test.test("SetSource and SetAction edit this character's tables and redraw", function()
    local database, aria = sharedWorld()
    local changes = 0
    aria:OnChange(function()
        changes = changes + 1
    end)
    test.assertTrue(aria:SetSource(159, "vendor"))
    test.assertTrue(aria:SetAction(2589, "vendor"))
    test.assertEqual(2, changes)
    test.assertEqual("vendor", database.characters.aria.sources[159].kind)
    test.assertEqual("vendor", aria:SourceChoice(159).kind)
    test.assertEqual("vendor", aria:ActionChoice(2589).kind)
    test.assertEqual("invalid source", select(2, aria:SetSource(159, "teleport")))
    test.assertEqual(2, changes, "a refused change doesn't redraw")
    test.assertTrue(aria:SetAction(2589, nil))
    test.assertEqual(nil, aria:ActionChoice(2589), "back to Bank")
end)

test.test("two characters sharing a list dispose of and source the same item differently", function()
    local _, aria, thrall = sharedWorld()
    aria:SetAction(2589, "vendor")
    aria:SetSource(159, "vendor")
    thrall:SetSource(159, "craft", "thrall", "Thrall")

    test.assertTrue(aria:PulseItems("merchant")[2589], "Aria sells the cloth")
    test.assertEqual(nil, thrall:PulseItems("merchant")[2589])
    test.assertTrue(thrall:PulseItems("bank")[2589], "Thrall banks it")

    local ariaJobs, thrallJobs = aria:Jobs(), thrall:Jobs()
    test.assertEqual("vendor", ariaJobs.leaveBehind[1].action)
    test.assertEqual("bank", thrallJobs.leaveBehind[1].action)
    test.assertEqual("vendor", ariaJobs.stillNeed[1].source)
    test.assertEqual("craft", thrallJobs.stillNeed[1].source, "Craft (self) on Thrall")
end)

local function stashOfAll(jobs, itemID)
    local total = 0
    for _, job in ipairs(jobs.leaveBehind) do
        if job.itemID == itemID and job.action == "bank" then
            total = total + job.extra
        end
    end
    return total
end

test.test("keep in bank first: surplus tops up the bank, mail and sell see only the rest, the stash gets the top-up", function()
    local database, aria = sharedWorld()
    aria:SetAction(2589, "vendor")
    aria:AddStorage(2589)
    aria:SetStorageKeep(2589, 3)

    -- Bank never seen: no storage effects.
    local jobs = aria:Jobs()
    test.assertEqual(4, jobs.leaveBehind[1].extra)
    test.assertEqual("vendor", jobs.leaveBehind[1].action)

    database.characters.aria.bank = { seenAt = 1, counts = { [2589] = 1 } }
    jobs = aria:Jobs()
    test.assertEqual(2, #jobs.leaveBehind)
    test.assertEqual(2, jobs.leaveBehind[1].extra, "4 spare - 2 the bank still wants")
    test.assertEqual("vendor", jobs.leaveBehind[1].action)
    test.assertEqual(2, jobs.leaveBehind[2].extra)
    test.assertEqual("bank", jobs.leaveBehind[2].action)
    test.assertEqual(2, aria:Summary().storing[1].extra, "Summary lists what goes to the bank")

    aria:SetAction(2589, "mail", "thrall", "Thrall")
    test.assertEqual(2, aria:MailPromised()[2589], "mail promises only the rest")

    database.characters.aria.bank = { seenAt = 1, counts = { [2589] = 9 } }
    test.assertEqual(4, aria:Jobs().leaveBehind[1].extra, "a full bank splits nothing")
end)

test.test("a stored item on no list is stashed up to keep and its excess gets the disposition", function()
    local database, aria = sharedWorld()
    aria:SetCounts({ [7777] = 9 })
    aria:AddStorage(7777)
    aria:SetStorageKeep(7777, 5)
    aria:SetAction(7777, "vendor")
    database.characters.aria.bank = { seenAt = 1, counts = { [7777] = 2 } }
    local jobs = aria:Jobs()
    local stash, sell
    for _, job in ipairs(jobs.leaveBehind) do
        if job.itemID == 7777 and job.action == "bank" then
            stash = job.extra
        elseif job.itemID == 7777 and job.action == "vendor" then
            sell = job.extra
        end
    end
    test.assertEqual(3, stash, "5 kept - 2 banked")
    test.assertEqual(6, sell, "9 carried - 3 stashed")
end)

test.test("a stored item with no disposition stashes only up to keep; the rest is undecided, not Bank", function()
    local database, aria = sharedWorld()
    aria:SetCounts({ [7777] = 9 })
    aria:AddStorage(7777)
    aria:SetStorageKeep(7777, 5)
    database.characters.aria.bank = { seenAt = 1, counts = { [7777] = 2 } }
    test.assertTrue(aria:Routes(7777).undecided)
    local stash, left = 0, nil
    for _, job in ipairs(aria:Jobs().leaveBehind) do
        if job.itemID == 7777 and job.action == "bank" then
            stash = job.extra
        elseif job.itemID == 7777 then
            left = job
        end
    end
    test.assertEqual(3, stash, "5 kept - 2 banked")
    test.assertEqual(6, left.extra, "9 carried - 3 stashed stays in the bags")
    test.assertEqual("undecided", left.action)
    test.assertEqual(3, aria:Summary().storing[1].extra)
    local group = addon.RowRoutes.LeaveGroup(aria:Routes(7777))
    test.assertEqual("undecided", group)
end)

test.test("explicit Bank on a stored item stashes the rest too; an unstored item still banks", function()
    local database, aria = sharedWorld()
    aria:SetCounts({ [7777] = 9 })
    aria:AddStorage(7777)
    aria:SetStorageKeep(7777, 5)
    aria:SetAction(7777, "bank")
    database.characters.aria.bank = { seenAt = 1, counts = { [7777] = 2 } }
    test.assertFalse(aria:Routes(7777).undecided == true)
    test.assertEqual(9, stashOfAll(aria:Jobs(), 7777))
    aria:SetAction(7777, nil)
    aria:RemoveStorage(7777)
    test.assertFalse(aria:Routes(7777).undecided == true, "no storage amount: Bank as before")
end)

test.test("bank overage is taken out as an errand and the Kit check says so", function()
    local database, aria = sharedWorld()
    aria:AddStorage(9001)
    aria:SetStorageKeep(9001, 10)
    aria:SetAction(9001, "vendor")
    test.assertEqual(0, #aria:Summary().overage, "bank never seen")
    database.characters.aria.bank = { seenAt = 1, counts = { [9001] = 25 } }
    test.assertEqual(15, aria:Summary().overage[1].extra)
    local take
    for _, job in ipairs(aria:Jobs().overage) do
        if job.itemID == 9001 then
            take = job
        end
    end
    test.assertEqual(15, take.shortfall)
    test.assertEqual(15, take.inBank)
    for _, job in ipairs(aria:Jobs().stillNeed) do
        test.assertFalse(job.itemID == 9001, "the overage is storage work, not a Kit shortfall")
    end
end)

test.test("bank overage with a Bank disposition (default or explicit) stays in the bank: no Take, no overage row", function()
    local database, aria = sharedWorld()
    aria:AddStorage(9002)
    aria:SetStorageKeep(9002, 10)
    database.characters.aria.bank = { seenAt = 1, counts = { [9002] = 25 } }
    local function takes()
        for _, job in ipairs(aria:Jobs().overage) do
            if job.itemID == 9002 then
                return true
            end
        end
        return false
    end
    test.assertEqual(0, #aria:Summary().overage, "default disposition is Bank")
    test.assertFalse(takes(), "no Take of the overage")
    aria:SetAction(9002, "bank")
    test.assertEqual(0, #aria:Summary().overage, "explicit Bank too")
    test.assertFalse(takes())
    aria:SetAction(9002, "vendor")
    test.assertEqual(1, #aria:Summary().overage, "a disposition that sends it elsewhere takes it out")
    test.assertTrue(takes())
end)

test.test("explicit Bank on a stored item is a minimum: bank stock over it is not overage and not red", function()
    local database, aria = sharedWorld()
    aria:AddStorage(9003)
    aria:SetStorageKeep(9003, 10)
    database.characters.aria.bank = { seenAt = 1, counts = { [9003] = 25 } }
    test.assertEqual(nil, aria:Summary().bankMinimum[9003], "unset: the keep amount stays a maximum")
    aria:SetAction(9003, "bank")
    test.assertTrue(aria:Summary().bankMinimum[9003])
    test.assertEqual(0, #aria:Summary().overage)
    local jobs = aria:Jobs()
    for _, job in ipairs(jobs.stillNeed) do
        test.assertTrue(job.itemID ~= 9003, "no Take errand for it")
    end
end)

test.test("Supply lists storage shortfalls under For my bank, sourced like any need, only once the bank is seen", function()
    local database, aria = sharedWorld()
    aria:AddStorage(9100)
    aria:SetStorageKeep(9100, 10)
    aria:SetSource(9100, "vendor")
    test.assertTrue(aria:StorageUnseen())
    test.assertEqual(0, #aria:StorageNeeds())
    database.characters.aria.bank = { seenAt = 1, counts = { [9100] = 4 } }
    test.assertFalse(aria:StorageUnseen())
    local needs = aria:StorageNeeds()
    test.assertEqual(6, needs[1].need)
    test.assertEqual("Source: Vendor", needs[1].line)
    local groups = addon.SupplyGroups.Build({}, nil, nil, nil, needs)
    test.assertEqual("For my bank", groups[1].label)
    test.assertEqual(6, groups[1].rows[1].count)
end)

-- A world where Aria carries 5 of 9300 with extras allowed and keeps 20 in
-- the bank, with `bags` of it carried.
local function storedCarryWorld(bags)
    local database, aria = sharedWorld()
    local list = database.lists[next(database.lists)]
    table.insert(list.items, { itemID = 9300, mode = "carry", count = 5, allowExtras = true, anyRank = false })
    aria:SetCounts({ [2589] = 4, [159] = 1, [9300] = bags })
    aria:AddStorage(9300)
    aria:SetStorageKeep(9300, 20)
    aria:SetAction(9300, "vendor")
    return database, aria
end

local function stashOf(jobs, itemID)
    for _, job in ipairs(jobs.leaveBehind) do
        if job.itemID == itemID and job.action == "bank" then
            return job.extra
        end
    end
    return 0
end

test.test("a stored item with extras allowed stashes what it carries above its minimum, up to keep", function()
    local database, aria = storedCarryWorld(25)
    database.characters.aria.bank = { seenAt = 1, counts = {} }
    test.assertEqual(20, stashOf(aria:Jobs(), 9300), "25 carried - 5 minimum, all 20 the bank wants")
    test.assertEqual(0, #aria:StorageNeeds(), "what is on its way to the bank covers the keep amount")
    for _, job in ipairs(aria:Jobs().leaveBehind) do
        test.assertFalse(job.itemID == 9300 and job.action == "vendor", "allowed extras are not sold")
    end
end)

test.test("a stored item under its Limit stashes its bag stock up to keep", function()
    local database, aria = sharedWorld()
    local list = database.lists[next(database.lists)]
    list.items[1].count = 10
    aria:SetCounts({ [2589] = 6, [159] = 1 })
    aria:AddStorage(2589)
    aria:SetStorageKeep(2589, 20)
    database.characters.aria.bank = { seenAt = 1, counts = { [2589] = 16 } }
    test.assertEqual(4, stashOf(aria:Jobs(), 2589), "a Limit has no minimum: 4 of the 6 top up the bank")
    test.assertEqual(0, #aria:StorageNeeds())
end)

test.test("bank overage of a stored item with extras allowed is not taken out to sit in the bags", function()
    local database, aria = storedCarryWorld(5)
    database.characters.aria.bank = { seenAt = 1, counts = { [9300] = 30 } }
    test.assertEqual(0, #aria:Summary().overage, "nothing would send it on once in the bags")
    for _, job in ipairs(aria:Jobs().stillNeed) do
        test.assertFalse(job.itemID == 9300, "no Take")
    end
end)

test.test("stashed items and stored items on no list pulse where they go", function()
    local database, aria = storedCarryWorld(25)
    aria:SetCounts({ [2589] = 0, [159] = 1, [9300] = 25, [7777] = 9 })
    aria:AddStorage(7777)
    aria:SetStorageKeep(7777, 1)
    aria:SetAction(7777, "vendor")
    database.characters.aria.bank = { seenAt = 1, counts = { [7777] = 1 } }
    test.assertTrue(aria:PulseItems("bank")[9300] ~= nil, "on its way to the bank, extras allowed or not")
    test.assertTrue(aria:PulseItems("merchant")[7777] ~= nil, "a stored item on no list sells its excess")
    test.assertEqual("stored", aria:PulseItems("bank")[9300], "every stack of it may go, not just the red ones")
end)

test.test("the keep amount is held back from Supply even before the bank has been seen", function()
    local database, aria, thrall = sharedWorld()
    thrall:SetSource(159, "from", "aria", "Aria")
    database.characters.thrall.bags = { seenAt = 1, counts = {} }
    Support.LogIn(addon, database, "thrall")
    aria:AddStorage(159)
    aria:SetStorageKeep(159, 3)
    test.assertTrue(aria:StorageUnseen())
    local row
    for _, each in ipairs(aria:SupplyRows()) do
        if each.itemID == 159 then
            row = each
        end
    end
    test.assertTrue(row ~= nil, "Thrall needs 159 from Aria")
    test.assertEqual(3, row.keep)
end)
