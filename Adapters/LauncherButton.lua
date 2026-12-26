local _, addon = ...

-- The launcher: a round crosshair button that appears in rested areas and
-- opens the Kit check out of itself. It's drawn like the window's header
-- icon (gunmetal disc, its edge, the accent crosshair) and sits on the same
-- saved spot, so the window grows out of it and folds back into it. It is a
-- plain frame with round textures, not a minimap icon.
--
-- It shows on entering any rested area (IsResting and PLAYER_UPDATE_RESTING,
-- also checked at login, on reload and after a loading screen) and hides
-- when rest ends, unless the window is open. Resting in a sleeping bag out
-- in the wild doesn't count: there's nowhere to restock there. It's always there in a rested
-- area, except in an excluded place, or after a right-click (until the next
-- rest entry). While something is short or over a limit and
-- the window is folded, a soft red halo pulses around it. It fades in and
-- out on entering and leaving rest. It sits above the window and looks just
-- like the window's header icon on the same spot, so opening and folding are
-- a swap: the Kit check grows out from underneath the button, which stays
-- until the window is in place and then goes; folding brings the button
-- back at once, then the window shrinks away under it. LauncherState decides; this file only gathers the facts and
-- draws.
--
-- Opening by itself: on entering a rested area with something short or
-- over, and "Open when something's short" on, the Kit check opens out of
-- the button a moment later (AUTO_DELAY, so the bags have been counted).
-- AutoOpenPolicy holds the rules: never in combat (it waits for combat to
-- end), in an instance, in an excluded place, or while suppressed. Any open
-- or dismissal starts suppression. Best guess for an instance:
-- IsInInstance; for combat: InCombatLockdown, then UnitAffectingCombat.
--
-- Opening at the bank, a merchant or the mailbox: TryPlaceOpen, when
-- there's an errand there (PlaceJobs), skipping the quiet period.
--
-- Combat: the button and window are plain (not secure) frames, so the game
-- doesn't restrict showing them in combat. Best guess: the button stays
-- shown and clicking it opens the window at once.
local Theme = addon.Theme
local LauncherState = addon.LauncherState

local LauncherButton = {
    SIZE = 40,
    -- The red pulse: one slow breath every PULSE_SECONDS, never fully dark.
    PULSE_SECONDS = 2.4,
    PULSE_MIN = 0.1,
    PULSE_MAX = 0.55,
    -- The halo texture's size: its brightest part is right at the button's
    -- edge (see tools/make-textures.lua).
    GLOW_SIZE = 64,
    -- Fading in and out.
    FADE_SECONDS = 0.2,
    EVENT_HISTORY = 6,
    EVENTS = { "PLAYER_UPDATE_RESTING", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED",
        "ZONE_CHANGED_INDOORS", "PLAYER_REGEN_ENABLED" },
    -- The open letter's attachments changed (both clients have it; each
    -- registration is guarded): the letter credit, and so the Supply glow,
    -- follows.
    -- MAIL_SHOW hooks the To box once the mail frame is surely loaded.
    LETTER_EVENTS = { "MAIL_SEND_INFO_UPDATE", "MAIL_SHOW" },
    AUTO_DELAY = 1,
    -- Buffs that mean the rest is a camp in the wild, not a town or inn:
    -- Forever's sleeping bag "Resting" (seen with /edc probe auras; an inn
    -- doesn't give it).
    CAMP_AURAS = { 1331671 },
    -- Best guess: a soft open sound present on both clients.
    SOUND = 839,
}
addon.LauncherButton = LauncherButton

local View = {}
View.__index = View

-- options: environment, settings (SettingsModel), state (CarryState),
-- window (EdcWindow), now (function -> seconds), exclusions (Exclusions
-- store, optional)
function LauncherButton.Create(options)
    local view = setmetatable({
        environment = options.environment,
        settings = options.settings,
        state = options.state,
        window = options.window,
        supplyJob = options.supplyJob,
        now = options.now or function()
            return 0
        end,
        exclusions = options.exclusions,
        presenceListeners = {},
        putAway = false,
        resting = false,
        events = {},
        elapsed = 0,
        alpha = 0,
        targetAlpha = 0,
    }, View)
    view.policy = addon.AutoOpenPolicy.Create(view.now)
    view.window:SetLauncher(view)
    view.window:OnVisibility(function(shown, reason)
        -- Opening (by itself or by hand) and dismissing both suppress.
        view.policy:Suppress()
        if shown then
            -- /edc or the minimap button: back to normal after a right-click.
            view.putAway = false
        else
            view.folding = false
        end
        view:Refresh()
    end)
    view.settings:OnChange(function(key)
        if key == "windowPosition" or key == "windowScale" then
            if not view.dragging then
                view:ApplyPosition()
            end
        elseif key == "buttonInRestedAreas" or key == "locked" then
            view:Refresh()
        end
    end)
    view.state:OnChange(function()
        view:Refresh()
    end)
    if view.exclusions ~= nil then
        view.exclusions:OnChange(function()
            view:Refresh()
        end)
    end
    return view
end

function View:CreateFrame(frameType, parent, name)
    return self.environment.CreateFrame(frameType, name, parent)
end

-- Whether the player is camping: one of CAMP_AURAS is on them. Asks
-- C_UnitAuras.GetPlayerAuraBySpellID where it exists, else reads the buffs
-- by index (C_UnitAuras or UnitBuff); without either, never camping.
function View:IsCamping()
    local environment = self.environment
    local unitAuras = type(environment.C_UnitAuras) == "table" and environment.C_UnitAuras or {}
    local wanted = {}
    local index
    for index = 1, #LauncherButton.CAMP_AURAS do
        local spellId = LauncherButton.CAMP_AURAS[index]
        wanted[spellId] = true
        if type(unitAuras.GetPlayerAuraBySpellID) == "function" then
            local ok, aura = pcall(unitAuras.GetPlayerAuraBySpellID, spellId)
            if ok and aura ~= nil then
                return true
            end
        end
    end
    if type(unitAuras.GetPlayerAuraBySpellID) == "function" then
        return false
    end
    for index = 1, 40 do
        local spellId
        if type(unitAuras.GetAuraDataByIndex) == "function" then
            local ok, aura = pcall(unitAuras.GetAuraDataByIndex, "player", index, "HELPFUL")
            if not ok or type(aura) ~= "table" then
                return false
            end
            spellId = aura.spellId
        elseif type(environment.UnitBuff) == "function" then
            local results = { pcall(environment.UnitBuff, "player", index, "HELPFUL") }
            if not results[1] or results[2] == nil then
                return false
            end
            spellId = results[11]
        else
            return false
        end
        if wanted[spellId] then
            return true
        end
    end
    return false
end

-- Whether the player is resting in a place to restock: IsResting, but not
-- in a sleeping bag (IsCamping). Best guess: IsResting exists on both
-- clients; without it, never resting (the button then never shows by
-- itself, and /edc still works).
function View:IsResting()
    local isResting = self.environment.IsResting
    if type(isResting) ~= "function" then
        return false
    end
    local ok, resting = pcall(isResting)
    return ok and resting == true and not self:IsCamping()
end

-- Listens for rest changes and checks rest now (login and reload).
function View:Start()
    local button = self:Build()
    if button ~= nil then
        local index
        for index = 1, #LauncherButton.EVENTS do
            pcall(self.eventFrame.RegisterEvent, self.eventFrame, LauncherButton.EVENTS[index])
        end
        for index = 1, #LauncherButton.LETTER_EVENTS do
            pcall(self.eventFrame.RegisterEvent, self.eventFrame, LauncherButton.LETTER_EVENTS[index])
        end
        self:HookRecipient()
        -- Lying down in (or getting up from) a sleeping bag changes a buff.
        if type(self.eventFrame.RegisterUnitEvent) == "function" then
            pcall(self.eventFrame.RegisterUnitEvent, self.eventFrame, "UNIT_AURA", "player")
        else
            pcall(self.eventFrame.RegisterEvent, self.eventFrame, "UNIT_AURA")
        end
    end
    self:UpdateRest("start")
end

-- Editing the letter's To box changes whom its attachments credit, so the
-- Supply glow is worked out again. Hooked (never replaced) on the game's
-- SendMailNameEditBox; without the box or HookScript, nothing is hooked.
function View:HookRecipient()
    local box = self.environment.SendMailNameEditBox
    if self.recipientHooked or type(box) ~= "table" or type(box.HookScript) ~= "function" then
        return
    end
    self.recipientHooked = pcall(box.HookScript, box, "OnTextChanged", function()
        self:Refresh()
    end) == true
end

-- A rest event (or the start).
function View:UpdateRest(event)
    local resting = self:IsResting()
    table.insert(self.events, 1, { event = event, resting = resting, at = self.now() })
    while #self.events > LauncherButton.EVENT_HISTORY do
        table.remove(self.events)
    end
    local entered = resting and not self.resting
    if resting ~= self.resting then
        self.policy:RestChanged(resting)
    end
    if entered then
        self.putAway = false
    end
    self.resting = resting
    self:Refresh()
    if entered then
        self:After(LauncherButton.AUTO_DELAY, function()
            self:TryAutoOpen()
        end)
    end
end

function View:After(seconds, callback)
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(seconds, callback)
    else
        callback()
    end
end

local function call(environment, name, ...)
    local fn = environment[name]
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b = pcall(fn, ...)
    if not ok then
        return nil
    end
    return a, b
end

-- The zone and subzone names, as the game reports them.
function View:Zone()
    local zone = call(self.environment, "GetRealZoneText") or call(self.environment, "GetZoneText")
    local subzone = call(self.environment, "GetSubZoneText")
    return zone or "", subzone or ""
end

function View:IsExcluded()
    if self.exclusions == nil then
        return false
    end
    return self.exclusions:Matches(self:Zone())
end

function View:InCombat()
    return call(self.environment, "InCombatLockdown") == true
        or call(self.environment, "UnitAffectingCombat", "player") == true
end

function View:InInstance()
    local inInstance = call(self.environment, "IsInInstance")
    return inInstance == true
end

-- Opens the Kit check by itself if the policy allows it now.
function View:TryAutoOpen()
    local short, over = self:Counts()
    local decision = self.policy:Decide({
        enabled = self.settings:Get("buttonInRestedAreas") == true and self.settings:Get("openWhenShort") == true,
        resting = self.resting and self:IsResting(),
        short = short,
        over = over,
        windowOpen = self.window:IsShown(),
        inCombat = self:InCombat(),
        inInstance = self:InInstance(),
        excluded = self:IsExcluded(),
    })
    if decision ~= "open" or self.button == nil then
        return decision
    end
    self:Open()
    if self.settings:Get("soundOnAutoOpen") then
        pcall(self.environment.PlaySound or function() end, LauncherButton.SOUND)
    end
    return decision
end

-- A town window opened (PlaceWatcher) and `job` says whether there's an
-- errand there: opens the Kit check out of the button when it's folded,
-- the button setting and "Open when something's short" are on, and not in
-- combat. The quiet period doesn't apply (PlaceJobs.ShouldOpen). Returns
-- whether it opened.
function View:TryPlaceOpen(job)
    local open = addon.PlaceJobs.ShouldOpen({
        enabled = self.settings:Get("buttonInRestedAreas") == true and self.settings:Get("openWhenShort") == true,
        folded = self.button ~= nil and self.verdict ~= nil and self.verdict.shown == true
            and not self.window:IsShown(),
        job = job == true,
        inCombat = self:InCombat(),
    })
    if not open then
        return false
    end
    self:Open()
    if self.settings:Get("soundOnAutoOpen") then
        pcall(self.environment.PlaySound or function() end, LauncherButton.SOUND)
    end
    return true
end

-- The window may fold into the button only where the button can show.
-- Whether the button is there to fold into: in a rested area, the setting
-- on, and not an excluded place.
function View:CanFold()
    return self.resting and self.settings:Get("buttonInRestedAreas") == true and not self:IsExcluded()
        and not self.putAway
end

function View:Counts()
    local summary = self.state:Summary()
    return summary.short or #summary.stillNeed, #summary.leaveBehind
end

-- LauncherState's verdict for now.
function View:Evaluate()
    local short, over = self:Counts()
    local profile = self.state:SelectedProfile()
    return LauncherState.Evaluate({
        enabled = self.settings:Get("buttonInRestedAreas") == true,
        resting = self.resting,
        -- While the window folds, the button is already coming back.
        -- While the window grows out or folds away, the button stays.
        windowOpen = self.window:IsShown() and not self.folding and not self.opening,
        short = short,
        over = over,
        excluded = self:IsExcluded(),
        putAway = self.putAway,
        supplyJob = self.supplyJob ~= nil and self.supplyJob() == true,
        profile = profile ~= nil and profile.name or nil,
    })
end

-- Right-click: hidden until the next rest entry.
function View:PutAway()
    self.putAway = true
    self:HideTooltip()
    self:Refresh()
end

function View:Build()
    if self.button ~= nil then
        return self.button
    end
    local environment = self.environment
    if type(environment.CreateFrame) ~= "function" then
        return nil
    end
    local button = self:CreateFrame("Button", environment.UIParent, "EveryDayCarryLauncher")
    button:SetSize(LauncherButton.SIZE, LauncherButton.SIZE)
    -- One step above the window (MEDIUM), so the window grows from
    -- underneath it; below dialogs and menus.
    button:SetFrameStrata("HIGH")
    button:SetClampedToScreen(true)
    button:SetMovable(true)
    button:EnableMouse(true)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    -- The glow sits behind the disc and spills past it.
    local glow = Theme.Texture(button, "BACKGROUND", Theme.TEXTURES.glow, "glow")
    glow:SetDrawLayer("BACKGROUND", -1)
    glow:SetPoint("CENTER", button, "CENTER", 0, 0)
    glow:SetSize(LauncherButton.GLOW_SIZE, LauncherButton.GLOW_SIZE)
    glow:Hide()
    local disc = Theme.Texture(button, "BACKGROUND", Theme.TEXTURES.circle, "surface")
    disc:SetDrawLayer("BACKGROUND", 1)
    disc:SetAllPoints(button)
    local edge = Theme.Texture(button, "BORDER", Theme.TEXTURES.ring, "iconEdge")
    edge:SetAllPoints(button)
    local crosshair = Theme.Texture(button, "ARTWORK", Theme.TEXTURES.crosshair, "accent")
    crosshair:SetSize(22, 22)
    crosshair:SetPoint("CENTER", button, "CENTER", 0, 0)
    button.glow, button.edge = glow, edge

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            self:PutAway()
        else
            self:Open()
        end
    end)
    button:SetScript("OnDragStart", function()
        self:StartDrag()
    end)
    button:SetScript("OnDragStop", function()
        self:StopDrag()
    end)
    button:SetScript("OnEnter", function()
        edge:SetVertexColor(Theme.Color("label"))
        self:ShowTooltip()
    end)
    button:SetScript("OnLeave", function()
        edge:SetVertexColor(Theme.Color("iconEdge"))
        self:HideTooltip()
    end)
    button:SetScript("OnUpdate", function(_, elapsed)
        self:Fade(elapsed)
        self:Pulse(elapsed)
    end)
    button:SetAlpha(0)
    button:Hide()
    self.button = button

    local events = self:CreateFrame("Frame", environment.UIParent)
    events:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_AURA" then
            -- Buffs change all the time; only a sleeping bag matters here.
            if unit == "player" and self:IsResting() ~= self.resting then
                self:UpdateRest(event)
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if self.policy.pending then
                self:TryAutoOpen()
            end
        elseif event == "MAIL_SHOW" then
            self:HookRecipient()
        elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "MAIL_SEND_INFO_UPDATE" then
            -- A new subzone may be excluded (or not), or the letter now
            -- credits other items: the glow follows.
            self:Refresh()
        else
            self:UpdateRest(event)
        end
    end)
    self.eventFrame = events
    self:ApplyPosition()
    return button
end

-- Sits on the window's icon spot, at the window's scale.
function View:ApplyPosition()
    local button = self.button
    if button == nil then
        return
    end
    local spot = self.window:IconSpot()
    local scale = self.settings:Get("windowScale")
    button:SetScale(scale)
    button:ClearAllPoints()
    if spot ~= nil then
        button:SetPoint("CENTER", self.environment.UIParent, "BOTTOMLEFT", spot.x / scale, spot.y / scale)
    else
        button:SetPoint("CENTER", self.environment.UIParent, "CENTER", 0, 0)
    end
end

-- Dragging the button moves the window too: they share the saved spot.
function View:StartDrag()
    if self.settings:Get("locked") then
        return
    end
    self.dragging = true
    self.button:StartMoving()
end

function View:StopDrag()
    if not self.dragging then
        return
    end
    self.dragging = false
    local button = self.button
    button:StopMovingOrSizing()
    local x, y = button:GetCenter()
    if type(x) == "number" and type(y) == "number" then
        local scale = button:GetScale() or 1
        self.settings:Set("windowPosition", { x = x * scale, y = y * scale })
    end
    self:ApplyPosition()
end

-- Click: the Kit check grows out of the button, and the button hides.
function View:Open()
    self:HideTooltip()
    self.opening = true
    local opened = self.window:OpenFromLauncher(function()
        -- The window is in place, its icon right under the button: swap.
        self.opening = false
        self:Refresh(true)
    end)
    if not opened then
        self.opening = false
        self:Refresh()
    end
end

-- Redraws from the verdict; `instant` skips the fade (the open/fold swap).
function View:Refresh(instant)
    local button = self.button
    if button == nil then
        return
    end
    local verdict = self:Evaluate()
    self.verdict = verdict
    self:SetVisible(verdict.shown, instant)
    local present = self:IsPresent()
    if present ~= self.present then
        self.present = present
        local index
        for index = 1, #self.presenceListeners do
            pcall(self.presenceListeners[index], present)
        end
    end
    if verdict.glow then
        button.glow:Show()
    else
        button.glow:Hide()
        self.elapsed = 0
    end
    if self.tooltipShown then
        self:ShowTooltip()
    end
end

-- Whether EDC is on screen: the button (by the verdict, so a fade-out
-- already counts as gone) or the window.
function View:IsPresent()
    return (self.verdict ~= nil and self.verdict.shown) or self.window:IsShown() == true
end

-- listener(present) runs when the button-or-window presence changes.
function View:OnPresenceChange(listener)
    table.insert(self.presenceListeners, listener)
end

-- Fades the button in (shown) or out, then hides it once it's clear.
-- `instant`: straight to fully shown or hidden.
function View:SetVisible(shown, instant)
    local button = self.button
    if shown then
        if not button:IsShown() then
            self.alpha = 0
            button:Show()
        end
        if instant then
            self.alpha = 1
        end
        button:SetAlpha(self.alpha)
        self.targetAlpha = 1
    else
        self.targetAlpha = 0
        if instant then
            self.alpha = 0
            button:SetAlpha(0)
        end
        if self.alpha <= 0 then
            button:Hide()
        end
    end
end

-- One frame of the fade toward targetAlpha.
function View:Fade(elapsed)
    if self.alpha == self.targetAlpha then
        return
    end
    local step = (elapsed or 0) / LauncherButton.FADE_SECONDS
    if self.targetAlpha > self.alpha then
        self.alpha = math.min(self.targetAlpha, self.alpha + step)
    else
        self.alpha = math.max(self.targetAlpha, self.alpha - step)
    end
    self.button:SetAlpha(self.alpha)
    if self.alpha <= 0 and self.targetAlpha <= 0 then
        self.button:Hide()
    end
end

-- The window is about to fold back: the button is there first, fully, on
-- top of the identical header icon.
function View:BeginFold()
    self.folding = true
    self:Refresh(true)
end

-- The red pulse: a slow sine between PULSE_MIN and PULSE_MAX alpha.
function View:Pulse(elapsed)
    if self.verdict == nil or not self.verdict.glow then
        return
    end
    self.elapsed = (self.elapsed + (elapsed or 0)) % LauncherButton.PULSE_SECONDS
    local wave = (1 - math.cos(self.elapsed / LauncherButton.PULSE_SECONDS * 2 * math.pi)) / 2
    self.button.glow:SetAlpha(LauncherButton.PULSE_MIN + (LauncherButton.PULSE_MAX - LauncherButton.PULSE_MIN) * wave)
end

function View:ShowTooltip()
    local tooltip = self.environment.GameTooltip
    if type(tooltip) ~= "table" or self.button == nil then
        return
    end
    local verdict = self.verdict or self:Evaluate()
    pcall(tooltip.SetOwner, tooltip, self.button, "ANCHOR_RIGHT")
    pcall(tooltip.SetText, tooltip, verdict.lines[1], 1, 1, 1)
    pcall(tooltip.AddLine, tooltip, verdict.lines[2], 0.72, 0.75, 0.78)
    pcall(tooltip.AddLine, tooltip, verdict.lines[3], 0.54, 0.58, 0.61)
    pcall(tooltip.Show, tooltip)
    self.tooltipShown = true
end

function View:HideTooltip()
    self.tooltipShown = false
    local tooltip = self.environment.GameTooltip
    if type(tooltip) == "table" and type(tooltip.Hide) == "function" then
        pcall(tooltip.Hide, tooltip)
    end
end

-- `/edc probe rest`: the button's state and the last rest events seen.
function View:ProbeLines()
    local verdict = self:Evaluate()
    local short, over = self:Counts()
    local lines = {
        "Launcher: " .. (verdict.shown and "shown" or "hidden") .. (verdict.glow and ", glowing" or "")
            .. "; setting " .. tostring(self.settings:Get("buttonInRestedAreas"))
            .. ", resting " .. tostring(self.resting) .. ", camping " .. tostring(self:IsCamping())
            .. ", put away " .. tostring(self.putAway)
            .. ", window " .. (self.window:IsShown() and "open" or "folded")
            .. ", " .. short .. " short, " .. over .. " over",
    }
    local parts = {}
    local index
    for index = 1, #self.events do
        local entry = self.events[index]
        table.insert(parts, entry.event .. (entry.resting and " (resting)" or " (not resting)"))
    end
    table.insert(lines, "Last rest events: " .. (#parts > 0 and table.concat(parts, ", ") or "none"))
    local zone, subzone = self:Zone()
    local until_ = self.policy.suppressedUntil
    table.insert(lines, "Auto-open: setting " .. tostring(self.settings:Get("openWhenShort"))
        .. ", suppressed " .. (self.policy:IsSuppressed() and ("for " .. math.floor(until_ - self.now()) .. " s") or "no")
        .. ", waiting for combat " .. tostring(self.policy.pending)
        .. ", in instance " .. tostring(self:InInstance())
        .. ", excluded " .. tostring(self:IsExcluded()) .. " (" .. zone .. " / " .. subzone .. ")")
    return lines
end
