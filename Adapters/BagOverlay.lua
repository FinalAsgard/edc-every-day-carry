local _, addon = ...

-- Outlines on the default bag item buttons: gold on target and kept, blue
-- short, red for the excess stacks (OutlineAllocation decides), with "−" and
-- "+" corner markers. Covers Forever's ContainerFrame1-13 and Retail's
-- separate and combined bags, the reagent bag included.
--
-- Best guesses (checked with /edc probe bagframes):
--   frames   ContainerFrameCombinedBags (Retail) and ContainerFrame1..13
--   buttons  frame:EnumerateValidItems(), else frame.Items, else the named
--            <frame>Item1..N globals
--   slot     button:GetBagID() (Retail), else the frame's GetID(); the slot
--            is button:GetID()
-- Refreshes when a bag frame shows or updates, on rescans, list edits,
-- toggles and the two settings, coalesced to once a frame.
local Theme = addon.Theme
local OutlineAllocation = addon.OutlineAllocation

local BagOverlay = {
    FRAMES = 13,
    EDGE = 2,
    COLORS = { gold = "outlineGold", blue = "outlineBlue", red = "outlineRed" },
}
addon.BagOverlay = BagOverlay

local View = {}
View.__index = View

-- options: environment, settings, state (CarryState), scanner (BagScanner)
function BagOverlay.Create(options)
    local view = setmetatable({
        environment = options.environment,
        settings = options.settings,
        state = options.state,
        scanner = options.scanner,
        hooked = {},
        decorated = {},
    }, View)
    view.state:OnChange(function()
        view:Schedule()
    end)
    view.scanner:OnChange(function()
        view:Schedule()
    end)
    view.settings:OnChange(function(key)
        if key == "bagOutlines" or key == "cornerMarkers" then
            view:Schedule()
        end
    end)
    return view
end

local function method(object, name, ...)
    if type(object) ~= "table" or type(object[name]) ~= "function" then
        return nil
    end
    local ok, value = pcall(object[name], object, ...)
    return ok and value or nil
end

-- Every bag frame there is (shown or not).
function View:Frames()
    local environment = self.environment
    local frames = {}
    if type(environment.ContainerFrameCombinedBags) == "table" then
        table.insert(frames, environment.ContainerFrameCombinedBags)
    end
    local index
    for index = 1, BagOverlay.FRAMES do
        local frame = environment["ContainerFrame" .. index]
        if type(frame) == "table" then
            table.insert(frames, frame)
        end
    end
    return frames
end

-- Hooks each bag frame's OnShow and its update, so outlines follow.
function View:Start()
    local hooksecurefunc = self.environment.hooksecurefunc
    local frames = self:Frames()
    local index
    for index = 1, #frames do
        local frame = frames[index]
        if not self.hooked[frame] then
            self.hooked[frame] = true
            if type(frame.HookScript) == "function" then
                pcall(frame.HookScript, frame, "OnShow", function()
                    self:Schedule()
                end)
            end
            if type(hooksecurefunc) == "function" and type(frame.UpdateItems) == "function" then
                pcall(hooksecurefunc, frame, "UpdateItems", function()
                    self:Schedule()
                end)
            end
        end
    end
    if type(hooksecurefunc) == "function" and type(self.environment.ContainerFrame_Update) == "function" then
        pcall(hooksecurefunc, "ContainerFrame_Update", function()
            self:Schedule()
        end)
    end
    self:Refresh()
end

-- Refreshes once, on the next frame.
function View:Schedule()
    if self.scheduled then
        return
    end
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        self.scheduled = true
        timer.After(0, function()
            self.scheduled = false
            self:Refresh()
        end)
    else
        self:Refresh()
    end
end

-- A frame's item buttons, whichever way the client exposes them.
function View:Buttons(frame)
    local buttons = {}
    if type(frame.EnumerateValidItems) == "function" then
        local ok, iterator, state, start = pcall(frame.EnumerateValidItems, frame)
        if ok and type(iterator) == "function" then
            for _, button in iterator, state, start do
                table.insert(buttons, button)
            end
            return buttons, "EnumerateValidItems"
        end
    end
    if type(frame.Items) == "table" then
        local index
        for index = 1, #frame.Items do
            table.insert(buttons, frame.Items[index])
        end
        return buttons, "Items"
    end
    local name = method(frame, "GetName")
    if type(name) == "string" then
        local index = 1
        while type(self.environment[name .. "Item" .. index]) == "table" do
            table.insert(buttons, self.environment[name .. "Item" .. index])
            index = index + 1
        end
        return buttons, "named"
    end
    return buttons, "none"
end

function View:Slot(frame, button)
    local bag = method(button, "GetBagID")
    if bag == nil then
        bag = method(frame, "GetID")
    end
    return bag, method(button, "GetID")
end

-- The overlay on one button: four edges and a corner marker.
function View:Overlay(button)
    if button.edcOverlay ~= nil then
        return button.edcOverlay
    end
    local overlay = self.environment.CreateFrame("Frame", nil, button)
    overlay:SetAllPoints(button)
    if type(button.GetFrameLevel) == "function" then
        pcall(overlay.SetFrameLevel, overlay, (button:GetFrameLevel() or 0) + 2)
    end
    local edge = BagOverlay.EDGE
    local function side(a, b, width, height)
        local texture = overlay:CreateTexture(nil, "OVERLAY")
        texture:SetTexture(Theme.TEXTURES.white)
        texture:SetPoint(a, overlay, a, 0, 0)
        texture:SetPoint(b, overlay, b, 0, 0)
        if width ~= nil then
            texture:SetWidth(width)
        else
            texture:SetHeight(height)
        end
        return texture
    end
    overlay.edges = {
        side("TOPLEFT", "TOPRIGHT", nil, edge),
        side("BOTTOMLEFT", "BOTTOMRIGHT", nil, edge),
        side("TOPLEFT", "BOTTOMLEFT", edge, nil),
        side("TOPRIGHT", "BOTTOMRIGHT", edge, nil),
    }
    -- Top-left, clear of the stack count in the bottom-right.
    overlay.marker = overlay:CreateFontString(nil, "OVERLAY")
    local ok = pcall(overlay.marker.SetFont, overlay.marker, Theme.FONTS.semibold, 14, "OUTLINE")
    if not ok then
        pcall(overlay.marker.SetFontObject, overlay.marker, "NumberFontNormal")
    end
    overlay.marker:SetPoint("TOPLEFT", overlay, "TOPLEFT", 3, -1)
    overlay:Hide()
    button.edcOverlay = overlay
    return overlay
end

function View:Decorate(button, color)
    if color == nil then
        if button.edcOverlay ~= nil then
            button.edcOverlay:Hide()
        end
        return
    end
    local overlay = self:Overlay(button)
    local index
    for index = 1, #overlay.edges do
        overlay.edges[index]:SetVertexColor(Theme.Color(BagOverlay.COLORS[color]))
    end
    local marker = self.settings:Get("cornerMarkers") and OutlineAllocation.Marker(color) or nil
    if marker ~= nil then
        overlay.marker:SetText(marker)
        overlay.marker:SetTextColor(Theme.Color(BagOverlay.COLORS[color]))
        overlay.marker:Show()
    else
        overlay.marker:SetText("")
        overlay.marker:Hide()
    end
    overlay:Show()
end

-- Draws every shown bag frame's outlines.
function View:Refresh()
    local outlines = {}
    if self.settings:Get("bagOutlines") then
        outlines = OutlineAllocation.Allocate(self.state:Requirements(), self.scanner.slots or {})
    end
    self.outlines = outlines
    local frames = self:Frames()
    local index
    for index = 1, #frames do
        local frame = frames[index]
        if method(frame, "IsShown") then
            local buttons = self:Buttons(frame)
            local buttonIndex
            for buttonIndex = 1, #buttons do
                local button = buttons[buttonIndex]
                local bag, slot = self:Slot(frame, button)
                local color = (bag ~= nil and slot ~= nil) and outlines[OutlineAllocation.Key(bag, slot)] or nil
                self:Decorate(button, color)
            end
        end
    end
end

-- `/edc probe bagframes`: what EDC hooked and drew.
function View:ProbeLines()
    local hooked = 0
    for _ in pairs(self.hooked) do
        hooked = hooked + 1
    end
    local outlined = 0
    for _ in pairs(self.outlines or {}) do
        outlined = outlined + 1
    end
    return {
        "EDC outlines: setting " .. tostring(self.settings:Get("bagOutlines")) .. ", markers "
            .. tostring(self.settings:Get("cornerMarkers")) .. ", frames hooked " .. hooked
            .. ", stacks outlined " .. outlined,
    }
end
