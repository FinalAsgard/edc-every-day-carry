local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local MANIFEST_FILES = {
    "Core/Identity.lua",
    "Adapters/ClientProfile.lua",
    "Adapters/Client.lua",
    "Core/CharacterKey.lua",
    "Core/Profiles.lua",
    "Core/Ignores.lua",
    "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua", "Core/FieldManual.lua",
    "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua",
    "Core/Lifecycle.lua",
    "Core/LibraryCheck.lua",
    "Core/SettingsModel.lua",
    "Core/CommandRouter.lua",
    "Core/Probe.lua",
    "Core/WindowModel.lua",
    "Core/Requirement.lua",
    "Core/ListEditing.lua",
    "Core/DropResolution.lua",
    "Core/ProfileEditorModel.lua",
    "Core/EditableList.lua",
    "Core/CarrySummary.lua",
    "Core/Library.lua",
    "Core/ActiveRequirements.lua",
    "Core/CarryState.lua",
    "Core/LauncherState.lua",
    "Core/AutoOpenPolicy.lua",
    "Core/PlaceJobs.lua",
    "Core/ErrandPlan.lua",
    "Core/Exclusions.lua",
    "Core/StarterKit.lua",
    "Core/OutlineAllocation.lua",
    "Core/TooltipLine.lua",
    "Core/BankSnapshot.lua",
    "Core/CharacterSnapshot.lua",
    "Core/SupplyPlan.lua",
    "Core/SupplyGroups.lua",
    "Core/CraftPlan.lua",
    "Core/CraftTools.lua",
    "Core/QuoteDeck.lua",
    "Core/QuoteTiming.lua",
    "Data/Quotes.lua",
    "Data/StarterKit_Forever.lua",
    "Data/StarterKit_Retail.lua",
    "Adapters/Theme.lua",
    "Adapters/BagScanner.lua",
    "Adapters/ItemInfo.lua",
    "Adapters/ItemTooltip.lua",
    "Adapters/ListsMenu.lua",
    "Adapters/KitCheck.lua",
    "Adapters/BaseEditor.lua",
    "Adapters/MyLists.lua",
    "Adapters/MissionProfiles.lua",
    "Adapters/StorageEditor.lua",
    "Adapters/NewListDialog.lua",
    "Adapters/LibraryBrowser.lua",
    "Adapters/CategorySettings.lua",
    "Adapters/CharacterSettings.lua",
    "Adapters/ExclusionSettings.lua",
    "Adapters/FieldManualPage.lua",
    "Adapters/EdcWindow.lua",
    "Adapters/LauncherButton.lua",
    "Adapters/PlaceWatcher.lua",
    "Adapters/ErrandRunner.lua",
    "Adapters/Errands.lua",
    "Adapters/MailWatcher.lua",
    "Adapters/BagOverlay.lua",
    "Adapters/TooltipHook.lua",
    "Adapters/BankWatcher.lua",
    "Adapters/RecipeScanner.lua",
    "Adapters/CraftButton.lua",
    "Adapters/QuoteCard.lua",
    "Adapters/MinimapButton.lua",
    "Adapters/AddonOptions.lua",
    "Adapters/Probes.lua",
    "EveryDayCarry.lua",
}

local BUILDS = {
    {
        addonName = "EveryDayCarry",
        chatTag = "[EDC]",
        displayName = "EDC – Everyday Carry",
        savedVariables = "EveryDayCarryDB",
        slashAlias = "/everydaycarry",
        slashCommand = "/edc",
        -- The packager writes the release tag here when it builds a release.
        version = "@project-version@",
    },
    {
        addonName = "EveryDayCarryDev",
        chatTag = "[EDC Dev]",
        displayName = "EDC – Everyday Carry (Dev)",
        savedVariables = "EveryDayCarryDevDB",
        slashAlias = "/everydaycarrydev",
        slashCommand = "/edcdev",
        version = "dev",
    },
}

-- Confirm the interface numbers in game with
-- `/dump (select(4, GetBuildInfo()))`.
-- tools/set-interface.sh edits these lines; keep their shape.
local CLIENTS = {
    { name = "Forever", label = "WoW Forever", interface = "16000, 16001" },
    { name = "Retail", label = "WoW Retail", interface = "120107" },
}
local SUFFIXES = { Forever = "_Camelot", Retail = "_Mainline" }

local VARIANTS = {}
local buildIndex, clientIndex
for buildIndex = 1, #BUILDS do
    for clientIndex = 1, #CLIENTS do
        local variant = {}
        local key, value
        for key, value in pairs(BUILDS[buildIndex]) do
            variant[key] = value
        end
        variant.client = CLIENTS[clientIndex].name
        variant.clientId = string.lower(CLIENTS[clientIndex].name)
        variant.clientLabel = CLIENTS[clientIndex].label
        variant.interface = CLIENTS[clientIndex].interface
        variant.toc = variant.addonName .. SUFFIXES[variant.client] .. ".toc"
        table.insert(VARIANTS, variant)
    end
end

-- A fake client that answers metadata from the manifest and records chat
-- output and every frame the add-on creates. `projectId` stands in for
-- WOW_PROJECT_ID; Retail is project 1.
local function newWorld(toc, addonName, projectId)
    local metadata = test.manifestMetadata(toc)
    local world = { messages = {}, loggedIn = false, now = 1000 }
    local environment = {
        C_AddOns = {
            GetAddOnMetadata = function(name, field)
                if name ~= addonName then
                    return nil
                end
                return metadata[field]
            end,
        },
        SlashCmdList = {},
        LibStub = test.fakeLibStub(test.LIBRARY_MAJORS),
        IsLoggedIn = function()
            return world.loggedIn
        end,
        UnitName = function(unit)
            test.assertEqual("player", unit)
            return world.playerName
        end,
        GetRealmName = function()
            return world.realm
        end,
        -- Forever: the first name, then the surname (world.surname).
        UnitFullName = function()
            return world.playerName, world.surname
        end,
        UnitClass = function()
            return "Mage", "MAGE", 8
        end,
        time = function()
            return world.now
        end,
        print = function(message)
            table.insert(world.messages, message)
        end,
        WOW_PROJECT_ID = projectId,
        WOW_PROJECT_MAINLINE = 1,
    }
    -- The standard Lua globals WoW also provides.
    local name
    for _, name in ipairs({ "error", "ipairs", "math", "next", "pairs", "pcall", "select",
        "setmetatable", "string", "table", "tonumber", "tostring", "type", "unpack" }) do
        environment[name] = _G[name]
    end
    environment._G = environment
    FakeFrames.install(environment)
    world.environment = environment
    return world
end

-- Gives the world bags: bag 0 holds world.bagItems ({ itemID, count } per slot).
local function installBags(world)
    world.environment.C_Container = {
        GetContainerNumSlots = function(bag)
            return bag == 0 and #(world.bagItems or {}) or 0
        end,
        GetContainerItemInfo = function(bag, slot)
            local item = bag == 0 and (world.bagItems or {})[slot] or nil
            return item and { itemID = item[1], stackCount = item[2] } or nil
        end,
    }
end

-- The frames listening for events.
local function eventFrames(world)
    local frames = {}
    local index
    for index = 1, #world.environment.frames do
        if world.environment.frames[index].events ~= nil then
            table.insert(frames, world.environment.frames[index])
        end
    end
    return frames
end

-- Delivers an event to every frame registered for it.
local function fire(world, eventName, ...)
    local frames = eventFrames(world)
    local index
    for index = 1, #frames do
        local frame = frames[index]
        if frame.events[eventName] and frame.scripts.OnEvent ~= nil then
            frame.scripts.OnEvent(frame, eventName, ...)
        end
    end
end

local function loadManifest(world, toc, addonName)
    local addon = {}
    local files = test.manifestFiles(toc)
    local index
    for index = 1, #files do
        test.loadAddonFileInEnvironment(files[index], addon, world.environment, addonName)
    end
    return addon
end

local function registerManifestTest(variant)
    test.test(variant.toc .. " declares its client, identity and SavedVariables", function()
        local metadata = test.manifestMetadata(variant.toc)

        test.assertEqual(variant.interface, metadata.Interface)
        test.assertEqual(variant.displayName, metadata.Title)
        test.assertEqual("FinalAsgard", metadata.Author)
        test.assertEqual(variant.version, metadata.Version)
        test.assertEqual(variant.savedVariables, metadata.SavedVariables)
        test.assertEqual(variant.client, metadata["X-Client"])
    end)
end

local function registerBootstrapTest(variant)
    test.test(variant.displayName .. " bootstraps quietly from " .. variant.toc, function()
        local world = newWorld(variant.toc, variant.addonName, 1)

        local addon = loadManifest(world, variant.toc, variant.addonName)

        test.assertEqual(variant.addonName, addon.Identity.addonName)
        test.assertEqual(variant.savedVariables, addon.Identity.databaseName)
        test.assertEqual(variant.slashCommand, addon.Identity.slashCommand)
        test.assertEqual(variant.slashAlias, addon.Identity.slashAlias)
        test.assertContains(addon.Identity.chatPrefix, variant.chatTag)
        test.assertEqual(variant.clientId, addon.clientProfile.id)
        test.assertEqual(variant.clientLabel, addon.clientProfile.label)
        test.assertTrue(addon.initialized)
        test.assertEqual(0, #world.messages)
    end)

    test.test(variant.displayName .. " records the character at login on " .. variant.client, function()
        local world = newWorld(variant.toc, variant.addonName, 1)
        installBags(world)
        world.bagItems = { { 2589, 20 } }
        local otherName = variant.savedVariables == "EveryDayCarryDB" and "EveryDayCarryDevDB" or "EveryDayCarryDB"
        local other = { sentinel = "other build" }
        world.environment[otherName] = other
        if variant.client == "Forever" then
            world.playerName, world.realm = "Aria Stormwind", nil
        else
            world.playerName, world.realm = "Thrall", "Area 52"
        end
        local expectedKey = variant.client == "Forever" and "aria stormwind" or "thrall-area52"

        local addon = loadManifest(world, variant.toc, variant.addonName)
        test.assertEqual(1, #eventFrames(world))
        fire(world, "ADDON_LOADED", variant.addonName)
        test.assertEqual(nil, world.environment[variant.savedVariables], "saved data waits for login")

        world.loggedIn = true
        fire(world, "PLAYER_LOGIN")

        local database = world.environment[variant.savedVariables]
        test.assertEqual(5, database.schemaVersion)
        test.assertEqual(expectedKey, addon.characterKey)
        local character = database.characters[expectedKey]
        test.assertEqual(variant.client == "Forever" and "Aria Stormwind" or "Thrall-Area52", character.displayName)
        test.assertEqual("MAGE", character.class)
        test.assertEqual(1000, character.lastSeen)
        -- A brand-new character gets its client's starter kit.
        local kit = addon.STARTER_KITS[variant.client == "Forever" and "forever" or "retail"]
        test.assertEqual(#kit.character, #character.characterList)
        test.assertEqual("Questing", addon.Profiles.Selected(character).name)
        test.assertTrue(database.starterKit.applied)
        test.assertEqual(other, world.environment[otherName])
        test.assertEqual(nil, other.characters, "the other build's saved data is untouched")
        test.assertEqual(0, #world.messages)

        test.assertEqual(1000, character.bags.seenAt, "the first bag scan saves this character's bags")

        -- Later loading screens this session don't start it again.
        world.now = 2000
        fire(world, "PLAYER_ENTERING_WORLD")
        test.assertEqual(1000, character.lastSeen, "already started this session")

        -- At logout the container API reads empty; the snapshot stays.
        world.bagItems = {}
        fire(world, "PLAYER_LOGOUT")
        test.assertEqual(1000, character.bags.seenAt, "logging out doesn't rescan the bags")
        test.assertEqual(20, character.bags.counts[2589], "logging out doesn't wipe the recorded bags")
    end)
end

local index
for index = 1, #VARIANTS do
    registerManifestTest(VARIANTS[index])
    registerBootstrapTest(VARIANTS[index])
end

test.test("Forever: a first-name save moves to the full name, and a namesake starts its own", function()
    local world = newWorld("EveryDayCarry_Camelot.toc", "EveryDayCarry", 1)
    local mine = { itemID = 100, mode = "carry", count = 2 }
    local toAria = { itemID = 200, mode = "limit", count = 0, action = "mail", actionCharacter = "aria",
        actionCharacterName = "Aria" }
    world.environment.EveryDayCarryDB = {
        schemaVersion = 3,
        characters = {
            aria = { displayName = "Aria", class = "MAGE", characterList = { mine } },
            brin = { displayName = "Brin", class = "PRIEST", characterList = { toAria } },
        },
    }
    world.playerName, world.surname, world.realm = "Aria", "Box", ""

    local addon = loadManifest(world, "EveryDayCarry_Camelot.toc", "EveryDayCarry")
    world.loggedIn = true
    fire(world, "PLAYER_LOGIN")

    local characters = world.environment.EveryDayCarryDB.characters
    test.assertEqual("aria box", addon.characterKey)
    test.assertEqual(nil, characters.aria, "the first-name record moved")
    test.assertEqual(100, characters["aria box"].characterList[1].itemID, "with its lists")
    test.assertEqual("Aria", characters["aria box"].displayName)
    test.assertEqual("Aria Box", characters["aria box"].fullName)
    test.assertEqual("aria box", characters.brin.actions[200].character,
        "Brin's Mail to moved to Brin's dispositions (v4) and follows the rename")
    test.assertEqual(nil, characters.brin.characterList[1].action, "the row holds no route")

    local lark = newWorld("EveryDayCarry_Camelot.toc", "EveryDayCarry", 1)
    lark.environment.EveryDayCarryDB = world.environment.EveryDayCarryDB
    lark.playerName, lark.surname, lark.realm = "Aria", "Lark", ""
    local larkAddon = loadManifest(lark, "EveryDayCarry_Camelot.toc", "EveryDayCarry")
    lark.loggedIn = true
    fire(lark, "PLAYER_LOGIN")
    test.assertEqual("aria lark", larkAddon.characterKey)
    test.assertTrue(characters["aria lark"] ~= nil and characters["aria lark"] ~= characters["aria box"],
        "a second Aria keeps apart")
    test.assertEqual(100, characters["aria box"].characterList[1].itemID, "Aria Box's lists are untouched")
end)

test.test("a Retail manifest on a non-Retail client prints one message and stops", function()
    local world = newWorld("EveryDayCarry_Mainline.toc", "EveryDayCarry", 2)

    local addon = loadManifest(world, "EveryDayCarry_Mainline.toc", "EveryDayCarry")

    test.assertEqual(1, #world.messages)
    test.assertContains(world.messages[1], "[EDC]")
    test.assertContains(world.messages[1], "does not run here")
    test.assertContains(world.messages[1], "Retail manifest loaded on a non-Retail client")
    test.assertFalse(addon.clientProfile.supported)
    test.assertEqual(nil, addon.initialized)
    test.assertEqual(1, #world.environment.frames, "only the stand-in UIParent")
    test.assertEqual(nil, world.environment.SlashCmdList.EDC)
    test.assertEqual(nil, world.environment.EveryDayCarryDB)
end)

test.test("a missing library is reported once and saved data still starts", function()
    local world = newWorld("EveryDayCarry_Camelot.toc", "EveryDayCarry", 1)
    world.environment.LibStub = test.fakeLibStub({ "CallbackHandler-1.0" })
    world.playerName = "Aria Stormwind"

    loadManifest(world, "EveryDayCarry_Camelot.toc", "EveryDayCarry")
    world.loggedIn = true
    fire(world, "PLAYER_LOGIN")
    fire(world, "PLAYER_ENTERING_WORLD")

    test.assertEqual(1, #world.messages)
    test.assertContains(world.messages[1], "[EDC]")
    test.assertContains(world.messages[1], "Missing libraries: LibDataBroker-1.1, LibDBIcon-1.0.")
    test.assertContains(world.messages[1], "tools/Fetch-Libraries.ps1")
    test.assertEqual(5, world.environment.EveryDayCarryDB.schemaVersion)
end)

test.test("without LibStub every library is reported missing, without errors", function()
    local world = newWorld("EveryDayCarry_Mainline.toc", "EveryDayCarry", 1)
    world.environment.LibStub = nil

    loadManifest(world, "EveryDayCarry_Mainline.toc", "EveryDayCarry")

    test.assertEqual(1, #world.messages)
    test.assertContains(world.messages[1],
        "Missing libraries: LibStub, CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0.")
end)

-- Starts a Forever world, logged in.
local function loggedIn(variantToc, addonName)
    local world = newWorld(variantToc or "EveryDayCarry_Camelot.toc", addonName or "EveryDayCarry", 1)
    world.playerName = "Aria Stormwind"
    world.environment.GetBuildInfo = function()
        return "1.16.0", "60000", "Dec 1 2026", 16001
    end
    local addon = loadManifest(world, variantToc or "EveryDayCarry_Camelot.toc", addonName or "EveryDayCarry")
    world.loggedIn = true
    fire(world, "PLAYER_LOGIN")
    return world, addon
end

local function slash(world, input, key)
    world.environment.SlashCmdList[key or "EDC"](input)
end

test.test("/edc and /everydaycarry are registered, and /edcdev for the Dev build", function()
    local world = loggedIn()
    test.assertEqual("/edc", world.environment.SLASH_EDC1)
    test.assertEqual("/everydaycarry", world.environment.SLASH_EDC2)

    local dev = loggedIn("EveryDayCarryDev_Mainline.toc", "EveryDayCarryDev")
    test.assertEqual("/edcdev", dev.environment.SLASH_EDCDEV1)
    test.assertEqual("/everydaycarrydev", dev.environment.SLASH_EDCDEV2)
end)

test.test("only the Dev build has resetkit, and it asks for confirm before resetting", function()
    local world, addon = loggedIn()
    test.assertEqual(nil, addon.router.commands.resetkit, "not in the release build")

    local dev, devAddon = loggedIn("EveryDayCarryDev_Camelot.toc", "EveryDayCarryDev")
    test.assertTrue(devAddon.router.commands.resetkit.hidden)
    local database = devAddon.persistence:GetDatabase()
    local before = database.starterKit.lists.junkCloth
    database.lists[before].name = "Old Cloth"
    devAddon.router:Execute("resetkit")
    test.assertEqual("Old Cloth", database.lists[before].name, "nothing changes without confirm")
    test.assertContains(dev.messages[#dev.messages], "resetkit confirm")

    devAddon.carry.counts = { [6948] = 1 }
    devAddon.router:Execute("resetkit confirm")
    test.assertFalse(devAddon.Ignores.IsIgnored(database.characters["aria stormwind"], "universal", 6948),
        "a starter item already in the bags isn't left ignored")
    test.assertTrue(devAddon.Ignores.IsIgnored(database.characters["aria stormwind"], "universal", 279981),
        "one not carried still waits")
    local id, list
    for id, list in pairs(database.lists) do
        test.assertTrue(list.name ~= "Old Cloth", "the old starter lists are gone")
    end
    test.assertEqual("Cloth", database.lists[database.starterKit.lists.junkCloth].name, "and made again")
    test.assertContains(dev.messages[#dev.messages], "Starter kit set up again")
end)

test.test("only the Dev build has resetrecipes, and it clears recipes and nothing else", function()
    local world, addon = loggedIn()
    test.assertEqual(nil, addon.router.commands.resetrecipes, "not in the release build")
    slash(world, "resetrecipes")
    test.assertEqual(nil, string.find(table.concat(world.messages, "\n"), "Forgot", 1, true), "nothing is cleared")
    world.messages = {}
    slash(world, "help")
    test.assertEqual(nil, string.find(table.concat(world.messages, "\n"), "resetrecipes", 1, true))

    local dev, devAddon = loggedIn("EveryDayCarryDev_Camelot.toc", "EveryDayCarryDev")
    test.assertTrue(devAddon.router.commands.resetrecipes.hidden)
    local database = devAddon.persistence:GetDatabase()
    local mine = database.characters["aria stormwind"]
    local other = { recipes = { ["185"] = { name = "Cooking", recipes = {} } }, bank = { keep = true } }
    database.characters["bob other"] = other
    mine.recipes["171"] = { name = "Alchemy", recipes = {} }
    mine.recipes["185"] = { name = "Cooking", recipes = {} }
    local listsBefore = database.lists
    devAddon.router:Execute("resetrecipes")
    test.assertEqual(nil, next(mine.recipes), "this character is cleared")
    test.assertTrue(other.recipes["185"] ~= nil, "others are kept without 'all'")
    test.assertTrue(database.lists == listsBefore and database.characters["aria stormwind"] == mine)
    test.assertContains(dev.messages[#dev.messages], "Open a profession window")
    devAddon.router:Execute("resetrecipes all")
    test.assertEqual(nil, next(other.recipes))
    test.assertTrue(other.bank.keep, "other data stays")
end)

test.test("/edc toggles the window and /edc settings opens Settings", function()
    local world, addon = loggedIn()

    slash(world, "")
    test.assertTrue(addon.window:IsShown())
    test.assertContains(addon.window.subtitle.text, "Aria Stormwind")
    slash(world, "")
    test.assertFalse(addon.window:IsShown())

    slash(world, "settings")
    test.assertTrue(addon.window:IsShown())
    test.assertContains(addon.window.title.text, "SETTINGS")
    test.assertEqual(0, #world.messages)
end)

test.test("settings changed in the window are saved", function()
    local world, addon = loggedIn()
    slash(world, "settings")

    addon.window.switches.openWhenShort.scripts.OnClick(addon.window.switches.openWhenShort)

    test.assertFalse(world.environment.EveryDayCarryDB.settings.openWhenShort)
end)

test.test("/edc help lists the commands and the version", function()
    local world = loggedIn()

    slash(world, "help")

    local help = table.concat(world.messages, "\n")
    test.assertContains(help, "  /edc - open or close the window")
    test.assertContains(help, "  /edc help - list the commands")
    test.assertContains(help, "  /edc settings - open the settings")
    test.assertEqual(nil, string.find(help, "probe", 1, true), "probes are for testing, not for players")
    test.assertContains(help, "Version @project-version@ on WoW Forever.")
end)

test.test("/edc probe lists topics and /edc probe client prints the client facts", function()
    local world = loggedIn()

    slash(world, "probe")
    test.assertContains(table.concat(world.messages, "\n"), "/edc probe client - ")
    local topics = table.concat(world.messages, "\n")
    local name
    for _, name in ipairs({ "bags", "rest", "bagframes", "tooltip", "bank" }) do
        test.assertContains(topics, "/edc probe " .. name .. " - ")
    end

    world.messages = {}
    slash(world, "probe client")
    local facts = table.concat(world.messages, "\n")
    test.assertContains(facts, "Client: WoW Forever (forever)")
    test.assertContains(facts, "interface 16001")
    test.assertContains(facts, "C_Container: no")
    test.assertEqual(nil, world.environment.EveryDayCarryDB.probe, "probes change nothing")

    -- The game-facing topics run in the loaded add-on too, even on a client
    -- with none of their APIs.
    for _, name in ipairs({ "bags", "rest", "bagframes", "tooltip", "bank" }) do
        world.messages = {}
        slash(world, "probe " .. name)
        local output = table.concat(world.messages, "\n")
        test.assertContains(output, "Probe: " .. name)
        test.assertEqual(nil, string.find(output, "The probe failed", 1, true), name .. " ran")
    end
end)

test.test("/edc before login says EDC is still loading", function()
    local world = newWorld("EveryDayCarry_Camelot.toc", "EveryDayCarry", 1)
    loadManifest(world, "EveryDayCarry_Camelot.toc", "EveryDayCarry")

    slash(world, "")

    test.assertEqual(1, #world.messages)
    test.assertContains(world.messages[1], "still loading")
end)

test.test("every manifest loads the same files in the same order", function()
    local variantIndex, fileIndex
    for variantIndex = 1, #VARIANTS do
        local files = test.manifestFiles(VARIANTS[variantIndex].toc)
        test.assertEqual(#MANIFEST_FILES, #files, VARIANTS[variantIndex].toc .. " file count")
        for fileIndex = 1, #MANIFEST_FILES do
            test.assertEqual(
                MANIFEST_FILES[fileIndex],
                files[fileIndex],
                VARIANTS[variantIndex].toc .. " file " .. fileIndex
            )
        end
    end
end)

test.test("only the supported client manifests exist", function()
    if type(io.popen) ~= "function" then
        return
    end

    local expected = {}
    local variantIndex
    for variantIndex = 1, #VARIANTS do
        expected[VARIANTS[variantIndex].toc] = true
    end

    local listing = io.popen("ls")
    local found = 0
    local name
    for name in listing:lines() do
        if string.match(name, "%.toc$") then
            test.assertTrue(expected[name], "unexpected manifest " .. name)
            found = found + 1
        end
    end
    listing:close()
    test.assertEqual(#VARIANTS, found)
end)

-- The installer is verified by hand on Windows; this only keeps its names in
-- step with the Dev build.
test.test("the dev installer links the dev folder for the dev manifests", function()
    local handle = assert(io.open("tools/Install-Dev.ps1", "r"))
    local source = handle:read("*a")
    handle:close()

    test.assertContains(source, '$addonFolderName = "EveryDayCarryDev"')
    test.assertContains(source, 'Directory = "_forever_"; Manifest = "EveryDayCarryDev_Camelot.toc"')
    test.assertContains(source, 'Directory = "_retail_"; Manifest = "EveryDayCarryDev_Mainline.toc"')
    test.assertContains(source, '[string]$Client = "Forever"')
    test.assertContains(source, '"Fetch-Libraries.ps1"')
    -- The libraries are fetched before the junction is created.
    local fetchAt = string.find(source, "& $fetchScript", 1, true)
    local linkAt = string.find(source, "New-Item -ItemType Junction", 1, true)
    test.assertTrue(fetchAt ~= nil, "installer runs the fetch script")
    test.assertTrue(linkAt ~= nil, "installer creates a junction")
    test.assertTrue(fetchAt < linkAt, "fetch runs before linking")
end)

-- Windows PowerShell 5.1 reads a script without a byte-order mark in the
-- system code page, where non-ASCII text can break parsing.
test.test("the PowerShell tools are plain ASCII", function()
    local scripts = { "tools/Install-Dev.ps1", "tools/Fetch-Libraries.ps1" }
    local index
    for index = 1, #scripts do
        local handle = assert(io.open(scripts[index], "rb"))
        local source = handle:read("*a")
        handle:close()
        test.assertEqual(nil, string.find(source, "[\128-\255]"), scripts[index] .. " has a non-ASCII byte")
    end
end)

test.test("an unknown add-on folder name is refused", function()
    local ok, failure = pcall(test.newAddonNamed, "EveryDayCarryCopy")

    test.assertFalse(ok)
    test.assertContains(failure, "unsupported EDC add-on identity")
end)
