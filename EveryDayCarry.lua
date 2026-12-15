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

-- Libraries load before this file, so they're checked now. Saved data still
-- starts without them.
local missingLibraries = addon.LibraryCheck.MissingMessage(client)
if missingLibraries ~= nil then
    client:Print(missingLibraries)
end

local persistence = addon.Persistence.Create(client)
addon.persistence = persistence

-- At login: saved data is repaired and upgraded, then this character's record
-- is created or updated.
local lifecycle = addon.Lifecycle.Create(client, function()
    local ready, reason = persistence:Initialize()
    if not ready then
        return false, reason
    end

    local key, displayName = addon.CharacterKey.Build(clientProfile.nameRules,
        client:GetPlayerName(), client:GetRealmName())
    if key == nil then
        return false, "this character's name is not known yet"
    end

    persistence:RecordCharacter(key, displayName, client:GetPlayerClass(), client:GetTime())
    addon.characterKey = key
    return true
end)
addon.lifecycle = lifecycle
lifecycle:Start()

addon.initialized = true
