local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon("Core/Profiles.lua", "Core/Ignores.lua", "Core/RowRoutes.lua", "Core/CharacterRoutes.lua",
    "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/StorageList.lua",
    "Core/SupplyRequests.lua", "Core/Persistence.lua", "Core/Requirement.lua", "Core/ListEditing.lua",
    "Core/EditableList.lua", "Core/CarrySummary.lua", "Core/Library.lua", "Core/ActiveRequirements.lua",
    "Core/CarryState.lua", "Core/SupplyPlan.lua", "Core/BankSnapshot.lua", "Core/CharacterSnapshot.lua",
    "Core/ErrandPlan.lua", "Adapters/MailWatcher.lua")

-- Alfred (playing) supplies Aria, who asked for 20 of item 100.
local function world(options)
    options = options or {}
    local database = addon.Persistence.NewDatabase()
    database.characters.alfred = addon.Persistence.NewCharacter("Alfred")
    database.characters.aria = addon.Persistence.NewCharacter("Aria")
    database.characters.aria.requests = { alfred = { [100] = { count = 20, kind = "from", storage = 0, at = 50 } } }
    local library = addon.Library.Create(database)
    local state = addon.CarryState.Create({ base = database.characters.alfred.characterList, library = library,
        characterKey = "alfred", characterName = options.characterName or "Alfred", clock = function()
            return 1000
        end })
    state:SetCounts({ [100] = 30 })
    local environment = FakeFrames.install({
        SendMail = function() end,
        hooksecurefunc = function(name, hook)
            if name == "SendMail" then
                options.hook = hook
            end
        end,
    })
    if options.noHook then
        environment.hooksecurefunc = nil
    end
    local letter = { [100] = 12, [200] = 4 }
    local watcher = addon.MailWatcher.Create({ environment = environment, state = state, letterItems = function()
        return letter
    end })
    return database, watcher, options, letter
end

test.test("a successful send records the requested items in transit for the recipient", function()
    local database, watcher, options = world()
    test.assertTrue(watcher:Start())
    options.hook("Aria", "subject", "body")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    test.assertEqual(12, database.characters.aria.incoming[1].count)
    test.assertEqual(1, #database.characters.aria.incoming, "the Mail extra beyond the request is not recorded")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    test.assertEqual(1, #database.characters.aria.incoming, "the snapshot is used once")
end)

test.test("a failed send or a letter to someone unknown records nothing", function()
    local database, watcher, options = world()
    watcher:Start()
    options.hook("Aria")
    watcher:OnEvent("MAIL_FAILED")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    options.hook("Stranger")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    options.hook("Alfred")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    test.assertEqual(0, #database.characters.aria.incoming)
end)

test.test("closing the mailbox before the send succeeds still records the letter", function()
    local database, watcher, options = world()
    watcher:Start()
    options.hook("Aria")
    watcher:OnEvent("MAIL_CLOSED")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    test.assertEqual(12, database.characters.aria.incoming[1].count)
end)

test.test("a letter whose send never answers is dropped after the timeout", function()
    local database, watcher, options = world()
    local timers = {}
    watcher.environment.C_Timer = { After = function(seconds, callback)
        table.insert(timers, { seconds = seconds, callback = callback })
    end }
    watcher:Start()
    options.hook("Aria")
    test.assertEqual(addon.MailWatcher.TIMEOUT_SECONDS, timers[1].seconds)
    timers[1].callback()
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    test.assertEqual(0, #database.characters.aria.incoming)
    test.assertEqual(1, watcher.counts.discarded)
    options.hook("Aria")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    options.hook("Aria")
    timers[1].callback()
    test.assertTrue(watcher.snapshot ~= nil, "an older timer leaves a newer letter alone")
end)

test.test("a second SendMail before the first letter's result keeps the first letter", function()
    local database, watcher, options = world()
    database.characters.bram = addon.Persistence.NewCharacter("Bram")
    database.characters.bram.requests = { alfred = { [100] = { count = 5, kind = "from", storage = 0, at = 50 } } }
    watcher:Start()
    options.hook("Aria")
    options.hook("Bram")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    test.assertEqual(12, database.characters.aria.incoming[1].count, "the first letter's recipient and items")
    test.assertEqual(nil, database.characters.bram.incoming[1], "the ignored call records nothing")
    test.assertEqual(1, watcher.counts.snapshots)
end)

test.test("a cross-realm name typed in another case still resolves", function()
    local database, watcher, options = world({ characterName = "Alfred-Realm" })
    database.characters.aria.fullName = "Aria-Realm"
    watcher:Start()
    options.hook("aria-realm")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    test.assertEqual(1, #database.characters.aria.incoming)
    options.hook("Aria")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    test.assertEqual(2, #database.characters.aria.incoming, "the same-realm short name still resolves")
    test.assertEqual(8, database.characters.aria.incoming[2].count, "20 asked less the 12 already sent")
end)

test.test("a letter to the requester by another spelling of the name still counts", function()
    local database, watcher, options = world()
    watcher:Start()
    options.hook("aria")
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    test.assertEqual(1, #database.characters.aria.incoming)
end)

test.test("a client without hooksecurefunc or SendMail records nothing and says so in the probe", function()
    local database, watcher = world({ noHook = true })
    test.assertFalse(watcher:Start())
    watcher:OnEvent("MAIL_SEND_SUCCESS")
    test.assertEqual(0, #database.characters.aria.incoming)
    test.assertTrue(watcher:ProbeLines()[1]:find("missing", 1, true) ~= nil)
end)

test.test("the mail probe reports whether SendMail and its events exist", function()
    local probes = test.newAddon("Adapters/Probes.lua")
    local lines = probes.Probes.Mail({ SendMail = function() end, C_EventUtils = {
        IsEventValid = function(event)
            return event ~= "MAIL_FAILED"
        end } })
    test.assertTrue(lines[1]:find("SendMail yes", 1, true) ~= nil, lines[1])
    test.assertTrue(lines[1]:find("hooksecurefunc missing", 1, true) ~= nil, lines[1])
    test.assertTrue(lines[2]:find("MAIL_SEND_SUCCESS=yes", 1, true) ~= nil, lines[2])
    test.assertTrue(lines[2]:find("MAIL_FAILED=no", 1, true) ~= nil, lines[2])
end)
