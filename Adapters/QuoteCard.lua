local _, addon = ...

-- The moving-out quote card: a small card where the launcher button sits
-- (or just beside it, without its own icon, when the button stays),
-- with the crosshair icon, the quote, "— attribution" (hidden when there's
-- none) and a 2 px line counting down along its bottom edge. It stays for
-- QuoteTiming.Duration, then fades over QuoteTiming.FADE. Hovering holds
-- it; clicking dismisses it; combat starting (PLAYER_REGEN_DISABLED)
-- dismisses it at once.
local Theme = addon.Theme
local QuoteTiming = addon.QuoteTiming

local QuoteCard = {
    WIDTH = 270,
    ICON = 40,
    PADDING = 12,
    TEXT_LEFT = 62,
}
addon.QuoteCard = QuoteCard

local Card = {}
Card.__index = Card

-- options: environment, settings (for the window's scale), spot (function
-- -> { x, y } or nil: the launcher's spot)
function QuoteCard.Create(options)
    return setmetatable({
        environment = options.environment,
        settings = options.settings,
        spot = options.spot,
    }, Card)
end

function Card:Build()
    local environment = self.environment
    local frame = environment.CreateFrame("Button", "EveryDayCarryQuoteCard", environment.UIParent)
    frame:SetWidth(QuoteCard.WIDTH)
    -- Where the launcher sits, at its level: above panels, below dialogs.
    frame:SetFrameStrata("HIGH")
    frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    Theme.Fill(frame, "surface")
    Theme.Border(frame, "divider")
    local icon = environment.CreateFrame("Frame", nil, frame)
    icon:SetSize(QuoteCard.ICON, QuoteCard.ICON)
    icon:SetPoint("TOPLEFT", frame, "TOPLEFT", QuoteCard.PADDING, -QuoteCard.PADDING)
    Theme.Texture(icon, "BACKGROUND", Theme.TEXTURES.circle, "background"):SetAllPoints(icon)
    Theme.Texture(icon, "BORDER", Theme.TEXTURES.ring, "iconEdge"):SetAllPoints(icon)
    local crosshair = Theme.Texture(icon, "ARTWORK", Theme.TEXTURES.crosshair, "accent")
    crosshair:SetSize(22, 22)
    crosshair:SetPoint("CENTER", icon, "CENTER", 0, 0)
    frame.icon = icon
    frame.quote = Theme.Text(frame, "", "regular", 13, "text")
    frame.quote:SetPoint("TOPLEFT", frame, "TOPLEFT", QuoteCard.TEXT_LEFT, -QuoteCard.PADDING)
    frame.quote:SetPoint("RIGHT", frame, "RIGHT", -QuoteCard.PADDING, 0)
    frame.quote:SetJustifyH("LEFT")
    frame.quote:SetWordWrap(true)
    frame.by = Theme.Text(frame, "", "regular", 11, "label")
    frame.by:SetPoint("TOPLEFT", frame.quote, "BOTTOMLEFT", 0, -6)
    frame.by:SetPoint("RIGHT", frame, "RIGHT", -QuoteCard.PADDING, 0)
    frame.by:SetJustifyH("LEFT")
    frame.bar = Theme.Texture(frame, "OVERLAY", nil, "accent")
    frame.bar:SetHeight(2)
    frame.bar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    frame:SetScript("OnEnter", function()
        self.hovered = true
        frame:SetAlpha(1)
    end)
    frame:SetScript("OnLeave", function()
        self.hovered = false
    end)
    frame:SetScript("OnClick", function()
        self:Dismiss()
    end)
    frame:SetScript("OnUpdate", function(_, elapsed)
        self:Step(elapsed)
    end)
    frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            self:Dismiss()
        end
    end)
    pcall(frame.RegisterEvent, frame, "PLAYER_REGEN_DISABLED")
    frame:Hide()
    self.frame = frame
end

-- Shows `quote` ({ text, by }) on the launcher's spot, or beside the button
-- when `besideButton` (the button stays: no icon of its own).
function Card:Show(quote, besideButton)
    if quote == nil then
        return
    end
    if self.frame == nil then
        self:Build()
    end
    local frame = self.frame
    self.besideButton = besideButton == true
    local left = self.besideButton and QuoteCard.PADDING or QuoteCard.TEXT_LEFT
    if self.besideButton then
        frame.icon:Hide()
    else
        frame.icon:Show()
    end
    -- An explicit width, so the game knows where the quote wraps before
    -- the card is laid out (anchors alone give it one long line at first).
    local textWidth = QuoteCard.WIDTH - left - QuoteCard.PADDING
    frame.quote:ClearAllPoints()
    frame.quote:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -QuoteCard.PADDING)
    frame.quote:SetWidth(textWidth)
    frame.by:SetWidth(textWidth)
    frame.quote:SetText("“" .. quote.text .. "”")
    if quote.by ~= nil and quote.by ~= "" then
        frame.by:SetText("— " .. quote.by)
        frame.by:Show()
    else
        frame.by:SetText("")
        frame.by:Hide()
    end
    self:Fit()
    self:Place()
    self.quote = quote
    self.duration = QuoteTiming.Duration(quote.text)
    self.elapsed, self.hovered = 0, false
    frame.bar:SetWidth(QuoteCard.WIDTH)
    frame:SetAlpha(1)
    frame:Show()
end

-- Sizes the card to the quote and attribution. Run on show and on each
-- frame after (the measured height can change once the text is drawn).
function Card:Fit()
    local frame = self.frame
    local quoteHeight = tonumber((frame.quote:GetStringHeight())) or 16
    local byHeight = frame.by:IsShown() and ((tonumber((frame.by:GetStringHeight())) or 13) + 6) or 0
    local height = math.max(QuoteCard.ICON, quoteHeight + byHeight) + QuoteCard.PADDING * 2
    if height ~= self.height then
        self.height = height
        frame:SetHeight(height)
    end
end

-- The card's icon sits where the button's center is.
function Card:Place()
    local frame = self.frame
    local scale = self.settings:Get("windowScale")
    local spot = self.spot and self.spot() or nil
    frame:SetScale(scale)
    frame:ClearAllPoints()
    local offset = QuoteCard.PADDING + QuoteCard.ICON / 2
    if spot ~= nil and self.besideButton then
        -- Just right of the button, centered on it.
        frame:SetPoint("LEFT", self.environment.UIParent, "BOTTOMLEFT", spot.x / scale + QuoteCard.ICON / 2 + 8,
            spot.y / scale)
    elseif spot ~= nil then
        frame:SetPoint("TOPLEFT", self.environment.UIParent, "BOTTOMLEFT", spot.x / scale - offset,
            spot.y / scale + offset)
    else
        frame:SetPoint("CENTER", self.environment.UIParent, "CENTER", 0, 0)
    end
end

function Card:IsShown()
    return self.frame ~= nil and self.frame:IsShown() == true
end

-- Runs every frame while shown: count down (held while hovered), then fade.
function Card:Step(elapsed)
    if not self:IsShown() then
        return
    end
    self:Fit()
    if self.hovered then
        return
    end
    self.elapsed = self.elapsed + (elapsed or 0)
    local remaining = math.max(0, 1 - self.elapsed / self.duration)
    self.frame.bar:SetWidth(math.max(0.01, QuoteCard.WIDTH * remaining))
    if self.elapsed >= self.duration then
        local fading = (self.elapsed - self.duration) / QuoteTiming.FADE
        if fading >= 1 then
            self:Dismiss()
        else
            self.frame:SetAlpha(1 - fading)
        end
    end
end

function Card:Dismiss()
    if self.frame ~= nil then
        self.frame:Hide()
    end
    self.hovered = false
end
