local _, addon = ...

-- The minimap button, through LibDataBroker and LibDBIcon. Left-click toggles
-- the EDC window and right-click opens its Settings page. The "Minimap
-- button" setting shows and hides it; LibDBIcon keeps the button's angle in
-- the `minimapIcon` setting. A missing library just leaves the button out.
local MinimapButton = {}
addon.MinimapButton = MinimapButton

local Button = {}
Button.__index = Button

-- options:
--   environment   the game's globals
--   settings      the SettingsModel
--   toggle        function() that shows or hides the window
--   openSettings  function() that opens the window on Settings
function MinimapButton.Create(options)
    return setmetatable({
        environment = options.environment,
        settings = options.settings,
        toggle = options.toggle,
        openSettings = options.openSettings,
    }, Button)
end

local function library(environment, major)
    local libStub = environment.LibStub
    if type(libStub) ~= "table" or type(libStub.GetLibrary) ~= "function" then
        return nil
    end
    local ok, found = pcall(libStub.GetLibrary, libStub, major, true)
    if ok then
        return found
    end
    return nil
end

function MinimapButton.TooltipLines()
    return {
        addon.Identity.displayName,
        "Click to open or close the Kit check.",
        "Right-click for settings.",
    }
end

-- Registers the button. Returns true when it was.
function Button:Start()
    local broker = library(self.environment, "LibDataBroker-1.1")
    local icon = library(self.environment, "LibDBIcon-1.0")
    if type(broker) ~= "table" or type(broker.NewDataObject) ~= "function"
        or type(icon) ~= "table" or type(icon.Register) ~= "function"
    then
        return false
    end

    local name = addon.Identity.addonName
    local state = self.settings:Get("minimapIcon")
    state.hide = not self.settings:Get("minimapShown")
    -- LibDBIcon does math on the saved angle; a damaged one is dropped so it
    -- starts from its default.
    if state.minimapPos ~= nil and (type(state.minimapPos) ~= "number" or state.minimapPos ~= state.minimapPos) then
        state.minimapPos = nil
    end
    local ok = pcall(function()
        local launcher = broker:NewDataObject(name, {
            type = "launcher",
            label = addon.Identity.displayName,
            icon = addon.Theme.MINIMAP_ICON,
            OnClick = function(_, mouseButton)
                if mouseButton == "RightButton" then
                    self.openSettings()
                else
                    self.toggle()
                end
            end,
            OnTooltipShow = function(tooltip)
                local lines = MinimapButton.TooltipLines()
                local index
                for index = 1, #lines do
                    tooltip:AddLine(lines[index], 1, 1, 1)
                end
            end,
        })
        icon:Register(name, launcher, state)
        self.launcher = launcher
    end)
    self.icon = icon
    self.registered = ok and self.launcher ~= nil
    if self.registered then
        self.settings:OnChange(function(key, value)
            if key == "minimapShown" then
                self:SetShown(value)
            end
        end)
    end
    return self.registered
end

function Button:SetShown(shown)
    local state = self.settings:Get("minimapIcon")
    state.hide = not shown
    pcall(function()
        if shown then
            self.icon:Show(addon.Identity.addonName)
        else
            self.icon:Hide(addon.Identity.addonName)
        end
    end)
end
