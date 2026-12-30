local addonName, addon = ...

-- EDC's look in one place, taken from the design canvas: gunmetal surfaces,
-- an oxide-red accent used only for the main action and the crosshair, the
-- bundled Inter font, and the white textures in Media/ (tinted in game).
local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\Media\\"

local function hex(value, alpha)
    return {
        tonumber(string.sub(value, 1, 2), 16) / 255,
        tonumber(string.sub(value, 3, 4), 16) / 255,
        tonumber(string.sub(value, 5, 6), 16) / 255,
        alpha or 1,
    }
end

local Theme = {
    COLORS = {
        background = hex("15181b", 0.97),
        surface = hex("1c2024"),
        raised = hex("262b30"),
        -- A selected side-panel page, and the lines between areas.
        selected = hex("2a3036"),
        divider = hex("2a3036"),
        border = hex("343b42"),
        iconEdge = hex("3a424a"),
        switchOn = hex("4a535c"),
        switchOnEdge = hex("6b7480"),
        text = hex("e8eaec"),
        soft = hex("b9c0c6"),
        muted = hex("9aa2aa"),
        label = hex("8a939b"),
        faint = hex("6b7480"),
        dash = hex("4a535c"),
        accent = hex("b8402f"),
        -- Primary buttons (Undo, Create, Clear): the accent, deeper, so it
        -- reads as a button rather than a warning; hovering brightens it to
        -- the accent.
        primary = hex("9a3426"),
        primaryHover = hex("b8402f"),
        onPrimary = hex("ffffff"),
        -- Item states, as the canvas draws them: short counts in blue, on
        -- target in gold, over a limit in red.
        short = hex("5aa9f2"),
        gold = hex("d4a73a"),
        -- Bag outlines: on target and kept, short, excess.
        outlineGold = hex("e2b64a"),
        outlineBlue = hex("4a9be2"),
        outlineRed = hex("e24a3f"),
        -- The Lists chip's count badge when a list is on: gold, faint.
        badgeGold = hex("d4a73a", 0.18),
        badgeText = hex("e2b64a"),
        over = hex("ef5a5f"),
        -- The launcher button's pulse while something is wrong.
        glow = hex("e24a3f"),
        -- The dashed add box's edge, and a row picked out (a duplicate).
        dashed = hex("4a535c"),
        highlight = hex("5a646e"),
        input = hex("15181b"),
        menu = hex("22272c"),
        toast = hex("2a3036"),
        inputEdge = hex("3a424a"),
        -- The sweep: the accent, faint.
        sweep = hex("b8402f", 0.20),
    },
    FONTS = {
        regular = MEDIA .. "Fonts\\Inter-Regular.ttf",
        semibold = MEDIA .. "Fonts\\Inter-SemiBold.ttf",
    },
    TEXTURES = {
        white = "Interface\\Buttons\\WHITE8X8",
        circle = MEDIA .. "Textures\\Circle",
        ring = MEDIA .. "Textures\\Ring",
        pill = MEDIA .. "Textures\\Pill",
        sweep = MEDIA .. "Textures\\Sweep",
        glow = MEDIA .. "Textures\\Glow",
        crosshair = MEDIA .. "Textures\\Crosshair",
        pencil = MEDIA .. "Textures\\Pencil",
        gear = MEDIA .. "Textures\\Gear",
        close = MEDIA .. "Textures\\Close",
        plus = MEDIA .. "Textures\\Plus",
        trash = MEDIA .. "Textures\\Trash",
        limit = MEDIA .. "Textures\\Limit",
        carry = MEDIA .. "Textures\\Carry",
        help = MEDIA .. "Textures\\Help",
        check = MEDIA .. "Textures\\Check",
        lock = MEDIA .. "Textures\\Lock",
        more = MEDIA .. "Textures\\More",
        grip = MEDIA .. "Textures\\Grip",
        chevron = MEDIA .. "Textures\\Chevron",
        chevronRight = MEDIA .. "Textures\\ChevronRight",
    },
    -- The minimap button's icon: one the game ships on every client.
    MINIMAP_ICON = "Interface\\Icons\\INV_Misc_Bag_10",
}
addon.Theme = Theme

-- Turns frame `box` into a 16x16 checkbox (fill, edges, check, mixed).
-- Draw it with Theme.DrawCheckbox.
function Theme.Checkbox(box)
    box:SetSize(16, 16)
    box.fill = Theme.Fill(box, "input")
    box.edges = Theme.Border(box, "highlight")
    box.check = Theme.Texture(box, "ARTWORK", Theme.TEXTURES.check, "background")
    box.check:SetSize(12, 12)
    box.check:SetPoint("CENTER", box, "CENTER", 0, 0)
    -- Mixed: a short bar, for a heading with only some of its lists on.
    box.mixed = Theme.Texture(box, "ARTWORK", nil, "soft")
    box.mixed:SetSize(8, 2)
    box.mixed:SetPoint("CENTER", box, "CENTER", 0, 0)
    box.mixed:Hide()
    return box
end

-- Draws a checkbox on (true or "on"), off, or "mixed".
function Theme.DrawCheckbox(box, state)
    local on = state == true or state == "on"
    box.fill:SetVertexColor(Theme.Color(on and "soft" or "input"))
    if on then
        box.check:Show()
    else
        box.check:Hide()
    end
    if box.mixed ~= nil then
        if state == "mixed" then
            box.mixed:Show()
        else
            box.mixed:Hide()
        end
    end
end

function Theme.Color(name)
    local color = Theme.COLORS[name] or Theme.COLORS.text
    return color[1], color[2], color[3], color[4]
end

-- A texture on `frame` showing `path` (default: a flat white square), tinted
-- the color `name`.
function Theme.Texture(frame, layer, path, name)
    local texture = frame:CreateTexture(nil, layer or "BACKGROUND")
    texture:SetTexture(path or Theme.TEXTURES.white)
    texture:SetVertexColor(Theme.Color(name or "text"))
    return texture
end

-- Fills `frame` with the color `name`.
function Theme.Fill(frame, name, layer)
    local texture = Theme.Texture(frame, layer or "BACKGROUND", nil, name)
    texture:SetAllPoints(frame)
    return texture
end

-- A 1px edge around `frame` in the color `name`.
function Theme.Border(frame, name)
    local edges = {}
    local function edge(pointA, pointB, horizontal)
        local texture = Theme.Texture(frame, "BORDER", nil, name)
        texture:SetPoint(pointA, frame, pointA, 0, 0)
        texture:SetPoint(pointB, frame, pointB, 0, 0)
        if horizontal then
            texture:SetHeight(1)
        else
            texture:SetWidth(1)
        end
        table.insert(edges, texture)
    end
    edge("TOPLEFT", "TOPRIGHT", true)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
    edge("TOPLEFT", "BOTTOMLEFT", false)
    edge("TOPRIGHT", "BOTTOMRIGHT", false)
    return edges
end

-- Sets font string `text` in Inter (`style` "regular" or "semibold") at
-- `size` px, colored `color`. A client that can't load the font keeps the
-- game's own.
function Theme.Font(text, style, size, color)
    local ok, set = pcall(text.SetFont, text, Theme.FONTS[style] or Theme.FONTS.regular, size or 12, "")
    if not ok or set == false then
        pcall(text.SetFontObject, text, "GameFontHighlight")
    end
    if color ~= nil then
        text:SetTextColor(Theme.Color(color))
    end
    return text
end

-- "|cffRRGGBB" for the color `name`, to color part of a text.
function Theme.ColorCode(name)
    local r, g, b = Theme.Color(name)
    return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5),
        math.floor(b * 255 + 0.5))
end

-- "|cffRRGGBB" for class token `class` (for example "PRIEST") from the
-- game's class colors, or nil when the client has none for it.
function Theme.ClassColorCode(environment, class)
    local colors = type(class) == "string" and environment.RAID_CLASS_COLORS or nil
    local color = type(colors) == "table" and colors[class] or nil
    if type(color) ~= "table" then
        return nil
    end
    if type(color.colorStr) == "string" and string.len(color.colorStr) == 8 then
        return "|c" .. color.colorStr
    end
    if type(color.r) == "number" and type(color.g) == "number" and type(color.b) == "number" then
        return string.format("|cff%02x%02x%02x", math.floor(color.r * 255 + 0.5), math.floor(color.g * 255 + 0.5),
            math.floor(color.b * 255 + 0.5))
    end
    return nil
end

-- Names in their class colors, joined by gray commas: "Aria, Brin".
-- `users` are { name, class }; a name without a class color stays `base`.
function Theme.ClassNames(environment, users, base)
    local parts = {}
    local baseCode = Theme.ColorCode(base or "muted")
    local index
    for index = 1, #users do
        local code = Theme.ClassColorCode(environment, users[index].class)
        if code ~= nil then
            parts[index] = code .. users[index].name .. "|r" .. baseCode
        else
            parts[index] = users[index].name
        end
    end
    return table.concat(parts, ", ")
end

-- How long after a list's last wheel step the list is still being scrolled:
-- an amount box that slides under the cursor then passes the wheel on to
-- the list instead of stepping (and saving) its amount.
Theme.SCROLL_LATCH_SECONDS = 0.6

local function now(environment)
    local clock = environment ~= nil and environment.GetTime or nil
    if type(clock) ~= "function" then
        return nil
    end
    local ok, value = pcall(clock)
    return ok and tonumber(value) or nil
end

-- Notes a wheel step on a scrolling list (call it from the list's
-- OnMouseWheel).
function Theme.MarkScroll(scroll, environment)
    scroll.wheelAt = now(environment)
end

-- Whether `scroll` had a wheel step within SCROLL_LATCH_SECONDS.
function Theme.Scrolling(scroll, environment)
    local at, current = scroll ~= nil and scroll.wheelAt or nil, now(environment)
    return at ~= nil and current ~= nil and current - at >= 0 and current - at < Theme.SCROLL_LATCH_SECONDS
end

-- Makes the mouse wheel on an amount box inside a scrolling list call
-- step(delta), except while the list is being scrolled and the box isn't
-- being typed in: then the step scrolls the list. Stepping saves the amount
-- and redraws every view, so a box passing under the cursor mid-scroll
-- must not take the wheel. The mouse leaving the box saves a deferred
-- wheel step at once (Theme.DeferSave).
function Theme.AmountWheel(box, scroll, environment, step)
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, delta)
        if not box:HasFocus() and Theme.Scrolling(scroll, environment) then
            local scrollWheel = scroll:GetScript("OnMouseWheel")
            if scrollWheel ~= nil then
                scrollWheel(scroll, delta)
            end
            return
        end
        step(delta)
    end)
    box:SetScript("OnLeave", function()
        Theme.FlushSave(box)
    end)
end

-- How long the wheel must rest on an amount box before its new amount is
-- saved: a save reruns the whole requests calculation and redraws every
-- view, so a fast roll saves once instead of on every step.
Theme.WHEEL_SAVE_SECONDS = 0.4

-- Saves an amount box's wheel steps once the wheel rests: `save` (which
-- holds the item and amount, so it still saves the right item after the
-- row is reused or the window closes) runs WHEEL_SAVE_SECONDS after the
-- last call, or sooner by Theme.FlushSave. `itemID` and `value` are what
-- the box shows meanwhile (Theme.PendingValue). Without C_Timer it saves
-- at once. No OnUpdate: nothing runs while idle.
function Theme.DeferSave(box, environment, itemID, value, save)
    -- A pending save for another item (the row was reused mid-pause) is
    -- saved now, not dropped. Saving redraws the box, so what it shows for
    -- this item is put back after.
    local pending = box.pendingSave
    if pending ~= nil and pending.itemID ~= itemID then
        local shown = box.GetText ~= nil and box:GetText() or nil
        Theme.FlushSave(box)
        if shown ~= nil and box:GetText() ~= shown then
            box:SetText(shown)
        end
    end
    box.pendingSave = { itemID = itemID, value = value, save = save }
    box.saveSerial = (box.saveSerial or 0) + 1
    local serial = box.saveSerial
    local timer = environment ~= nil and environment.C_Timer or nil
    if type(timer) ~= "table" or type(timer.After) ~= "function" then
        Theme.FlushSave(box)
        return
    end
    timer.After(Theme.WHEEL_SAVE_SECONDS, function()
        if box.saveSerial == serial then
            Theme.FlushSave(box)
        end
    end)
end

-- Runs an amount box's deferred save now. Returns whether there was one.
function Theme.FlushSave(box)
    local pending = box ~= nil and box.pendingSave or nil
    if pending == nil then
        return false
    end
    box.pendingSave = nil
    pending.save()
    return true
end

-- Settles a box's unsaved wheel steps when its typing is committed. `typed`
-- is the box's text from before this call (saving redraws the box). Steps
-- for itemID that the typed text no longer matches are dropped, as the
-- typed amount replaces them; steps for another item are saved. Returns
-- whether a save ran.
function Theme.SettleSave(box, itemID, typed)
    local pending = box ~= nil and box.pendingSave or nil
    if pending ~= nil and pending.itemID == itemID and tostring(pending.value) ~= typed then
        box.pendingSave = nil
        return false
    end
    return Theme.FlushSave(box)
end

-- The amount a box's unsaved wheel steps reached for itemID, or nil.
function Theme.PendingValue(box, itemID)
    local pending = box ~= nil and box.pendingSave or nil
    if pending ~= nil and pending.itemID == itemID then
        return pending.value
    end
    return nil
end

-- Keeps a scroll frame's offset inside its content: when the list shrinks
-- (rows removed, items no longer short), a stale offset would scroll the
-- remaining rows out of sight.
function Theme.ClampScroll(scroll, contentHeight, viewHeight)
    local range = math.max(0, (contentHeight or 0) - (viewHeight or 0))
    local offset = math.max(0, math.min(range, scroll.offset or 0))
    if offset ~= (scroll.offset or 0) then
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end
end

-- A bounded, mouse-wheel scroll area for lists that can grow long (menus,
-- columns, blocks): `create(kind, parent)` makes frames. Returns the
-- ScrollFrame; its `content` is the scroll child the rows go on, `width`
-- wide. Size it with Theme.FitScroll after laying the rows out.
function Theme.Scroller(create, parent, width, step)
    local scroll = create("ScrollFrame", parent)
    local content = create("Frame", scroll)
    content:SetSize(width or 1, 1)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll.content, scroll.step, scroll.offset = content, step or 24, 0
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local range = math.max(0, (scroll.contentHeight or 0) - (scroll.viewHeight or 0))
        local offset = math.max(0, math.min(range, (scroll.offset or 0) - delta * scroll.step))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    return scroll
end

-- Sizes a Theme.Scroller for `contentHeight` of rows, showing at most
-- `maxHeight`. Returns the viewport height: only that counts toward the
-- window's size.
function Theme.FitScroll(scroll, contentHeight, maxHeight)
    local view = math.min(contentHeight, maxHeight)
    scroll.contentHeight, scroll.viewHeight = contentHeight, view
    scroll.content:SetHeight(math.max(1, contentHeight))
    scroll:SetHeight(math.max(1, view))
    Theme.ClampScroll(scroll, contentHeight, view)
    return view
end

-- Scrolls so the rows from `top` to `bottom` (offsets in the content) are
-- in view: the chosen row, or an input being typed in.
function Theme.ScrollIntoView(scroll, top, bottom)
    local offset = scroll.offset or 0
    local view = scroll.viewHeight or 0
    if top < offset then
        offset = top
    elseif bottom > offset + view then
        offset = bottom - view
    end
    offset = math.max(0, math.min(offset, math.max(0, (scroll.contentHeight or 0) - view)))
    if offset ~= (scroll.offset or 0) then
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end
end

-- Makes `button` (a Button frame) a page's ? help icon: hovering it shows
-- `title` and `text` (wrapped) in the game tooltip, where the client has
-- one. Each line of `text` is its own tooltip line; an empty line leaves a
-- gap. Sets button.helpTitle and button.helpText.
function Theme.HelpButton(button, environment, title, text)
    button:SetSize(20, 20)
    button.icon = Theme.Texture(button, "ARTWORK", Theme.TEXTURES.help, "faint")
    button.icon:SetSize(14, 14)
    button.icon:SetPoint("CENTER", button, "CENTER", 0, 0)
    button.helpTitle, button.helpText = title, text
    button:SetScript("OnEnter", function()
        button.icon:SetVertexColor(Theme.Color("text"))
        local tooltip = environment.GameTooltip
        if type(tooltip) ~= "table" then
            return
        end
        pcall(tooltip.SetOwner, tooltip, button, "ANCHOR_BOTTOMRIGHT")
        pcall(tooltip.SetText, tooltip, button.helpTitle, 1, 1, 1)
        local line
        for line in string.gmatch(button.helpText .. "\n", "(.-)\n") do
            pcall(tooltip.AddLine, tooltip, line == "" and " " or line, 0.85, 0.87, 0.88, true)
        end
        pcall(tooltip.Show, tooltip)
    end)
    button:SetScript("OnLeave", function()
        button.icon:SetVertexColor(Theme.Color("faint"))
        local tooltip = environment.GameTooltip
        if type(tooltip) == "table" and type(tooltip.Hide) == "function" then
            pcall(tooltip.Hide, tooltip)
        end
    end)
    return button
end

-- Makes `button` a primary button: deep red fill, white `label`, brighter
-- while hovered. Returns the fill.
function Theme.Primary(button, label)
    local fill = Theme.Fill(button, "primary")
    label:SetTextColor(Theme.Color("onPrimary"))
    button:SetScript("OnEnter", function()
        fill:SetVertexColor(Theme.Color("primaryHover"))
    end)
    button:SetScript("OnLeave", function()
        fill:SetVertexColor(Theme.Color("primary"))
    end)
    return fill
end

-- A font string on `frame`.
function Theme.Text(frame, text, style, size, color)
    local fontString = frame:CreateFontString(nil, "OVERLAY")
    Theme.Font(fontString, style, size, color)
    fontString:SetText(text or "")
    Theme.texts[fontString] = { style = style, size = size }
    return fontString
end

-- Every font string Theme.Text made (weakly held), for RefreshFonts.
Theme.texts = setmetatable({}, { __mode = "k" })

Theme.SAMPLE = "EDC Lists 0123"

-- The game loads a font file the first time something uses it, and text
-- drawn before it has loaded can stay blank until the text changes. EDC's
-- fonts are bundled files, so they're loaded while the add-on loads: a
-- hidden font string per style, drawn once. Returns those font strings.
function Theme.Preload(environment)
    if Theme.preloaded ~= nil then
        return Theme.preloaded
    end
    if type(environment.CreateFrame) ~= "function" then
        return nil
    end
    local frame = environment.CreateFrame("Frame", nil, environment.UIParent)
    frame:SetSize(1, 1)
    frame:SetPoint("TOPLEFT", environment.UIParent, "TOPLEFT", -100, 100)
    frame:SetAlpha(0)
    frame:Show()
    local preloaded = {}
    local style
    for style in pairs(Theme.FONTS) do
        local sample = frame:CreateFontString(nil, "OVERLAY")
        local ok, set = pcall(sample.SetFont, sample, Theme.FONTS[style], 12, "")
        sample:SetText(Theme.SAMPLE)
        preloaded[style] = { fontString = sample, set = ok and set ~= false }
    end
    Theme.preloaded = preloaded
    return preloaded
end

-- Sets every EDC font string's font again and redraws its text, for any
-- that were drawn blank before their font had loaded.
function Theme.RefreshFonts()
    local fontString, font
    for fontString, font in pairs(Theme.texts) do
        pcall(fontString.SetFont, fontString, Theme.FONTS[font.style] or Theme.FONTS.regular, font.size or 12, "")
        local text = fontString:GetText()
        if text ~= nil and text ~= "" then
            fontString:SetText("")
            fontString:SetText(text)
        end
    end
end

-- `/edc probe fonts`: whether each bundled font loaded and draws.
function Theme.FontReport(environment)
    local preloaded = Theme.Preload(environment)
    if preloaded == nil then
        return { "No frames on this client." }
    end
    local lines = {}
    local styles = {}
    local style
    for style in pairs(Theme.FONTS) do
        table.insert(styles, style)
    end
    table.sort(styles)
    local index
    for index = 1, #styles do
        local entry = preloaded[styles[index]]
        local sample = entry.fontString
        local path = sample.GetFont ~= nil and sample:GetFont() or nil
        local width = sample.GetStringWidth ~= nil and sample:GetStringWidth() or nil
        table.insert(lines, styles[index] .. ": SetFont " .. (entry.set and "ok" or "refused")
            .. ", font " .. tostring(path) .. ", sample width " .. tostring(width))
    end
    local count = 0
    for _ in pairs(Theme.texts) do
        count = count + 1
    end
    table.insert(lines, "EDC font strings: " .. count .. ". A sample width of 0 or nil means the font isn't drawing.")
    return lines
end
