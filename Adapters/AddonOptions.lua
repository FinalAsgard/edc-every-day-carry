local _, addon = ...

-- EDC's entry in the game's AddOns options. It holds only a button that opens
-- the EDC window's Settings page: every setting lives there, never twice.
-- Clients with the newer Settings API get a canvas category; older ones get
-- an Interface Options panel. A client with neither, or a call that fails,
-- just leaves the entry out.
local AddonOptions = {
    BUTTON = "Open EDC settings",
    BUTTON_WIDTH = 180,
    BUTTON_HEIGHT = 26,
}
addon.AddonOptions = AddonOptions

local Options = {}
Options.__index = Options

-- options.environment  the game's globals
-- options.open         function() that opens the EDC window on Settings
function AddonOptions.Create(options)
    return setmetatable({ environment = options.environment, open = options.open }, Options)
end

-- The game's options window, closed so the EDC window isn't hidden behind
-- it. Its own Close is used where it has one, so a change the player hasn't
-- applied gets the game's usual prompt instead of being dropped.
function Options:CloseGameOptions()
    local environment = self.environment
    local panel = environment.SettingsPanel or environment.InterfaceOptionsFrame
    if type(panel) ~= "table" then
        return
    end
    if type(panel.Close) == "function" then
        -- true skips Retail's return to the game menu, which would stay open
        -- over EDC; the prompt for unapplied changes still shows.
        pcall(panel.Close, panel, true)
    elseif type(environment.HideUIPanel) == "function" then
        pcall(environment.HideUIPanel, panel)
    end
end

function Options:Build()
    local createFrame = self.environment.CreateFrame
    if type(createFrame) ~= "function" then
        return nil
    end
    local ok, panel = pcall(function()
        local frame = createFrame("Frame")
        frame.name = addon.Identity.displayName
        local button = createFrame("Button", nil, frame, "UIPanelButtonTemplate")
        button:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -16)
        button:SetSize(AddonOptions.BUTTON_WIDTH, AddonOptions.BUTTON_HEIGHT)
        button:SetText(AddonOptions.BUTTON)
        button:SetScript("OnClick", function()
            self:CloseGameOptions()
            pcall(self.open)
        end)
        self.button = button
        return frame
    end)
    if not ok then
        return nil
    end
    return panel
end

-- Adds the entry. Returns true when it was added.
function Options:Register()
    if self.registered then
        return true
    end
    local environment = self.environment
    local settings = environment.Settings
    local modern = type(settings) == "table" and type(settings.RegisterCanvasLayoutCategory) == "function"
        and type(settings.RegisterAddOnCategory) == "function"
    local legacy = type(environment.InterfaceOptions_AddCategory) == "function"
    if not modern and not legacy then
        return false
    end
    local frame = self:Build()
    if frame == nil then
        return false
    end
    local ok
    if modern then
        ok = pcall(function()
            local category = settings.RegisterCanvasLayoutCategory(frame, addon.Identity.displayName)
            settings.RegisterAddOnCategory(category)
        end)
    else
        ok = pcall(environment.InterfaceOptions_AddCategory, frame)
    end
    self.frame = frame
    self.registered = ok
    return ok
end
