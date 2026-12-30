local addonName, addon = ...

-- Composition root. Besides the ClientProfile adapter, this is the only place
-- that consults the client profile.
local environment = _G

local clientProfile = addon.ClientProfile.Detect(environment, addonName)
addon.clientProfile = clientProfile

-- An unsupported client gets one chat message and nothing else: no frames,
-- no events, no saved data.
if not clientProfile.supported then
    environment.print(addon.Identity.chatPrefix .. " " .. addon.Identity.displayName ..
        " does not run here: " .. clientProfile.reason .. ".")
    return
end

local client = addon.Client.Create(environment)
local version = addon.ClientProfile.ReadMetadata(environment, addonName, "Version") or "unknown"

-- Libraries load before this file, so they're checked now. Saved data still
-- starts without them.
local missingLibraries = addon.LibraryCheck.MissingMessage(client)
if missingLibraries ~= nil then
    client:Print(missingLibraries)
end

-- EDC's bundled fonts load now, well before any window draws with them.
addon.Theme.Preload(environment)

local persistence = addon.Persistence.Create(client)
addon.persistence = persistence

-- The window, minimap button and options entry need saved settings, so they
-- are made at login (see `ready` below).
local window

local function print(message)
    client:Print(message)
end

local function whenReady(action)
    return function(...)
        if window == nil then
            print(addon.Identity.chatPrefix .. " " .. addon.Identity.shortName .. " is still loading; try again in a moment.")
            return
        end
        return action(...)
    end
end

-- /edc and the minimap button always open on the Kit check.
local toggleWindow = whenReady(function()
    window:Toggle()
end)
local openSettings = whenReady(function()
    window:OpenSettings()
end)

-- `/edc probe <topic>`: read-only reports; later slices add topics.
local probe = addon.Probe.Create()
probe:Register("client", "the client, its build, and which APIs it has", function()
    return client:ClientFacts(clientProfile)
end)
addon.Probes.RegisterAll(probe, environment)
probe:Register("fonts", "whether EDC's bundled fonts load and draw", function()
    return addon.Theme.FontReport(environment)
end)
addon.probe = probe

local router = addon.CommandRouter.Create(print)
router:SetDefault("open or close the window", toggleWindow)
router:Register("help", "list the commands", function()
    router:PrintHelp()
    print(addon.Identity.chatPrefix .. " Version " .. version .. " on " .. clientProfile.label .. ".")
end)
router:Register("settings", "open the settings", openSettings)
router:Register("probe", "report what this client offers (read-only)", function(arguments)
    local lines = probe:Lines(arguments)
    local index
    for index = 1, #lines do
        print(lines[index])
    end
end, { hidden = true })
-- Dev build only: `/edcdev resetkit` shows what the starter kit set up;
-- `/edcdev resetkit confirm` takes it away and sets it up again on this
-- character as for a new one (its own list is kept).
if addon.Identity.isDev then
    router:Register("resetkit", "dev: set the starter kit up again (add 'confirm')", whenReady(function(arguments)
        local database = persistence:GetDatabase()
        local kit = addon.StarterKit.ForClient(clientProfile.id)
        if kit == nil then
            print(addon.Identity.chatPrefix .. " No starter kit for this client.")
            return
        end
        local preview = addon.StarterKit.ResetPreview(database, kit)
        local listText = #preview.lists > 0 and table.concat(preview.lists, ", ") or "none"
        if string.lower(arguments or "") ~= "confirm" then
            print(addon.Identity.chatPrefix .. " resetkit deletes the starter lists (" .. listText .. ") from every character, and "
                .. preview.profiles .. " profile(s) named like the kit's. Then it sets the kit up again here. "
                .. "Type " .. addon.Identity.slashCommand .. " resetkit confirm to go ahead.")
            return
        end
        addon.StarterKit.Reset(database, kit)
        addon.StarterKit.Apply(database, addon.characterKey, kit, true)
        if addon.carry ~= nil then
            -- The kit's starting ignores end at once for what's already in
            -- the bags (no bag event comes to do it).
            addon.carry:SetCounts(addon.carry.counts, addon.carry.worn)
        end
        print(addon.Identity.chatPrefix .. " Starter kit set up again: deleted " .. #preview.lists .. " list(s) and "
            .. preview.profiles .. " profile(s). Other characters get it at their next login.")
    end), { hidden = true })
    -- `/edcdev resetrecipes` forgets the recipes this character has learned
    -- (`all` for every character), so Craft rows show as unscanned again.
    router:Register("resetrecipes", "dev: forget learned recipes (add 'all' for every character)", whenReady(function(arguments)
        local database = persistence:GetDatabase()
        local everyone = string.lower(arguments or "") == "all"
        local dropped, seen
        if everyone then
            dropped, seen = addon.RecipeBook.ClearAll(database.characters)
        else
            local character = database.characters[addon.characterKey]
            dropped, seen = addon.RecipeBook.Clear(character and character.recipes), 1
        end
        if addon.carry ~= nil then
            addon.carry:Changed()
        end
        print(addon.Identity.chatPrefix .. " Forgot " .. dropped .. " scanned profession(s) for "
            .. (everyone and (seen .. " character(s)") or "this character")
            .. ". Open a profession window to scan it again.")
    end), { hidden = true })
end
addon.router = router

if not client:RegisterSlashCommand(addon.Identity.slashCommand, addon.Identity.slashAlias,
    addon.Identity.slashKey, function(input)
        router:Execute(input)
    end)
then
    print(addon.Identity.chatPrefix .. " " .. addon.Identity.slashCommand .. " is unavailable on this client.")
end

-- Builds what needs saved settings, once.
local function startInterface(database, characterKey, character)
    local characterName = character.displayName
    local settings = addon.SettingsModel.Create(database.settings, character.settings)
    addon.settings = settings

    -- The carry check: this character's base list and active modifier lists
    -- against the bags.
    local itemInfo = addon.ItemInfo.Create(environment)
    local library = addon.Library.Create(database)
    local carry = addon.CarryState.Create({
        base = character.characterList,
        universal = database.universalList,
        characterName = characterName,
        nameOf = function(itemID)
            return itemInfo:Name(itemID)
        end,
        library = library,
        characterKey = characterKey,
        clock = function()
            return type(environment.time) == "function" and environment.time() or 0
        end,
        -- Craft (self): the professions and whether recipes can be read, from
        -- the recipe scanner (built below).
        recipeContext = function()
            local recipeScanner = addon.recipeScanner
            if recipeScanner == nil then
                return nil, nil
            end
            return recipeScanner:Professions(), recipeScanner:Available()
        end,
    })
    local scanner = addon.BagScanner.Create(environment)
    -- Every rescan (already debounced) saves these bags for this character,
    -- so the others can see what it has. Not at logout: the container API
    -- reads empty there and would wipe the snapshot.
    local function recordBags(counts)
        addon.CharacterSnapshot.Record(character.bags, counts, type(environment.time) == "function"
            and environment.time() or 0)
    end
    scanner:OnChange(function(counts, slots)
        recordBags(counts)
        -- The worn part, apart: Supply mails from the bags only.
        local worn = {}
        local index
        for index = 1, #(slots or {}) do
            if slots[index].bag == addon.BagScanner.EQUIPPED then
                worn[slots[index].itemID] = (worn[slots[index].itemID] or 0) + slots[index].count
            end
        end
        carry:SetCounts(counts, worn)
    end)
    -- The mail trim waits for a pending rescan (stale bag counts after a
    -- deposit could trim mail still owed); the rescan's counts run it.
    carry:SetBagScanPending(function()
        return scanner.pending == true
    end)
    addon.itemInfo, addon.carry, addon.bagScanner, addon.library = itemInfo, carry, scanner, library
    -- Places where the Kit check won't open by itself (every character).
    local exclusions = addon.Exclusions.Create(database.exclusions)
    addon.exclusions = exclusions
    local function currentZone()
        local function text(name)
            local fn = environment[name]
            if type(fn) ~= "function" then
                return nil
            end
            local ok, value = pcall(fn)
            return ok and type(value) == "string" and value or nil
        end
        return text("GetRealZoneText") or text("GetZoneText") or "", text("GetSubZoneText") or ""
    end

    -- This character's bank as last seen: a hint on Still need rows and
    -- the tooltip line; it never counts as carried.
    local bank = character.bank
    local function epoch()
        return type(environment.time) == "function" and environment.time() or 0
    end
    local function bankHint(itemID, shortfall)
        return addon.BankSnapshot.Hint(bank, itemID, shortfall), addon.BankSnapshot.AgeText(bank, epoch()),
            addon.BankSnapshot.Covers(bank, itemID, shortfall), addon.BankSnapshot.Count(bank, itemID)
    end
    addon.bankWatcher = addon.BankWatcher.Create({
        environment = environment,
        bank = bank,
        now = epoch,
        onChange = function()
            carry:Changed()
        end,
    })
    addon.bankWatcher:Start()
    -- This character's recipes, learned from its own profession windows.
    character.recipes = type(character.recipes) == "table" and character.recipes or {}
    addon.recipeScanner = addon.RecipeScanner.Create({
        environment = environment,
        recipes = character.recipes,
        now = epoch,
        -- Item IDs seen in this character's bags and bank (name-match for tools).
        seenItems = function()
            local ids, seen = {}, {}
            local source
            for _, source in ipairs({ character.bags, character.bank }) do
                local itemID
                for itemID in pairs(type(source) == "table" and type(source.counts) == "table" and source.counts or {}) do
                    if not seen[itemID] then
                        seen[itemID] = true
                        table.insert(ids, itemID)
                    end
                end
            end
            return ids
        end,
        onChange = function()
            carry:Changed()
        end,
    })
    addon.recipeScanner:Start()
    -- Which town window is open: the bank, a merchant, the mailbox or the
    -- Auction House (glow, and opening by itself where there's a job).
    local places = addon.PlaceWatcher.Create(environment)
    -- With the mailbox open, items arriving in the bags are letters being
    -- taken: they come off what is in the mail to this character.
    places:OnChange(function(place)
        carry:SetMailboxOpen(place == "mailbox")
        carry:SetBankOpen(place == "bank")
    end)
    addon.placeWatcher = places
    -- One-click errands at the open window, one stack at a time.
    local errandApi = addon.ErrandRunner.Api(environment, {
        bags = function()
            return scanner:Bags()
        end,
        bank = function()
            return addon.bankWatcher:Containers()
        end,
    })
    local errandRunner = addon.ErrandRunner.Create({
        api = errandApi,
        place = function()
            return places:Place()
        end,
        session = function()
            return places:Session()
        end,
    })
    addon.errands = addon.Errands.Create({
        settings = settings,
        state = carry,
        places = places,
        runner = errandRunner,
        api = errandApi,
        bankCount = function(itemID)
            return addon.BankSnapshot.Count(bank, itemID)
        end,
    })
    -- A sent letter's requested items are in the mail to the requester.
    addon.mailWatcher = addon.MailWatcher.Create({
        environment = environment,
        state = carry,
        letterItems = function()
            return errandApi:LetterItems()
        end,
    })
    addon.mailWatcher:Start()
    -- The one credited plan: the Supply view, the glow, Attach and the
    -- craft derivation all count what the open letter already holds.
    carry:SetSupplyCredit(function(rows)
        return addon.errands:CreditLetter(rows)
    end)
    addon.tooltipHook = addon.TooltipHook.Create({
        environment = environment,
        state = carry,
        bankCount = function(itemID)
            return addon.BankSnapshot.Count(bank, itemID)
        end,
    })
    addon.tooltipHook:Start()

    local function getCharacterName()
        return characterName
    end
    -- "New list" (My lists) and "New list…" (the Lists dropdown) share one
    -- dialog; a new list opens in the editor.
    local newListDialog = addon.NewListDialog.Create({
        environment = environment,
        state = carry,
        characterName = getCharacterName,
        onCreated = function(id)
            window:EditList(id)
        end,
    })
    -- Moving out: a quote card by the button (when this character has
    -- quotes on).
    local quoteDeck = addon.QuoteDeck.Create(addon.QUOTES or {}, database.quoteDeck, function(n)
        return math.random(n)
    end)
    addon.quoteCard = addon.QuoteCard.Create({
        environment = environment,
        settings = settings,
        spot = function()
            return window:IconSpot()
        end,
    })
    -- Where the button is (a rested area, not excluded) the window folds
    -- into it and the quote sits beside it. Elsewhere the window shrinks
    -- away and the quote takes the button's spot.
    local function movingOut()
        local launcher = addon.launcher
        local stays = launcher ~= nil and launcher:CanFold()
        local quote = settings:Get("quotes") and quoteDeck:Next() or nil
        local function showQuote()
            if quote ~= nil then
                addon.quoteCard:Show(quote, stays)
            end
        end
        if stays then
            window:Fold(showQuote)
        elseif quote ~= nil then
            window:ShrinkAway(showQuote)
        else
            window:Hide("close")
        end
    end

    local function openNewList(onCreated)
        newListDialog:Show(window.frame, onCreated)
    end
    addon.newListDialog = newListDialog

    window = addon.EdcWindow.Create({
        environment = environment,
        settings = settings,
        model = addon.WindowModel.Create(),
        version = version,
        subtitle = function()
            return characterName
        end,
        views = {
            compact = addon.KitCheck.Create({
                environment = environment,
                state = carry,
                itemInfo = itemInfo,
                onNewList = openNewList,
                onEdit = function(profileId, listId)
                    window:EditFromKit(profileId, listId)
                end,
                onSetStorage = function(itemID)
                    window:EditStorage(itemID)
                end,
                exclusions = exclusions,
                zone = currentZone,
                bankHint = bankHint,
                onMovingOut = movingOut,
                errands = addon.errands,
                crafter = addon.CraftButton.Create({
                    environment = environment,
                    scanner = addon.recipeScanner,
                    state = carry,
                    clientId = clientProfile.id,
                }),
                now = function()
                    return client:GetTime()
                end,
            }),
            base = addon.BaseEditor.Create({
                environment = environment,
                state = carry,
                itemInfo = itemInfo,
                characterName = getCharacterName,
            }),
            profiles = addon.MissionProfiles.Create({
                environment = environment,
                state = carry,
                itemInfo = itemInfo,
                onNewList = openNewList,
                onSetStorage = function(itemID)
                    window:EditStorage(itemID)
                end,
                characterName = getCharacterName,
            }),
            lists = addon.MyLists.Create({
                environment = environment,
                state = carry,
                itemInfo = itemInfo,
                onNewList = openNewList,
                onSetStorage = function(itemID)
                    window:EditStorage(itemID)
                end,
                onAddExisting = function()
                    window:ShowPage("library")
                end,
            }),
            storage = addon.StorageEditor.Create({
                environment = environment,
                state = carry,
                itemInfo = itemInfo,
                characterName = getCharacterName,
            }),
            library = addon.LibraryBrowser.Create({
                environment = environment,
                state = carry,
                itemInfo = itemInfo,
                -- A copy opens in the editor, ready to change.
                onCopied = function(id)
                    window:EditList(id)
                end,
            }),
        },
        -- Rarely needed, so it lives at the end of Settings.
        settingsCards = {
            addon.CategorySettings.Create({ environment = environment, state = carry }),
            addon.ExclusionSettings.Create({ environment = environment, exclusions = exclusions }),
            addon.CharacterSettings.Create({ environment = environment, state = carry }),
        },
    })
    addon.window = window
    scanner:Start()
    -- Outlines and corner markers on the default bags.
    addon.bagOverlay = addon.BagOverlay.Create({
        environment = environment,
        settings = settings,
        state = carry,
        scanner = scanner,
        places = places,
        bankContainers = function()
            return addon.bankWatcher ~= nil and addon.bankWatcher:Containers() or {}
        end,
        active = function()
            if addon.launcher ~= nil then
                return addon.launcher:IsPresent()
            end
            return window:IsShown() == true
        end,
    })
    addon.bagOverlay:Start()
    addon.minimapButton = addon.MinimapButton.Create({
        environment = environment,
        settings = settings,
        toggle = toggleWindow,
        openSettings = openSettings,
    })
    addon.minimapButton:Start()
    -- The round button in rested areas, which the Kit check opens out of.
    addon.launcher = addon.LauncherButton.Create({
        environment = environment,
        settings = settings,
        state = carry,
        window = window,
        exclusions = exclusions,
        supplyJob = function()
            local place = places:Place()
            -- The open letter is credited (CarryState:CreditSupply) as the
            -- Supply view and Attach do, so the glow stops once Attach has
            -- nothing left.
            if place == nil then
                return false
            end
            if next(carry:SupplyPulseItems(place)) ~= nil then
                return true
            end
            -- Storage work at the open place glows too, like Supply (it
            -- never counts as short, so it never pulses elsewhere).
            local jobs = carry:Jobs(function(itemID)
                return addon.BankSnapshot.Count(bank, itemID)
            end)
            jobs.sells = function(itemID)
                return places:Sells(itemID)
            end
            return addon.PlaceJobs.HasStorageJob(place, jobs)
        end,
        now = function()
            return client:GetTime()
        end,
    })
    addon.launcher:OnPresenceChange(function()
        addon.bagOverlay:Schedule()
    end)
    addon.launcher:Start()
    places:OnChange(function(place)
        -- Supply work at the bank or mailbox makes the button glow.
        addon.launcher:Refresh()
        if place == nil then
            return
        end
        local jobs = carry:Jobs(function(itemID)
            return addon.BankSnapshot.Count(bank, itemID)
        end)
        jobs.sells = function(itemID)
            return places:Sells(itemID)
        end
        if place == "mailbox" then
            jobs.supplySends = addon.SupplyPlan.Sends(carry:Supply(), carry:MailPromised())
        elseif place == "bank" then
            jobs.supplyWithdrawals = addon.SupplyPlan.Withdrawals(carry:Supply())
        end
        local opened = addon.launcher:TryPlaceOpen(addon.PlaceJobs.HasJob(place, jobs))
        -- Kit work first; with only Supply work it opens on Supply.
        if opened and window.views.compact ~= nil then
            window.views.compact:SelectTab(addon.PlaceJobs.OpenTab(place, jobs))
        end
    end)
    places:Start()
    addon.addonOptions = addon.AddonOptions.Create({ environment = environment, open = openSettings })
    addon.addonOptions:Register()
end

-- At login: saved data is repaired and upgraded, this character's record is
-- created or updated, then the interface starts.
local lifecycle = addon.Lifecycle.Create(client, function()
    local ready, reason = persistence:Initialize()
    if not ready then
        return false, reason
    end

    local fullName = client:GetPlayerFullName(clientProfile.nameRules)
    local key, displayName, firstNameKey = addon.CharacterKey.Build(clientProfile.nameRules,
        client:GetPlayerName(), client:GetRealmName(), fullName)
    if key == nil then
        return false, "this character's name is not known yet"
    end
    -- Forever saves from before full-name keys: this character's record moves
    -- from its first name to its full name, once.
    if firstNameKey ~= nil then
        persistence:RekeyCharacter(firstNameKey, key)
    end

    local character, isNew = persistence:RecordCharacter(key, displayName, client:GetPlayerClass(), client:GetTime(),
        fullName)
    addon.characterKey = key
    -- The starter kit, once per account and once per character.
    addon.StarterKit.Apply(persistence:GetDatabase(), key, addon.StarterKit.ForClient(clientProfile.id), isNew)
    startInterface(persistence:GetDatabase(), key, character)
    return true
end)
addon.lifecycle = lifecycle
lifecycle:Start()

addon.initialized = true
