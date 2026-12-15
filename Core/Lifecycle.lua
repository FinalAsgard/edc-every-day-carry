local _, addon = ...

-- Runs the add-on's start-up once the game is ready for it: saved variables
-- are loaded at ADDON_LOADED and the character's name and class are known at
-- PLAYER_LOGIN. A failed start is reported once and retried quietly on the
-- next PLAYER_ENTERING_WORLD.
local Lifecycle = {}
addon.Lifecycle = Lifecycle

local Controller = {}
Controller.__index = Controller

-- client: CreateEventFrame, SetEventHandler, RegisterEvent, IsLoggedIn, Print.
-- start: function() -> true, or false and a reason.
function Lifecycle.Create(client, start)
    return setmetatable({
        addonName = addon.Identity.addonName,
        client = client,
        failureReported = false,
        ready = false,
        start = start,
    }, Controller)
end

function Controller:Ready()
    if self.ready then
        return true
    end

    local ok, started, reason = pcall(self.start)
    self.ready = ok and started == true
    if not self.ready and not self.failureReported then
        self.failureReported = true
        local failure = ok and reason or started
        self.client:Print(addon.Identity.chatPrefix .. " Saved data is unavailable" ..
            (type(failure) == "string" and " (" .. failure .. ")." or "."))
    end
    return self.ready
end

function Controller:OnEvent(eventName, loadedAddonName)
    if eventName == "ADDON_LOADED" then
        -- Loaded after login (load-on-demand): PLAYER_LOGIN has already fired.
        if loadedAddonName == self.addonName and self.client:IsLoggedIn() then
            self:Ready()
        end
    elseif eventName == "PLAYER_LOGIN" or eventName == "PLAYER_ENTERING_WORLD" then
        self:Ready()
    end
end

function Controller:Start()
    local frame = self.client:CreateEventFrame()
    if frame == nil then
        return false
    end
    self.client:SetEventHandler(frame, function(_, eventName, loadedAddonName)
        self:OnEvent(eventName, loadedAddonName)
    end)
    self.client:RegisterEvent(frame, "ADDON_LOADED")
    self.client:RegisterEvent(frame, "PLAYER_LOGIN")
    self.client:RegisterEvent(frame, "PLAYER_ENTERING_WORLD")
    self.frame = frame
    return true
end
