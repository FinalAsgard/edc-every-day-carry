local addonName, addon = ...

-- The one EDC window, drawn as in the design canvas. It has two views that
-- switch in place with ✎:
--   compact   the Kit check (KitCheck), or a placeholder without one
--   expanded  a side panel (Base loadout, Mission profiles, My lists,
--             Library; Settings and the version at the bottom) and the
--             selected page
-- The header starts with the round crosshair icon. The window's saved
-- position is that icon's spot, so the launcher button (LauncherButton)
-- sits exactly on it: the window grows out of the button and folds back
-- into it. ✕ and the icon step down (the expanded window back to the Kit
-- check; from the Kit check, ✕ closes, the icon folds into the button), and so does Escape. The frame is built the first
-- time it's shown.
local Theme = addon.Theme
local WindowModel = addon.WindowModel
local SettingsModel = addon.SettingsModel

local EdcWindow = {
    COMPACT = { width = 380, height = 300 },
    EXPANDED = { width = 900, height = 640 },
    HEADER_HEIGHT = 64,
    SIDEBAR_WIDTH = 200,
    -- Two columns of Settings cards fill the 700-pixel content area:
    -- 20 + 322 + 16 + 322 + 20.
    CARD_WIDTH = 322,
    -- Each settings section's column; cards from settingsCards go to the
    -- shorter one.
    SETTINGS_COLUMNS = { kitCheck = 1, bags = 1, window = 2 },
    ROW_HEIGHT = 40,
    FONT_REFRESH_SECONDS = 0.5,
    SETTINGS_GAP = 16,
    SETTINGS_STEP = 40,
    -- Growing out of the launcher button, and folding back into it, from
    -- ANIMATION_FROM of full size. Growing eases out (it slows as it settles
    -- into place); folding eases in. The fade is quicker than the scale:
    -- opening, the window is solid well before it lands; folding, it fades
    -- only at the end.
    GROW_SECONDS = 0.24,
    FOLD_SECONDS = 0.18,
    FADE_SECONDS = 0.1,
    ANIMATION_FROM = 0.1,
    -- With no saved spot, the window's top-left sits this far from the
    -- screen's middle (frame units), so the icon is ICON_X/ICON_Y further.
    DEFAULT_OFFSET = { x = -190, y = 220 },
    PLACEHOLDERS = {
        compact = "Nothing to check yet. Your base list and modifier lists arrive in a later update; ✎ opens the editor.",
        base = "This character's base list arrives in a later update.",
        profiles = "Mission profiles arrive in a later update.",
        lists = "Your modifier lists arrive in a later update.",
        library = "The account-wide list library arrives in a later update.",
    },
}
addon.EdcWindow = EdcWindow

local Window = {}
Window.__index = Window

-- options:
--   environment  the game's globals
--   settings     the SettingsModel
--   model        the WindowModel
--   version      the add-on's version text
--   subtitle     function() -> the line under the title (the character)
--   views        optional { compact = KitCheck, base = BaseEditor,
--                lists = MyLists, library = LibraryBrowser }: each has Build(parent) -> frame and
--                Refresh(); the compact view also has Height() and calls its
--                onLayout when that changes; a page view with Reset() has it
--                called when its side-panel button is clicked
--   settingsCards optional cards after the switches on the Settings page,
--                each with Build(parent, width, overlay) -> frame (the
--                Characters card); overlay is the page, for its dialogs. A
--                card calls its onLayout when its height changes. The page
--                scrolls when the cards don't fit.
function EdcWindow.Create(options)
    local window = setmetatable({
        environment = options.environment,
        settings = options.settings,
        model = options.model,
        version = options.version or "unknown",
        subtitleOf = options.subtitle or function()
            return ""
        end,
        frameName = addonName .. "Window",
        views = options.views or {},
        visibilityListeners = {},
        settingsCards = options.settingsCards or {},
        switches = {},
    }, Window)
    window.settings:OnChange(function(key)
        window:OnSettingChanged(key)
    end)
    return window
end

-- "EDC – Kit check" drawn as the canvas does: upper case, with the short name
-- and the dash muted.
local function formatTitle(title)
    local short, name = string.match(title, "^(.-) – (.+)$")
    if short == nil then
        return string.upper(title)
    end
    return "|cff8a939b" .. string.upper(short) .. "|r |cff4a535c–|r " .. string.upper(name)
end

function Window:CreateFrame(frameType, parent, name)
    return self.environment.CreateFrame(frameType, name, parent)
end

-- A small square header button showing `icon`; muted until hovered.
function Window:IconButton(parent, icon, iconSize, onClick)
    local button = self:CreateFrame("Button", parent)
    button:SetSize(28, 28)
    button.pressed = Theme.Fill(button, "raised")
    button.pressed:Hide()
    local texture = Theme.Texture(button, "ARTWORK", icon, "muted")
    texture:SetSize(iconSize, iconSize)
    texture:SetPoint("CENTER", button, "CENTER", 0, 0)
    button.icon = texture
    button:SetScript("OnEnter", function()
        texture:SetVertexColor(Theme.Color("text"))
        self:ShowTooltip(button)
    end)
    button:SetScript("OnLeave", function()
        if not button.isPressed then
            texture:SetVertexColor(Theme.Color("muted"))
        end
        self:HideTooltip()
    end)
    button:SetScript("OnClick", onClick)
    return button
end

-- A one-line tooltip under a header button (button.tooltip), where the
-- client has GameTooltip.
function Window:ShowTooltip(button)
    local tooltip = self.environment.GameTooltip
    if type(tooltip) ~= "table" or button.tooltip == nil then
        return
    end
    pcall(tooltip.SetOwner, tooltip, button, "ANCHOR_BOTTOM")
    pcall(tooltip.SetText, tooltip, button.tooltip)
    pcall(tooltip.Show, tooltip)
end

function Window:HideTooltip()
    local tooltip = self.environment.GameTooltip
    if type(tooltip) == "table" and type(tooltip.Hide) == "function" then
        pcall(tooltip.Hide, tooltip)
    end
end

local function setPressed(button, pressed)
    button.isPressed = pressed
    if pressed then
        button.pressed:Show()
        button.icon:SetVertexColor(Theme.Color("text"))
    else
        button.pressed:Hide()
        button.icon:SetVertexColor(Theme.Color("muted"))
    end
end

function Window:BuildHeader(frame)
    -- The round crosshair icon: gunmetal disc, its edge, the accent crosshair.
    local icon = self:CreateFrame("Button", frame)
    icon:SetSize(40, 40)
    icon:SetPoint("CENTER", frame, "TOPLEFT", WindowModel.ICON_X, -WindowModel.ICON_Y)
    local disc = Theme.Texture(icon, "BACKGROUND", Theme.TEXTURES.circle, "surface")
    disc:SetAllPoints(icon)
    local edge = Theme.Texture(icon, "BORDER", Theme.TEXTURES.ring, "iconEdge")
    edge:SetAllPoints(icon)
    local crosshair = Theme.Texture(icon, "ARTWORK", Theme.TEXTURES.crosshair, "accent")
    crosshair:SetSize(22, 22)
    crosshair:SetPoint("CENTER", icon, "CENTER", 0, 0)
    -- Expanded → Kit check → folded away.
    icon:SetScript("OnClick", function()
        self:StepDown()
    end)
    icon:RegisterForDrag("LeftButton")
    icon:SetScript("OnDragStart", function()
        self:StartDrag()
    end)
    icon:SetScript("OnDragStop", function()
        self:StopDrag()
    end)
    self.icon = icon

    self.title = Theme.Text(frame, "", "semibold", 17, "text")
    self.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -4)
    self.subtitle = Theme.Text(frame, "", "regular", 11, "muted")
    self.subtitle:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -3)

    -- ✕ on the expanded window goes back to the Kit check; on the Kit check
    -- it closes.
    self.closeButton = self:IconButton(frame, Theme.TEXTURES.close, 14, function()
        self:Close()
    end)
    self.closeButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -16)
    self.settingsButton = self:IconButton(frame, Theme.TEXTURES.gear, 15, function()
        self:OpenSettings()
    end)
    self.settingsButton.tooltip = "Settings"
    self.settingsButton:SetPoint("RIGHT", self.closeButton, "LEFT", -2, 0)
    self.editButton = self:IconButton(frame, Theme.TEXTURES.pencil, 15, function()
        self:ToggleView()
    end)
    self.editButton.tooltip = "Edit loadouts"
    self.editButton:SetPoint("RIGHT", self.settingsButton, "LEFT", -2, 0)

    local divider = Theme.Texture(frame, "BORDER", nil, "divider")
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -EdcWindow.HEADER_HEIGHT)
    divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -EdcWindow.HEADER_HEIGHT)
end

-- A small upper-case grey section label.
local function sectionLabel(parent, text)
    return Theme.Text(parent, string.upper(text), "semibold", 12, "label")
end

-- A page with a label and one line of placeholder text.
function Window:PlaceholderPage(parent, label, text)
    local page = self:CreateFrame("Frame", parent)
    page:SetAllPoints(parent)
    local heading = sectionLabel(page, label)
    heading:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -18)
    local body = Theme.Text(page, text, "regular", 12, "muted")
    body:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -10)
    body:SetPoint("RIGHT", page, "RIGHT", -20, 0)
    body:SetJustifyH("LEFT")
    page.body = body
    return page
end

function Window:BuildCompact(frame)
    local compact = self:CreateFrame("Frame", frame)
    compact:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -EdcWindow.HEADER_HEIGHT)
    compact:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    local view = self.views.compact
    if view ~= nil then
        self.compact = view:Build(compact)
        view.onLayout = function()
            self:FitCompact()
        end
    else
        self.compact = self:PlaceholderPage(compact, "Kit check", EdcWindow.PLACEHOLDERS.compact)
    end
    self.compactHost = compact
end

-- One side-panel button.
function Window:NavButton(parent, page)
    local button = self:CreateFrame("Button", parent)
    button:SetSize(EdcWindow.SIDEBAR_WIDTH - 20, 36)
    button.fill = Theme.Fill(button, "selected")
    button.fill:Hide()
    button.label = Theme.Text(button, page.label, "regular", 12, "soft")
    button.label:SetPoint("LEFT", button, "LEFT", 10, 0)
    button:SetScript("OnClick", function()
        self:ShowPage(page.id)
    end)
    button.pageId = page.id
    return button
end

-- A switch (32 x 18) bound to boolean setting `key`.
function Window:Switch(parent, key)
    local switch = self:CreateFrame("Button", parent)
    switch:SetSize(32, 18)
    switch.track = Theme.Texture(switch, "BACKGROUND", Theme.TEXTURES.pill, "raised")
    switch.track:SetAllPoints(switch)
    switch.knob = Theme.Texture(switch, "ARTWORK", Theme.TEXTURES.circle, "faint")
    switch.knob:SetSize(12, 12)
    switch:SetScript("OnClick", function()
        self.settings:Set(key, not self.settings:Get(key))
    end)
    switch.key = key
    self.switches[key] = switch
    return switch
end

local function showSwitch(switch, on)
    switch.on = on
    switch.track:SetVertexColor(Theme.Color(on and "switchOn" or "raised"))
    switch.knob:SetVertexColor(Theme.Color(on and "text" or "faint"))
    switch.knob:ClearAllPoints()
    switch.knob:SetPoint("LEFT", switch, "LEFT", on and 17 or 3, 0)
end

-- One settings card: its label, then a row per setting.
function Window:SettingsCard(parent, section)
    local card = self:CreateFrame("Frame", parent)
    Theme.Fill(card, "surface")
    Theme.Border(card, "divider")
    card:SetWidth(EdcWindow.CARD_WIDTH)
    local heading = sectionLabel(card, section.label)
    heading:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -14)
    local top = -34
    local index
    for index = 1, #section.entries do
        local definition = section.entries[index]
        local row = self:CreateFrame("Frame", card)
        row:SetPoint("TOPLEFT", card, "TOPLEFT", 16, top)
        row:SetPoint("TOPRIGHT", card, "TOPRIGHT", -16, top)
        row:SetHeight(EdcWindow.ROW_HEIGHT)
        local label = Theme.Text(row, definition.label, "regular", 12, "text")
        if definition.hint ~= nil then
            label:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -5)
            local hint = Theme.Text(row, definition.hint, "regular", 11, "label")
            hint:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
            hint:SetPoint("RIGHT", row, "RIGHT", -44, 0)
            hint:SetJustifyH("LEFT")
        else
            label:SetPoint("LEFT", row, "LEFT", 0, 0)
        end
        if definition.kind == "boolean" then
            self:Switch(row, definition.key):SetPoint("RIGHT", row, "RIGHT", 0, 0)
        end
        top = top - EdcWindow.ROW_HEIGHT
    end
    card:SetHeight(-top + 10)
    return card
end

function Window:BuildSettingsPage(parent)
    local page = self:CreateFrame("Frame", parent)
    page:SetAllPoints(parent)
    local scroll = self:CreateFrame("ScrollFrame", page)
    scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    local content = self:CreateFrame("Frame", scroll)
    content:SetSize(EdcWindow.CARD_WIDTH * 2 + EdcWindow.SETTINGS_GAP + 40, 1)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local range = math.max(0, (content.contentHeight or 0) - self:SettingsViewHeight())
        local offset = math.max(0, math.min(range, (scroll.offset or 0) - delta * EdcWindow.SETTINGS_STEP))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    self.settingsScroll, self.settingsContent = scroll, content
    self.settingsFrames = {}
    local sections = SettingsModel.Sections()
    local index
    for index = 1, #sections do
        local card = self:SettingsCard(content, sections[index])
        card.column = EdcWindow.SETTINGS_COLUMNS[sections[index].id] or 1
        table.insert(self.settingsFrames, card)
    end
    for index = 1, #self.settingsCards do
        local view = self.settingsCards[index]
        view.onLayout = function()
            self:LayoutSettings()
        end
        table.insert(self.settingsFrames, view:Build(content, EdcWindow.CARD_WIDTH, page))
    end
    self:LayoutSettings()
    return page
end

function Window:SettingsViewHeight()
    local scroll = self.settingsScroll
    local height = type(scroll.GetHeight) == "function" and scroll:GetHeight() or nil
    return tonumber(height) or 0
end

-- Stacks the Settings cards in two columns and sizes the scrolled content
-- to the taller one.
function Window:LayoutSettings()
    if self.settingsContent == nil then
        return
    end
    local content = self.settingsContent
    local gap = EdcWindow.SETTINGS_GAP
    local bottoms = { gap, gap }
    local index
    for index = 1, #self.settingsFrames do
        local card = self.settingsFrames[index]
        local column = card.column
        if column == nil then
            column = bottoms[2] < bottoms[1] and 2 or 1
        end
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", content, "TOPLEFT", 20 + (column - 1) * (EdcWindow.CARD_WIDTH + gap),
            -bottoms[column])
        bottoms[column] = bottoms[column] + (tonumber(card:GetHeight()) or 0) + gap
    end
    local y = math.max(bottoms[1], bottoms[2])
    content.contentHeight = y
    content:SetHeight(math.max(1, y))
    Theme.ClampScroll(self.settingsScroll, y, self:SettingsViewHeight())
end

function Window:BuildExpanded(frame)
    local expanded = self:CreateFrame("Frame", frame)
    expanded:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -EdcWindow.HEADER_HEIGHT)
    expanded:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    self.expanded = expanded

    local sidebar = self:CreateFrame("Frame", expanded)
    sidebar:SetPoint("TOPLEFT", expanded, "TOPLEFT", 0, 0)
    sidebar:SetPoint("BOTTOMLEFT", expanded, "BOTTOMLEFT", 0, 0)
    sidebar:SetWidth(EdcWindow.SIDEBAR_WIDTH)
    local edge = Theme.Texture(sidebar, "BORDER", nil, "divider")
    edge:SetWidth(1)
    edge:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", 0, 0)
    edge:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", 0, 0)

    self.versionText = Theme.Text(sidebar, addon.Identity.shortName .. " v" .. self.version, "regular", 11, "faint")
    self.versionText:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 20, 14)

    local content = self:CreateFrame("Frame", expanded)
    content:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 0, 0)
    content:SetPoint("BOTTOMRIGHT", expanded, "BOTTOMRIGHT", 0, 0)

    self.navButtons, self.pages = {}, {}
    local top = -12
    local bottoms = {}
    local index
    for index = 1, #WindowModel.PAGES do
        local page = WindowModel.PAGES[index]
        local button = self:NavButton(sidebar, page)
        if page.bottom then
            table.insert(bottoms, button)
        else
            button:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 10, top)
            top = top - 38
        end
        self.navButtons[page.id] = button
        if page.id == "settings" then
            self.pages[page.id] = self:BuildSettingsPage(content)
        elseif page.id == "manual" and addon.FieldManualPage ~= nil then
            self.pages[page.id] = addon.FieldManualPage.Build(self, content)
        elseif self.views[page.id] ~= nil then
            self.pages[page.id] = self.views[page.id]:Build(content)
        else
            self.pages[page.id] = self:PlaceholderPage(content, page.label, EdcWindow.PLACEHOLDERS[page.id])
        end
    end
    -- The bottom pages stack up from the version: the last (Settings) lowest.
    for index = #bottoms, 1, -1 do
        if index == #bottoms then
            bottoms[index]:SetPoint("BOTTOMLEFT", self.versionText, "TOPLEFT", -10, 6)
        else
            bottoms[index]:SetPoint("BOTTOMLEFT", bottoms[index + 1], "TOPLEFT", 0, 2)
        end
    end
end

-- Builds the frame once. Returns it, or nil when the client can't make frames.
function Window:Build()
    if self.frame ~= nil then
        return self.frame
    end
    local environment = self.environment
    if type(environment.CreateFrame) ~= "function" then
        return nil
    end
    local frame = self:CreateFrame("Frame", environment.UIParent, self.frameName)
    frame:Hide()
    -- A normal panel: the bank, bags and other windows (MEDIUM) can cover
    -- it, and clicking it brings it to the front (Toplevel). Its menus and
    -- confirms sit higher (DIALOG and up), so they stay above it.
    frame:SetFrameStrata("MEDIUM")
    if type(frame.SetToplevel) == "function" then
        frame:SetToplevel(true)
    end
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function()
        self:StartDrag()
    end)
    frame:SetScript("OnDragStop", function()
        self:StopDrag()
    end)
    -- Closing mid-drag (Escape) skips OnDragStop; end the drag here so the
    -- frame stops moving and the spot is saved.
    frame:SetScript("OnHide", function()
        self:StopDrag()
        self:StopResize()
        self:SyncEscape()
    end)
    -- The fill and the sweep share the BACKGROUND layer, where the game
    -- doesn't promise which draws on top: the sublevels put the sweep over
    -- the fill.
    local fill = Theme.Fill(frame, "background")
    fill:SetDrawLayer("BACKGROUND", -8)
    local sweep = Theme.Texture(frame, "BACKGROUND", Theme.TEXTURES.sweep, "sweep")
    sweep:SetDrawLayer("BACKGROUND", 1)
    sweep:SetAllPoints(frame)
    self.fill, self.sweep = fill, sweep
    Theme.Border(frame, "border")
    self.frame = frame
    self:BuildEscape()

    self:BuildHeader(frame)
    self:BuildCompact(frame)
    self:BuildExpanded(frame)
    self:BuildResizeGrip(frame)
    self:ApplyScale()
    -- Text drawn before its font loaded can stay blank: redraw it all once
    -- the window has been up a moment.
    local timer = environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(EdcWindow.FONT_REFRESH_SECONDS, function()
            Theme.RefreshFonts()
        end)
    end
    return frame
end

-- The bottom-right corner grip: dragging it scales the whole window. The
-- round icon stays put, so the scale comes straight from how far the
-- cursor is from it (no feedback from the frame moving under the cursor).
function Window:BuildResizeGrip(frame)
    local grip = self:CreateFrame("Button", frame)
    grip:SetSize(18, 18)
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
    grip.texture = Theme.Texture(grip, "OVERLAY", Theme.TEXTURES.grip, "faint")
    grip.texture:SetAllPoints(grip)
    grip:SetScript("OnEnter", function()
        grip.texture:SetVertexColor(Theme.Color("soft"))
    end)
    grip:SetScript("OnLeave", function()
        if not self.resizing then
            grip.texture:SetVertexColor(Theme.Color("faint"))
        end
    end)
    grip:SetScript("OnMouseDown", function()
        self:StartResize()
    end)
    grip:SetScript("OnMouseUp", function()
        self:StopResize()
    end)
    self.resizeGrip = grip
end

-- The cursor in UIParent units, or nil.
function Window:CursorPosition()
    local environment = self.environment
    if type(environment.GetCursorPosition) ~= "function" then
        return nil
    end
    local x, y = environment.GetCursorPosition()
    local parent = environment.UIParent
    local scale = type(parent.GetEffectiveScale) == "function" and parent:GetEffectiveScale() or 1
    if type(x) ~= "number" or type(y) ~= "number" or type(scale) ~= "number" or scale <= 0 then
        return nil
    end
    return x / scale, y / scale
end

-- The frame's size in its own units.
function Window:FrameSize()
    local frame = self.frame
    local width = type(frame.GetWidth) == "function" and frame:GetWidth() or nil
    local height = type(frame.GetHeight) == "function" and frame:GetHeight() or nil
    return tonumber(width) or frame.width or EdcWindow.COMPACT.width,
        tonumber(height) or frame.height or EdcWindow.COMPACT.height
end

function Window:StartResize()
    if self.settings:Get("locked") or self.frame == nil then
        return
    end
    local scale = self.frame:GetScale()
    local left, top = self.frame:GetLeft(), self.frame:GetTop()
    if type(left) ~= "number" or type(top) ~= "number" then
        return
    end
    -- Pin the icon's spot, so every new scale re-anchors around it.
    local spot = WindowModel.IconPosition(left, top, scale)
    self.settings:Set("windowPosition", spot)
    self.resizeSpot = spot
    self.resizing = true
    self.resizeGrip:SetScript("OnUpdate", function()
        self:UpdateResize()
    end)
end

function Window:UpdateResize()
    if not self.resizing then
        return
    end
    local x, y = self:CursorPosition()
    if x == nil then
        return
    end
    local width, height = self:FrameSize()
    local scale = WindowModel.ScaleForCorner(self.resizeSpot, x, y, width, height)
    if scale == scale and scale ~= self.settings:Get("windowScale") then
        self.settings:Set("windowScale", scale)
    end
end

function Window:StopResize()
    if not self.resizing then
        return
    end
    self:UpdateResize()
    self.resizing = false
    self.resizeGrip:SetScript("OnUpdate", nil)
    self.resizeGrip.texture:SetVertexColor(Theme.Color("faint"))
end

-- Anchors the frame so the icon sits on the saved spot. With none saved, the
-- window opens a little above the middle of the screen.
function Window:ApplyPosition()
    local frame = self.frame
    frame:ClearAllPoints()
    local x, y = WindowModel.FrameOffset(self.settings:Get("windowPosition"), self.settings:Get("windowScale"))
    if x ~= nil then
        frame:SetPoint("TOPLEFT", self.environment.UIParent, "BOTTOMLEFT", x, y)
    else
        frame:SetPoint("TOPLEFT", self.environment.UIParent, "CENTER", EdcWindow.DEFAULT_OFFSET.x,
            EdcWindow.DEFAULT_OFFSET.y)
    end
end

-- The icon's spot in screen units: the saved one, or where the window opens
-- with none saved. The launcher button sits here. Nil when the screen's size
-- isn't known.
function Window:IconSpot()
    local saved = self.settings:Get("windowPosition")
    if type(saved) == "table" then
        return { x = saved.x, y = saved.y }
    end
    local parent = self.environment.UIParent
    local x, y
    if type(parent) == "table" and type(parent.GetCenter) == "function" then
        x, y = parent:GetCenter()
    end
    if type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    local scale = self.settings:Get("windowScale")
    return {
        x = x + (EdcWindow.DEFAULT_OFFSET.x + WindowModel.ICON_X) * scale,
        y = y + (EdcWindow.DEFAULT_OFFSET.y - WindowModel.ICON_Y) * scale,
    }
end

-- listener(shown, reason) runs whenever the window shows or hides. Reasons
-- for hiding: "close" (✕ or Escape on the Kit check, or Moving out), "fold" (the icon: back into the
-- button), or "toggle" (/edc, the minimap button).
function Window:OnVisibility(listener)
    table.insert(self.visibilityListeners, listener)
end

function Window:NotifyVisibility(shown, reason)
    local index
    for index = 1, #self.visibilityListeners do
        self.visibilityListeners[index](shown, reason)
    end
end

-- The launcher button, which the icon folds into (see LauncherButton).
function Window:SetLauncher(launcher)
    self.launcher = launcher
end

-- Easing: out (fast, then settling) for growing, in (slow, then quick) for
-- folding.
local function easeOut(t)
    local inverse = 1 - t
    return 1 - inverse * inverse * inverse
end

local function easeIn(t)
    return t * t * t
end

-- Draws the window at `factor` of its size with the round icon still on its
-- spot, at `alpha`. The real scale and position change, so nothing has to
-- snap back when the animation ends.
function Window:DrawAt(factor, alpha)
    local frame = self.frame
    local base = self.settings:Get("windowScale")
    local scale = math.max(0.01, base * factor)
    frame:SetScale(scale)
    frame:ClearAllPoints()
    local spot = self:IconSpot()
    local x, y
    if spot ~= nil then
        x, y = WindowModel.FrameOffset(spot, scale)
    end
    if x ~= nil then
        frame:SetPoint("TOPLEFT", self.environment.UIParent, "BOTTOMLEFT", x, y)
    else
        self:ApplyPosition()
    end
    frame:SetAlpha(alpha)
end

-- Back to the window's own scale, place and opacity.
function Window:EndAnimation()
    self.animating = nil
    if self.frame ~= nil then
        self.frame:SetAlpha(1)
        self:ApplyScale()
    end
end

-- One frame of the grow or fold.
function Window:StepAnimation(elapsed)
    local animation = self.animating
    if animation == nil then
        return
    end
    animation.elapsed = animation.elapsed + (elapsed or 0)
    local t = math.min(1, animation.elapsed / animation.seconds)
    local small = EdcWindow.ANIMATION_FROM
    local factor, alpha
    if animation.grow then
        factor = small + (1 - small) * easeOut(t)
        alpha = math.min(1, animation.elapsed / EdcWindow.FADE_SECONDS)
    else
        factor = 1 - (1 - small) * easeIn(t)
        local left = animation.seconds - animation.elapsed
        alpha = math.max(0, math.min(1, left / EdcWindow.FADE_SECONDS))
    end
    if t >= 1 then
        local done = animation.done
        if animation.grow then
            self:EndAnimation()
        else
            -- Hidden while still small and clear, then reset for next time.
            self.animating = nil
            if done ~= nil then
                done()
            end
            self:EndAnimation()
            return
        end
        if done ~= nil then
            done()
        end
        return
    end
    self:DrawAt(factor, alpha)
end

-- Plays the grow (true) or fold (false), then `done`. Driven frame by
-- frame by an OnUpdate, with the window's real scale and position, rather
-- than the game's scale animations (which can draw a frame or two at the
-- window's old place when they end).
function Window:Animate(grow, done)
    local frame = self.frame
    if frame == nil then
        if done ~= nil then
            done()
        end
        return
    end
    if self.animator == nil then
        local animator = self:CreateFrame("Frame", self.environment.UIParent)
        animator:SetScript("OnUpdate", function(_, elapsed)
            self:StepAnimation(elapsed)
        end)
        self.animator = animator
    end
    -- A newer animation replaces one still running.
    if self.animating ~= nil then
        self:EndAnimation()
    end
    self.animating = {
        grow = grow,
        done = done,
        elapsed = 0,
        seconds = grow and EdcWindow.GROW_SECONDS or EdcWindow.FOLD_SECONDS,
    }
    self.animator:Show()
    if grow then
        self:DrawAt(EdcWindow.ANIMATION_FROM, 0)
    else
        self:DrawAt(1, 1)
    end
end

-- The launcher button was clicked: the Kit check grows out of it, then
-- `done` (the button can go once the window is in place).
function Window:OpenFromLauncher(done)
    self.model:ShowCompact()
    if not self:Show() then
        return false
    end
    self:Animate(true, done)
    return true
end

-- The icon on the Kit check: back into the launcher button.
-- `done` (optional) runs once the window is folded away.
function Window:Fold(done)
    if not self:IsShown() then
        return
    end
    -- The button comes back on top while the window shrinks under it.
    if self.launcher ~= nil and type(self.launcher.BeginFold) == "function" then
        self.launcher:BeginFold()
    end
    self:Animate(false, function()
        self:Hide("fold")
        if done ~= nil then
            done()
        end
    end)
end

-- Moving out where there's no button to fold into: shrinks the window to
-- the icon spot, closes it as ✕ does, then runs `done` (the quote card).
function Window:ShrinkAway(done)
    if not self:IsShown() then
        return
    end
    self:Animate(false, function()
        self:Hide("close")
        if done ~= nil then
            done()
        end
    end)
end

function Window:ApplyScale()
    self.frame:SetScale(self.settings:Get("windowScale"))
    self:ApplyPosition()
end

function Window:StartDrag()
    if self.settings:Get("locked") then
        return
    end
    self.dragging = true
    self.frame:StartMoving()
end

function Window:StopDrag()
    if not self.dragging then
        return
    end
    self.dragging = false
    local frame = self.frame
    frame:StopMovingOrSizing()
    local left, top = frame:GetLeft(), frame:GetTop()
    if type(left) == "number" and type(top) == "number" then
        self.settings:Set("windowPosition", WindowModel.IconPosition(left, top, frame:GetScale()))
    end
    self:ApplyPosition()
end

-- The compact window's height: the header plus what the Kit check needs.
function Window:CompactHeight()
    local view = self.views.compact
    if view ~= nil and type(view.Height) == "function" then
        return EdcWindow.HEADER_HEIGHT + view:Height()
    end
    return EdcWindow.COMPACT.height
end

-- The Kit check changed size (an item came or went): fit the window to it.
function Window:FitCompact()
    if self.frame ~= nil and not self.model:IsExpanded() then
        self.frame:SetHeight(self:CompactHeight())
    end
end

-- Draws the current view, page and settings.
function Window:Refresh()
    local frame = self.frame
    if frame == nil then
        return
    end
    local model = self.model
    self.title:SetText(formatTitle(model:Title()))
    self.subtitle:SetText(self.subtitleText or "")
    if model:IsExpanded() then
        frame:SetSize(EdcWindow.EXPANDED.width, EdcWindow.EXPANDED.height)
    else
        frame:SetSize(EdcWindow.COMPACT.width, self:CompactHeight())
    end
    setPressed(self.editButton, model:IsExpanded())
    self.closeButton.tooltip = model:IsExpanded() and "Back to Kit check" or "Close"
    if model:IsExpanded() then
        self.compactHost:Hide()
        self.expanded:Show()
    else
        self.expanded:Hide()
        self.compactHost:Show()
    end
    local id, button
    for id, button in pairs(self.navButtons) do
        local selected = id == model.page
        if selected then
            button.fill:Show()
            Theme.Font(button.label, "semibold", 12, "text")
            self.pages[id]:Show()
        else
            button.fill:Hide()
            Theme.Font(button.label, "regular", 12, "soft")
            self.pages[id]:Hide()
        end
    end
    self:RefreshSettings()
end

function Window:RefreshSettings()
    local key, switch
    for key, switch in pairs(self.switches) do
        showSwitch(switch, self.settings:Get(key) == true)
    end
end

function Window:OnSettingChanged(key)
    if self.frame == nil then
        return
    end
    if key == "windowScale" then
        self:ApplyScale()
    elseif key == "windowPosition" and not self.dragging then
        -- The launcher button was dragged: follow it.
        self:ApplyPosition()
    end
    self:RefreshSettings()
end

function Window:IsShown()
    return self.frame ~= nil and self.frame:IsShown() == true
end

function Window:Show()
    if self:Build() == nil then
        return false
    end
    local ok, text = pcall(self.subtitleOf)
    self.subtitleText = ok and type(text) == "string" and text or ""
    self:Refresh()
    local wasShown = self.frame:IsShown() == true
    self.frame:Show()
    -- Opening it brings it in front of the other panels.
    if not wasShown and type(self.frame.Raise) == "function" then
        self.frame:Raise()
    end
    self:SyncEscape()
    if not wasShown then
        self:NotifyVisibility(true)
    end
    return true
end

-- Escape steps down like ✕ and the icon: the expanded window back to the
-- Kit check, the Kit check closed. The game's Escape hides every shown
-- frame named in UISpecialFrames, so the window itself isn't listed. An
-- invisible stand-in is, shown while the window is; when Escape hides it,
-- EDC steps the window down (and shows the stand-in again if the window
-- stays open). Escape still counts as handled, so it doesn't also open the
-- game menu.
function Window:BuildEscape()
    local environment = self.environment
    if type(environment.UISpecialFrames) ~= "table" then
        return
    end
    local name = self.frameName .. "Escape"
    local escape = self:CreateFrame("Frame", environment.UIParent, name)
    escape:Hide()
    escape:SetScript("OnHide", function()
        -- Hidden by EDC itself, or only by its parent (the whole UI hidden
        -- with Alt-Z): not an Escape.
        if self.syncingEscape or escape:IsShown() then
            return
        end
        self:Close()
        self:SyncEscape()
    end)
    table.insert(environment.UISpecialFrames, name)
    self.escape = escape
end

-- The stand-in is shown exactly while the window is.
function Window:SyncEscape()
    local escape = self.escape
    if escape == nil then
        return
    end
    local shown = self:IsShown()
    if shown == (escape:IsShown() == true) then
        return
    end
    self.syncingEscape = true
    if shown then
        escape:Show()
    else
        escape:Hide()
    end
    self.syncingEscape = false
end

-- Hides the window; `reason` as for OnVisibility (default "toggle").
function Window:Hide(reason)
    if self.frame ~= nil then
        local wasShown = self.frame:IsShown() == true
        self.frame:Hide()
        -- Closed mid-animation: back to its own size for next time.
        if self.animating ~= nil then
            self:EndAnimation()
        end
        self:SyncEscape()
        if wasShown then
            self:NotifyVisibility(false, reason or "toggle")
        end
    end
end

-- /edc and the minimap button: closes the window, or opens it on the Kit
-- check whatever view it was closed on.
function Window:Toggle()
    if self:IsShown() then
        self:Hide()
        return false
    end
    self.model:ShowCompact()
    return self:Show()
end

-- ✕: from the expanded window back to the Kit check; from the Kit check,
-- closed.
function Window:Close()
    if self.model:IsExpanded() then
        self.model:ShowCompact()
        self:Refresh()
    else
        self:Hide("close")
    end
end

-- The round crosshair icon steps down: an expanded page goes back to the
-- Kit check, and the Kit check folds into the launcher button. Outside a
-- rested area (no button to fold into), folding just closes the window.
function Window:StepDown()
    if self.model:IsExpanded() then
        self.model:ShowCompact()
        self:Refresh()
    elseif self.launcher ~= nil and self.launcher:CanFold() then
        self:Fold()
    else
        self:Hide("fold")
    end
end

-- ✎: compact and expanded switch in place.
function Window:ToggleView()
    self.model:ToggleView()
    self:Refresh()
end

function Window:ShowPage(id)
    local left = self.views[self.model.page]
    if self.model.page ~= id and left ~= nil and type(left.Leave) == "function" then
        left:Leave()
    end
    self.model:ShowPage(id)
    local view = self.views[id]
    if self.frame ~= nil and view ~= nil and type(view.Reset) == "function" then
        view:Reset()
    end
    self:Refresh()
end

-- Opens the window on My lists, editing list `id` (a list just made).
function Window:EditList(id)
    local view = self.views.lists
    if view == nil or self:Build() == nil then
        return false
    end
    self.model:ShowPage("lists")
    view:Edit(id)
    return self:Show()
end

-- Opens the window on the Mission Profiles editor, viewing profile `id`.
function Window:EditProfile(id)
    local view = self.views.profiles
    if view == nil or self:Build() == nil then
        return false
    end
    self.model:ShowPage("profiles")
    view:Choose(id)
    return self:Show()
end

-- Opens the window on Manage Storage with `itemID` on the list, scrolled
-- into view, its keep box focused.
function Window:EditStorage(itemID)
    local view = self.views.storage
    if view == nil or self:Build() == nil then
        return false
    end
    self:ShowPage("storage")
    self:Show()
    return view:Reveal(itemID)
end

-- The Kit check's row menu Edit: the profile in its editor, or, with no
-- profile (Custom), the list that decided the row in My lists (Universal and
-- the character's own list live on the Base loadout page).
function Window:EditFromKit(profileId, listId)
    if profileId ~= nil then
        return self:EditProfile(profileId)
    end
    local lists = self.views.lists
    if lists ~= nil and listId ~= nil and listId ~= addon.Ignores.UNIVERSAL and listId ~= addon.Ignores.CHARACTER
        and lists.state:ListEditor(listId) ~= nil then
        return self:EditList(listId)
    end
    if not self:OpenPage("base") then
        return false
    end
    -- The Base loadout tab that holds the row.
    local base = self.views.base
    if base ~= nil and (listId == addon.Ignores.UNIVERSAL or listId == addon.Ignores.CHARACTER) then
        base:SelectTab(listId)
    end
    return true
end

-- Opens the window on a side-panel page (the base loadout, say).
function Window:OpenPage(id)
    if self:Build() == nil or not self.model:ShowPage(id) then
        return false
    end
    return self:Show()
end

-- Opens the window on its Settings page.
function Window:OpenSettings()
    self.model:ShowPage("settings")
    return self:Show()
end
