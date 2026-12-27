local test = require("tests.test_helper")

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua",
    "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua",
    "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Requirement.lua", "Core/ListEditing.lua",
    "Core/EditableList.lua", "Core/CarrySummary.lua", "Core/Library.lua", "Core/ActiveRequirements.lua",
    "Core/CarryState.lua", "Core/SupplyPlan.lua", "Core/BankSnapshot.lua", "Core/CharacterSnapshot.lua")
local SupplyRequests = addon.SupplyRequests

local function resolved(source, key)
    return function(itemID)
        local choice = (source or {})[itemID]
        if choice == nil then
            return {}
        end
        return { source = choice, sourceCharacter = key }
    end
end

local function build(options)
    options.now = options.now or 100
    options.stock = options.stock or function()
        return 0
    end
    return SupplyRequests.Build(options)
end

test.test("a Craft on or From need becomes a request: minimum less bags and bank", function()
    local requests = build({
        requirements = { [10] = { min = 20 }, [11] = { min = 8 } },
        stock = function(itemID)
            return itemID == 10 and 12 or 0
        end,
        routes = function(itemID)
            return itemID == 10 and { source = "from", sourceCharacter = "alfred" }
                or { source = "craftedOn", sourceCharacter = "bram" }
        end,
    })
    test.assertEqual(8, requests.alfred[10].count)
    test.assertEqual("from", requests.alfred[10].kind)
    test.assertEqual(0, requests.alfred[10].storage)
    test.assertEqual(100, requests.alfred[10].at)
    test.assertEqual(8, requests.bram[11].count)
    test.assertEqual("craft", requests.bram[11].kind)
end)

test.test("met needs, other sources and forgotten suppliers are left out", function()
    local requests = build({
        requirements = { [10] = { min = 5 }, [11] = { min = 5 }, [12] = { min = 5 }, [13] = { min = 5 } },
        stock = function(itemID)
            return itemID == 10 and 5 or 0
        end,
        routes = function(itemID)
            if itemID == 11 then
                return { source = "vendor" }
            elseif itemID == 12 then
                return { sourceForgotten = true, sourceCharacter = "gone" }
            elseif itemID == 13 then
                return {}
            end
            return { source = "from", sourceCharacter = "alfred" }
        end,
    })
    test.assertEqual(nil, next(requests))
end)

test.test("a storage need adds its part, and asks alone for an item no list carries", function()
    local requests = build({
        requirements = { [10] = { min = 20 } },
        stock = function(itemID)
            return itemID == 10 and 15 or 0
        end,
        storageNeeds = { { itemID = 10, need = 7 }, { itemID = 30, need = 4 } },
        routes = function()
            return { source = "from", sourceCharacter = "alfred" }
        end,
    })
    test.assertEqual(12, requests.alfred[10].count, "5 for the kit and 7 for the bank")
    test.assertEqual(7, requests.alfred[10].storage)
    test.assertEqual(4, requests.alfred[30].count)
    test.assertEqual(4, requests.alfred[30].storage)
end)

test.test("changing an item's source moves the request to the new supplier", function()
    local options = {
        requirements = { [10] = { min = 5 } },
        routes = resolved({ [10] = "from" }, "alfred"),
    }
    test.assertTrue(build(options).alfred ~= nil)
    options.routes = resolved({ [10] = "from" }, "bram")
    local moved = build(options)
    test.assertEqual(nil, moved.alfred)
    test.assertEqual(5, moved.bram[10].count)
end)

test.test("Same ignores the time, and an unchanged ask keeps its time", function()
    local options = {
        requirements = { [10] = { min = 5 } },
        routes = resolved({ [10] = "from" }, "alfred"),
        now = 100,
    }
    local first = build(options)
    options.now, options.previous = 500, first
    local second = build(options)
    test.assertEqual(100, second.alfred[10].at, "unchanged keeps its time")
    test.assertTrue(SupplyRequests.Same(first, second))
    options.requirements = { [10] = { min = 6 } }
    local third = build(options)
    test.assertEqual(500, third.alfred[10].at, "a changed ask is stamped anew")
    test.assertFalse(SupplyRequests.Same(first, third))
    local fourth = build({ requirements = {}, routes = resolved() })
    test.assertFalse(SupplyRequests.Same(first, fourth), "a dropped item differs")
    test.assertFalse(SupplyRequests.Same(fourth, first), "an added item differs")
    test.assertTrue(SupplyRequests.Same(nil, {}))
end)

test.test("repair keeps whole well-formed requests and drops the rest", function()
    local repaired = SupplyRequests.Repair({
        alfred = {
            [10] = { count = 5, kind = "from", storage = 2, at = 9 },
            [11] = { count = 0, kind = "from", at = 9 },
            [12] = { count = 3, kind = "teleport", at = 9 },
            [13] = { count = 3, kind = "craft", at = "now" },
            [14] = { count = 3, kind = "craft", at = 4 },
            [-1] = { count = 3, kind = "craft", at = 4 },
            [15] = { count = 1.5, kind = "craft", at = 4 },
            [16] = { count = 3, kind = "craft", storage = -1, at = 4 },
        },
        [7] = { [10] = { count = 1, kind = "from", at = 1 } },
        bram = "x",
        empty = { [10] = { count = 0, kind = "from", at = 1 } },
    })
    test.assertEqual(2, repaired.alfred[10].storage)
    test.assertEqual(0, repaired.alfred[14].storage, "a missing storage part reads 0")
    local count = 0
    for _ in pairs(repaired.alfred) do
        count = count + 1
    end
    test.assertEqual(2, count)
    test.assertEqual(nil, repaired[7])
    test.assertEqual(nil, repaired.bram)
    test.assertEqual(nil, repaired.empty)
    test.assertEqual(nil, next(SupplyRequests.Repair("junk")))
    test.assertEqual(nil, next(SupplyRequests.Repair(nil)))
end)

test.test("requests are repaired on load, new characters start empty, rekey and forget follow", function()
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    test.assertEqual(nil, next(database.characters.aria.requests))
    local record = database.characters.aria
    record.requests = { thrall = { [10] = { count = 2, kind = "from", at = 1 } } }
    SupplyRequests.Rekey(record, "thrall", "thrall box")
    test.assertEqual(2, record.requests["thrall box"][10].count)
    test.assertEqual(nil, record.requests.thrall)
    SupplyRequests.Forget(record, "thrall box")
    test.assertEqual(nil, next(record.requests))
end)

test.test("rekey merges into requests already under the new key, the new key winning per item", function()
    local record = { requests = {
        thrall = { [10] = { count = 2, kind = "from", at = 1 }, [11] = { count = 4, kind = "craft", at = 1 } },
        ["thrall box"] = { [10] = { count = 7, kind = "from", at = 2 } },
    } }
    SupplyRequests.Rekey(record, "thrall", "thrall box")
    test.assertEqual(nil, record.requests.thrall, "nothing left under the old key")
    test.assertEqual(7, record.requests["thrall box"][10].count, "the new key wins")
    test.assertEqual(4, record.requests["thrall box"][11].count, "the old key's other items move over")
end)

-- A world with Aria needing Linen (min 20) From Thrall, with 5 in the bags.
local function requesterWorld()
    local database = addon.Persistence.NewDatabase()
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.thrall = addon.Persistence.NewCharacter("Thrall")
    local library = addon.Library.Create(database)
    local record = database.characters.aria
    table.insert(record.characterList, { itemID = 100, mode = "carry", count = 20, allowExtras = false,
        anyRank = false })
    addon.Profiles.SetChecked(record, "custom", "character", true)
    local now = 1000
    local state = addon.CarryState.Create({ base = record.characterList, library = library,
        characterKey = "aria", characterName = "Aria", clock = function()
            return now
        end })
    return database, state, function(value)
        now = value
    end
end

test.test("the logged-in character saves its requests when its needs recompute", function()
    local database, aria, setNow = requesterWorld()
    aria:SetCounts({ [100] = 5 })
    test.assertEqual(nil, next(database.characters.aria.requests), "no supplier: no request")
    aria:SetSource(100, "from", "thrall", "Thrall")
    local request = database.characters.aria.requests.thrall[100]
    test.assertEqual(15, request.count)
    test.assertEqual("from", request.kind)
    test.assertEqual(1000, request.at)
    setNow(2000)
    aria:Changed()
    test.assertEqual(1000, database.characters.aria.requests.thrall[100].at, "unchanged ask is not rewritten")
    aria:SetCounts({ [100] = 8 })
    test.assertEqual(12, database.characters.aria.requests.thrall[100].count)
    test.assertEqual(2000, database.characters.aria.requests.thrall[100].at)
    aria:SetCounts({ [100] = 20 })
    test.assertEqual(nil, next(database.characters.aria.requests), "a met need drops off")
    test.assertEqual(nil, next(database.characters.thrall.requests), "never writes another character's requests")
end)

test.test("a request moves with the source, and a state without a clock or bag count saves none", function()
    local database, aria = requesterWorld()
    aria:SetCounts({})
    aria:SetSource(100, "from", "thrall", "Thrall")
    aria:SetSource(100, "craft", "thrall", "Thrall")
    test.assertEqual("craft", database.characters.aria.requests.thrall[100].kind)
    aria:SetSource(100, "vendor")
    test.assertEqual(nil, next(database.characters.aria.requests))
    local record = database.characters.aria
    local quiet = addon.CarryState.Create({ base = record.characterList, library = addon.Library.Create(database),
        characterKey = "aria" })
    quiet:SetSource(100, "from", "thrall", "Thrall")
    quiet:SetCounts({})
    test.assertEqual(nil, next(record.requests), "no clock")
    local early, state = requesterWorld()
    state:SetSource(100, "from", "thrall", "Thrall")
    test.assertEqual(nil, next(early.characters.aria.requests), "bags not counted yet: nothing saved")
end)

test.test("Record puts sent items in transit up to the open request, less what is already there", function()
    local incoming = {}
    local requests = { [10] = { count = 20 }, [11] = { count = 5 } }
    local recorded = SupplyRequests.Record(incoming, requests, { [10] = 12, [11] = 9, [12] = 3 }, "alfred", 100)
    test.assertEqual(12, recorded[10])
    test.assertEqual(5, recorded[11], "capped at the open request")
    test.assertEqual(nil, recorded[12], "nobody asked for it: a Mail extra")
    test.assertEqual(12, SupplyRequests.InTransit(incoming, 10, "alfred"))
    recorded = SupplyRequests.Record(incoming, requests, { [10] = 30 }, "alfred", 200)
    test.assertEqual(8, recorded[10], "20 asked less the 12 already in the mail")
    test.assertEqual(0, SupplyRequests.InTransit(incoming, 10, "bram"), "per supplier")
    test.assertEqual(20, SupplyRequests.InTransit(incoming, 10), "from anyone")
    test.assertEqual(0, #(function()
        local none = {}
        SupplyRequests.Record(none, nil, { [10] = 5 }, "alfred", 1)
        return none
    end)(), "no request: nothing recorded")
end)

test.test("in transit expires after 30 days, and no longer counts past that", function()
    local day = 86400
    test.assertEqual(30 * day, SupplyRequests.EXPIRY_SECONDS)
    local incoming = { { itemID = 10, count = 4, from = "alfred", sentAt = 0 },
        { itemID = 10, count = 6, from = "alfred", sentAt = 20 * day } }
    test.assertEqual(10, SupplyRequests.InTransit(incoming, 10, "alfred", 30 * day), "exactly 30 days still counts")
    test.assertEqual(6, SupplyRequests.InTransit(incoming, 10, "alfred", 30 * day + 1), "the first is past its lifetime")
    test.assertEqual(0, SupplyRequests.Expire(incoming, 30 * day))
    test.assertEqual(1, SupplyRequests.Expire(incoming, 30 * day + 1))
    test.assertEqual(1, #incoming)
    test.assertEqual(6, incoming[1].count)
end)

test.test("incoming is repaired, and rekey and forget follow it", function()
    local repaired = SupplyRequests.RepairIncoming({
        { itemID = 10, count = 4, from = "alfred", sentAt = 50 },
        { itemID = 10, count = 4, from = "alfred", sentAt = 20 },
        { itemID = 0, count = 4, from = "alfred", sentAt = 1 },
        { itemID = 10, count = 0, from = "alfred", sentAt = 1 },
        { itemID = 10, count = 4, from = 7, sentAt = 1 },
        { itemID = 10, count = 4, from = "alfred", sentAt = "x" },
        "junk",
    })
    test.assertEqual(2, #repaired)
    test.assertEqual(20, repaired[1].sentAt, "oldest first")
    test.assertEqual(0, #SupplyRequests.RepairIncoming(nil))
    local record = { incoming = { { itemID = 10, count = 4, from = "alfred", sentAt = 1 },
        { itemID = 10, count = 2, from = "bram", sentAt = 2 } } }
    SupplyRequests.Rekey(record, "alfred", "alfred box")
    test.assertEqual("alfred box", record.incoming[1].from)
    SupplyRequests.Forget(record, "alfred box")
    test.assertEqual(1, #record.incoming)
    test.assertEqual("bram", record.incoming[1].from)
    local fresh = addon.Persistence.NewCharacter("Aria")
    test.assertEqual(0, #fresh.incoming)
end)

-- Alfred (playing) supplies Aria, who asked for 20 Linen (item 100).
local function supplierWorld()
    local database = addon.Persistence.NewDatabase()
    database.characters.alfred = addon.Persistence.NewCharacter("Alfred")
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.aria.requests = { alfred = { [100] = { count = 20, kind = "from", storage = 0, at = 50 } } }
    local library = addon.Library.Create(database)
    local now = 1000
    local state = addon.CarryState.Create({ base = database.characters.alfred.characterList, library = library,
        characterKey = "alfred", characterName = "Alfred", clock = function()
            return now
        end })
    state:SetCounts({ [100] = 30 })
    return database, state, function(value)
        now = value
    end
end

test.test("a sent letter puts the requested items in transit for the requester and out of Supply", function()
    local database, alfred = supplierWorld()
    test.assertEqual(20, alfred:SupplyRows()[1].need)
    local recorded = alfred:RecordSent("aria", { [100] = 12, [200] = 5 })
    test.assertEqual(12, recorded[100])
    test.assertEqual(nil, recorded[200])
    test.assertEqual(12, database.characters.aria.incoming[1].count)
    test.assertEqual("alfred", database.characters.aria.incoming[1].from)
    test.assertEqual(1000, database.characters.aria.incoming[1].sentAt)
    test.assertEqual(8, alfred:SupplyRows()[1].need, "no double send: 20 asked less 12 in the mail")
    alfred:RecordSent("aria", { [100] = 50 })
    test.assertEqual(0, #alfred:SupplyRows(), "everything asked is in the mail")
    test.assertEqual("no recipient", select(2, alfred:RecordSent("alfred", { [100] = 1 })))
    test.assertEqual("unknown character", select(2, alfred:RecordSent("nobody", { [100] = 1 })))
end)

test.test("Supply asks again once the mail is past its 30 days", function()
    local _, alfred, setNow = supplierWorld()
    alfred:RecordSent("aria", { [100] = 20 })
    test.assertEqual(0, #alfred:SupplyRows())
    setNow(1000 + SupplyRequests.EXPIRY_SECONDS + 1)
    test.assertEqual(20, alfred:SupplyRows()[1].need)
end)

test.test("Take removes items from what is in the mail, oldest first; Mail lists senders", function()
    local incoming = { { itemID = 10, count = 4, from = "alfred", sentAt = 1 },
        { itemID = 10, count = 6, from = "bram", sentAt = 2 }, { itemID = 11, count = 2, from = "alfred", sentAt = 3 } }
    local mail = SupplyRequests.Mail(incoming, 10)
    test.assertEqual(10, mail.count)
    test.assertEqual("alfred,bram", table.concat(mail.from, ","))
    test.assertEqual(nil, SupplyRequests.Mail(incoming, 99))
    test.assertEqual(6, SupplyRequests.Take(incoming, 10, 6), "all 4 of the oldest, then 2 of the next")
    test.assertEqual(2, #incoming)
    test.assertEqual(4, incoming[1].count)
    test.assertEqual("bram", incoming[1].from)
    test.assertEqual(4, SupplyRequests.Take(incoming, 10, 9), "only what is there comes off")
    test.assertEqual(1, #incoming)
end)

-- Aria (playing) needs 20 of item 100 From Alfred and has 5; 12 are in the mail.
local function mailWorld(inMail)
    local database, aria, setNow = requesterWorld()
    local record = database.characters.aria
    database.characters.alfred = addon.Persistence.NewCharacter("Alfred")
    aria:SetCounts({ [100] = 5 })
    aria:SetSource(100, "from", "alfred", "Alfred")
    record.incoming = { { itemID = 100, count = inMail, from = "alfred", sentAt = 900 } }
    aria:Changed()
    return database, aria, setNow
end

local function needOf(state, itemID)
    for _, item in ipairs(state:Summary().stillNeed) do
        if item.itemID == itemID then
            return item
        end
    end
end

test.test("the Kit check keeps the need short but marks what is in the mail, and errands leave it out", function()
    local _, aria = mailWorld(12)
    local item = needOf(aria, 100)
    test.assertEqual(5, item.have, "in the mail is not carried")
    test.assertEqual(20, item.need)
    test.assertEqual(12, item.inMail.count)
    test.assertEqual("Alfred", item.inMail.from[1])
    test.assertEqual(1, aria:Summary().short, "the Kit is not ready")
    test.assertEqual(3, aria:Jobs().stillNeed[1].shortfall, "20 - 5 carried - 12 in the mail")
    local full = select(2, mailWorld(15))
    test.assertEqual(0, full:Jobs().stillNeed[1].shortfall, "fully covered: nothing to buy or craft")
    test.assertEqual(1, full:Summary().short)
    local over = select(2, mailWorld(40))
    test.assertEqual(0, over:Jobs().stillNeed[1].shortfall, "never negative")
end)

test.test("taking items at the mailbox clears them from the mail, oldest first", function()
    local database, aria, setNow = mailWorld(12)
    local record = database.characters.aria
    table.insert(record.incoming, { itemID = 100, count = 3, from = "alfred", sentAt = 950 })
    aria:SetCounts({ [100] = 6 })
    test.assertEqual(14, SupplyRequests.InTransit(record.incoming, 100), "mailbox closed: only the excess over the need goes")
    aria:SetMailboxOpen(true)
    aria:SetCounts({ [100] = 11 })
    test.assertEqual(9, SupplyRequests.InTransit(record.incoming, 100), "5 taken off the oldest letter")
    test.assertEqual(900, record.incoming[1].sentAt)
    test.assertEqual(6, record.incoming[1].count)
    aria:SetCounts({ [100] = 9 })
    test.assertEqual(9, SupplyRequests.InTransit(record.incoming, 100), "a fall takes nothing off")
    aria:SetMailboxOpen(false)
    setNow(1000 + addon.CarryState.MAILBOX_GRACE_SECONDS + 1)
    aria:SetCounts({ [100] = 10 })
    test.assertEqual(9, SupplyRequests.InTransit(record.incoming, 100), "closed again: nothing taken")
end)

test.test("a missed pickup clears once the need is met", function()
    local database, aria = mailWorld(12)
    aria:SetCounts({ [100] = 20 })
    test.assertEqual(0, #database.characters.aria.incoming, "the live count covers the need")
end)

test.test("a missed partial pickup trims what is in the mail to the live need, oldest letters first", function()
    local database, aria = mailWorld(12)
    local record = database.characters.aria
    table.insert(record.incoming, { itemID = 100, count = 3, from = "alfred", sentAt = 950 })
    aria:SetCounts({ [100] = 17 })
    test.assertEqual(3, SupplyRequests.InTransit(record.incoming, 100), "no more in the mail than the 3 still lacked")
    test.assertEqual(1, #record.incoming)
    test.assertEqual(950, record.incoming[1].sentAt, "the excess came off the oldest letter")
    test.assertEqual(3, needOf(aria, 100).inMail.count)
    aria:SetCounts({ [100] = 18 })
    test.assertEqual(2, SupplyRequests.InTransit(record.incoming, 100), "trimmed again as the need falls")
end)

test.test("a pickup in the bag scan just after the mailbox closes still comes off the mail", function()
    local database, aria, setNow = mailWorld(12)
    local record = database.characters.aria
    aria:SetMailboxOpen(true)
    aria:SetMailboxOpen(false)
    aria:SetCounts({ [100] = 17 })
    test.assertEqual(0, #record.incoming, "the 12 taken count as picked up")
    test.assertEqual(3, aria:Jobs().stillNeed[1].shortfall, "the real shortfall shows")
    test.assertEqual(3, record.requests.alfred[100].count)
    record.incoming = { { itemID = 100, count = 3, from = "alfred", sentAt = 900 } }
    aria:SetMailboxOpen(true)
    aria:SetMailboxOpen(false)
    setNow(1000 + addon.CarryState.MAILBOX_GRACE_SECONDS + 1)
    aria:SetCounts({ [100] = 18 })
    test.assertEqual(2, SupplyRequests.InTransit(record.incoming, 100), "long after closing a rise is not a pickup")
end)

test.test("the requester drops mail older than 30 days when its needs recompute", function()
    local database, aria, setNow = mailWorld(12)
    local record = database.characters.aria
    setNow(900 + SupplyRequests.EXPIRY_SECONDS)
    aria:Changed()
    test.assertEqual(1, #record.incoming, "exactly 30 days is still in the mail")
    setNow(900 + SupplyRequests.EXPIRY_SECONDS + 1)
    aria:Changed()
    test.assertEqual(0, #record.incoming)
    test.assertEqual(nil, needOf(aria, 100).inMail)
end)

test.test("For Storage need rows show what is in the mail, and their errands leave it out", function()
    local database, aria = mailWorld(12)
    local record = database.characters.aria
    record.bank = { seenAt = 1, counts = { [300] = 2 } }
    aria:AddStorage(300)
    aria:SetStorageKeep(300, 10)
    aria:SetSource(300, "from", "alfred", "Alfred")
    aria:AddStorage(100)
    aria:SetStorageKeep(100, 10)
    record.incoming = { { itemID = 100, count = 20, from = "alfred", sentAt = 900 },
        { itemID = 300, count = 8, from = "alfred", sentAt = 950 } }
    aria:Changed()
    test.assertEqual(20, SupplyRequests.InTransit(record.incoming, 100), "15 for the kit and 5 of the bank's 10")
    local rows = {}
    for _, row in ipairs(aria:ForStorage()) do
        rows[row.itemID] = row
    end
    test.assertEqual(8, rows[300].need, "in the mail is not in the bank yet")
    test.assertEqual(8, rows[300].inMail.count, "a storage-only item's mail is all for the bank")
    test.assertEqual("Alfred", rows[300].inMail.from[1])
    test.assertEqual(10, rows[100].need)
    test.assertEqual(5, rows[100].inMail.count, "the kit's 15 come first, the other 5 go to the bank")
    local storage = {}
    for _, job in ipairs(aria:Jobs().storage) do
        storage[job.itemID] = job.shortfall
    end
    test.assertEqual(0, storage[300], "nothing to buy for storage: it is all in the mail")
    test.assertEqual(5, storage[100])
end)

test.test("mail for the Kit leaves the bank stock for storage: no storage need when both are covered", function()
    local database, aria = mailWorld(15)
    local record = database.characters.aria
    record.bank = { seenAt = 1, counts = { [100] = 10 } }
    aria:AddStorage(100)
    aria:SetStorageKeep(100, 10)
    aria:Changed()
    test.assertEqual(0, #aria:StorageNeeds(), "the 15 in the mail cover the Kit; the bank's 10 stay kept")
    test.assertEqual(0, aria:Jobs().stillNeed[1].shortfall)
    test.assertEqual(0, #aria:Jobs().storage, "nothing bought for storage")
    test.assertEqual(15, SupplyRequests.InTransit(record.incoming, 100), "the mail is still owed")
    record.incoming = { { itemID = 100, count = 5, from = "alfred", sentAt = 900 } }
    aria:Changed()
    test.assertEqual(10, aria:StorageNeeds()[1].need, "the Kit draws the 10 the mail leaves short")
end)

test.test("a request credits the mail once: the supplier takes off its own letters", function()
    local database, aria = mailWorld(5)
    local record = database.characters.aria
    record.bank = { seenAt = 1, counts = { [100] = 15 } }
    aria:AddStorage(100)
    aria:SetStorageKeep(100, 10)
    aria:Changed()
    test.assertEqual(5, aria:StorageNeeds()[1].need, "errands: the Kit takes its mail first")
    test.assertEqual(10, record.requests.alfred[100].count,
        "30 wanted, 20 held: the 10 asked, of which Alfred's 5 in the mail come off on his side")
    local alfred = addon.CarryState.Create({ base = database.characters.alfred.characterList,
        library = addon.Library.Create(database), characterKey = "alfred", characterName = "Alfred",
        clock = function()
            return 1000
        end })
    alfred:SetCounts({ [100] = 30 })
    test.assertEqual(5, alfred:SupplyRows()[1].need, "Alfred takes his 5 off once: 10 asked less 5 in the mail")
end)

local function supplierState(database, key, name, now)
    local state = addon.CarryState.Create({ base = database.characters[key].characterList,
        library = addon.Library.Create(database), characterKey = key, characterName = name,
        clock = function()
            return now()
        end })
    state:SetCounts({ [100] = 30 })
    return state
end

test.test("a changed source asks the new supplier for the whole need; each takes off only its own mail", function()
    local database, aria, setNow = mailWorld(12)
    local record = database.characters.aria
    database.characters.bram = addon.Persistence.NewCharacter("Bram")
    test.assertEqual(15, record.requests.alfred[100].count, "the old supplier: 20 - 5, its own mail counted by it")
    aria:SetSource(100, "from", "bram", "Bram")
    test.assertEqual(nil, record.requests.alfred, "nothing more asked of the old supplier")
    test.assertEqual(15, record.requests.bram[100].count, "the whole 15 short: Alfred's mail is not taken off")
    test.assertEqual(12, SupplyRequests.InTransit(record.incoming, 100), "Alfred's letter is still on its way")
    local now = 1000
    local bram = supplierState(database, "bram", "Bram", function()
        return now
    end)
    test.assertEqual(15, bram:SupplyRows()[1].need, "Bram sent nothing, so he sees all 15")
    now = 900 + SupplyRequests.EXPIRY_SECONDS + 1
    setNow(now)
    test.assertEqual(15, bram:SupplyRows()[1].need, "still all 15 once Alfred's letter has expired")
end)

test.test("with the bank open, the live-need trim waits for coherent counts", function()
    local database, aria = mailWorld(12)
    local record = database.characters.aria
    aria:SetBankOpen(true)
    aria:SetCounts({ [100] = 20 })
    test.assertEqual(12, SupplyRequests.InTransit(record.incoming, 100), "a bag count mid-move trims nothing")
    aria:SetCounts({ [100] = 5 })
    aria:SetBankOpen(false)
    test.assertEqual(12, SupplyRequests.InTransit(record.incoming, 100), "closed on the true count: still owed")
    aria:SetBankOpen(true)
    aria:SetCounts({ [100] = 18 })
    aria:SetBankOpen(false)
    test.assertEqual(2, SupplyRequests.InTransit(record.incoming, 100), "closing trims to the live need")
end)

test.test("closing the bank with a bag rescan pending trims nothing until the rescan's counts", function()
    local database, aria = mailWorld(12)
    local record = database.characters.aria
    local pending = false
    aria:SetBagScanPending(function()
        return pending
    end)
    aria:SetBankOpen(true)
    aria:SetCounts({ [100] = 18 })
    pending = true
    aria:SetBankOpen(false)
    test.assertEqual(12, SupplyRequests.InTransit(record.incoming, 100), "stale bag counts trim nothing")
    aria:Changed()
    test.assertEqual(12, SupplyRequests.InTransit(record.incoming, 100), "nor does any save before the rescan")
    pending = false
    aria:SetCounts({ [100] = 5 })
    test.assertEqual(12, SupplyRequests.InTransit(record.incoming, 100), "the deposit left 15 short: still owed")
    aria:SetCounts({ [100] = 18 })
    test.assertEqual(2, SupplyRequests.InTransit(record.incoming, 100), "a fresh count trims to the live need")
end)

test.test("saving requests works out the own requirements once and each kind of storage need once per change", function()
    local _, aria = mailWorld(12)
    local calls = { own = 0, storage = 0 }
    local State = getmetatable(aria).__index
    aria.OwnRequirements = function(self)
        calls.own = calls.own + 1
        return State.OwnRequirements(self)
    end
    local gross = 0
    aria.StorageNeeds = function(self, asked)
        calls.storage = calls.storage + 1
        if asked then
            gross = gross + 1
        end
        return State.StorageNeeds(self, asked)
    end
    local baseline = { own = 0, storage = 0 }
    aria:Summary()
    baseline.own, baseline.storage = calls.own, calls.storage
    calls.own, calls.storage = 0, 0
    aria:SaveRequests()
    test.assertEqual(2, calls.storage, "once for the trim and once for the requests")
    test.assertEqual(1, gross, "the requests' storage needs leave the mail out")
    test.assertEqual(1, calls.own - baseline.own, "once, besides what one Summary needs")
end)

local HOUR = SupplyRequests.MAIL_DELAY_SECONDS

local function mailEntries()
    return { { itemID = 10, count = 8, from = "alfred", sentAt = 0 },
        { itemID = 10, count = 4, from = "alfred", sentAt = 100 } }
end

test.test("Reconcile keeps what a visible letter from the sender still holds", function()
    local incoming = mailEntries()
    test.assertEqual(0, SupplyRequests.Reconcile(incoming, { alfred = { [10] = 12 } }, 200, HOUR))
    test.assertEqual(12, SupplyRequests.InTransit(incoming, 10, "alfred"))
end)

test.test("Reconcile drops what was taken: no letter from the sender past the mail delay", function()
    local incoming = mailEntries()
    test.assertEqual(12, SupplyRequests.Reconcile(incoming, {}, 100 + HOUR, HOUR))
    test.assertEqual(0, #incoming)
    incoming = mailEntries()
    test.assertEqual(8, SupplyRequests.Reconcile(incoming, { alfred = {} }, HOUR, HOUR),
        "the sender's letter holds none of it: only the entry past the delay comes off")
    test.assertEqual(4, SupplyRequests.InTransit(incoming, 10, "alfred"))
end)

test.test("Reconcile: an older letter from the sender that holds none of it does not clear a newer entry", function()
    local incoming = { { itemID = 10, count = 12, from = "alfred", sentAt = 100 } }
    test.assertEqual(0, SupplyRequests.Reconcile(incoming, { alfred = {} }, 200, HOUR),
        "the newer letter may still be in flight")
    test.assertEqual(12, SupplyRequests.InTransit(incoming, 10, "alfred"))
    test.assertEqual(0, SupplyRequests.Reconcile(incoming, { alfred = { [20] = 3 } }, 200, HOUR),
        "a letter with other items does not prove this one arrived")
    test.assertEqual(12, SupplyRequests.InTransit(incoming, 10, "alfred"))
end)

test.test("Reconcile trims a partial pickup down to what the letters hold, oldest first", function()
    local incoming = mailEntries()
    test.assertEqual(7, SupplyRequests.Reconcile(incoming, { alfred = { [10] = 5 } }, 200, HOUR))
    test.assertEqual(5, SupplyRequests.InTransit(incoming, 10, "alfred"))
    test.assertEqual(1, incoming[1].count, "the 7 came off the oldest letter")
    test.assertEqual(4, incoming[2].count, "the newer letter is untouched")
end)

test.test("Reconcile leaves a young entry with no visible letter: it is still in flight", function()
    local incoming = mailEntries()
    test.assertEqual(8, SupplyRequests.Reconcile(incoming, {}, HOUR, HOUR), "only the hour-old entry is judged")
    test.assertEqual(1, #incoming)
    test.assertEqual(4, incoming[1].count)
    test.assertEqual(100, incoming[1].sentAt)
end)

test.test("Reconcile ignores letters from unknown senders and judges each sender on its own", function()
    local incoming = mailEntries()
    table.insert(incoming, { itemID = 10, count = 3, from = "bram", sentAt = 150 })
    test.assertEqual(0, SupplyRequests.Reconcile(incoming, { stranger = { [10] = 50 }, alfred = { [10] = 12 } },
        200, HOUR), "bram is young and unseen; a stranger's letter counts for nobody")
    test.assertEqual(3, SupplyRequests.InTransit(incoming, 10, "bram"))
    test.assertEqual(3, SupplyRequests.Reconcile(incoming, { alfred = { [10] = 12 } }, 150 + HOUR, HOUR),
        "alfred's letter does not cover bram's")
    test.assertEqual(12, SupplyRequests.InTransit(incoming, 10))
end)

test.test("opening the mailbox matches the requester's in the mail to the inbox and redraws", function()
    local database, aria, setNow = mailWorld(12)
    local record = database.characters.aria
    local redraws = 0
    aria:OnChange(function()
        redraws = redraws + 1
    end)
    test.assertEqual(0, aria:ReconcileInbox({}), "sent at 900, now 1000: still in flight")
    test.assertEqual(0, redraws)
    setNow(900 + HOUR)
    test.assertEqual(12, aria:ReconcileInbox({}))
    test.assertEqual(0, #record.incoming)
    test.assertEqual(nil, needOf(aria, 100).inMail, "no longer in the mail")
    test.assertTrue(redraws > 0)
end)
