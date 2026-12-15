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

addon.initialized = true
