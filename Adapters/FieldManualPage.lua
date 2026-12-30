local _, addon = ...

-- The Field Manual page: the guide in Core/FieldManual, one section at a
-- time. A row of tabs, one per section, sits under the title; the chosen
-- section is drawn top to bottom below it (headings, paragraphs, bullet and
-- numbered lists, tables as aligned rows) and scrolls when it is taller than
-- the page.
local Theme = addon.Theme

local FieldManualPage = {
    -- The content area is 700 wide: 20 + 660 + 20.
    WIDTH = 700,
    MARGIN = 20,
    STEP = 40,
    LINE = 15,
    BLOCK_GAP = 10,
    SECTION_GAP = 26,
    -- The title and the tab row above the scrolling section.
    TABS_TOP = 42,
    TAB_HEIGHT = 26,
    BODY_TOP = 80,
    INDENT = 18,
    -- Each table's column widths, as shares of the table's width.
    SHARES = {
        [2] = { 0.3, 0.7 },
        [3] = { 0.26, 0.2, 0.54 },
    },
    -- The manual's symbols that Inter has no glyph for: drawn as EDC's own
    -- icons, inline, so the text reads as written.
    ICONS = {
        ["✎"] = "pencil",
        ["✕"] = "close",
        ["⋯"] = "more",
    },
    -- The icons' files are 32 x 32.
    ICON_FILE_SIZE = 32,
}
addon.FieldManualPage = FieldManualPage

local Page = {}
Page.__index = Page

-- How tall `text` is at `width`: what the client measured, or an estimate
-- (about 6 pixels a character) where it can't.
local function textHeight(fontString, text, width)
    local height = type(fontString.GetStringHeight) == "function" and fontString:GetStringHeight() or nil
    if type(height) == "number" and height > 0 then
        return height
    end
    local lines = math.max(1, math.ceil(#text * 6 / math.max(1, width)))
    return lines * FieldManualPage.LINE
end

-- `text` with each symbol in ICONS swapped for its icon (an inline texture
-- in the text's color, `size` pixels square).
function FieldManualPage.Inline(text, size, color)
    local r, g, b = Theme.Color(color)
    local symbol, name
    for symbol, name in pairs(FieldManualPage.ICONS) do
        local file = FieldManualPage.ICON_FILE_SIZE
        local icon = string.format("|T%s:%d:%d:0:0:%d:%d:0:%d:0:%d:%d:%d:%d|t", Theme.TEXTURES[name], size, size,
            file, file, file, file, math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
        text = string.gsub(text, symbol, (string.gsub(icon, "%%", "%%%%")))
    end
    return text
end

-- Puts `text` at (x, -y) in the content, `width` wide, wrapped. Returns its
-- height. A later Layout reuses the same font strings, in the same order.
-- Each section draws into its own pane (self.pane) with its own font strings.
function Page:Text(text, x, y, width, style, size, color)
    local pane = self.pane
    pane.used = pane.used + 1
    local fontString = pane.texts[pane.used]
    if fontString == nil then
        fontString = Theme.Text(pane, FieldManualPage.Inline(text, size or 12, color), style, size, color)
        pane.texts[pane.used] = fontString
    end
    fontString:ClearAllPoints()
    fontString:SetPoint("TOPLEFT", pane, "TOPLEFT", x, -y)
    fontString:SetWidth(width)
    fontString:SetJustifyH("LEFT")
    fontString:SetWordWrap(true)
    return textHeight(fontString, text, width), fontString
end

-- A list: "•" or "1." before each item, nested items one step in.
function Page:List(block, x, y, width, numbered)
    local start = y
    local index
    for index = 1, #block.items do
        local item = block.items[index]
        local text = type(item) == "table" and item.text or item
        local marker = numbered and (index .. ".") or "•"
        self:Text(marker, x, y, FieldManualPage.INDENT, "regular", 12, "soft")
        local height = self:Text(text, x + FieldManualPage.INDENT, y, width - FieldManualPage.INDENT, "regular", 12, "text")
        y = y + height + 4
        if type(item) == "table" and item.items ~= nil then
            y = self:List({ items = item.items }, x + FieldManualPage.INDENT, y, width - FieldManualPage.INDENT, false)
        end
    end
    return y - 4 + (y > start and 0 or 4)
end

-- A table as aligned rows: the column names in a dim row, then each row.
function Page:Table(block, x, y, width)
    local count = #block.columns
    local shares = FieldManualPage.SHARES[count] or {}
    local rows = { block.columns }
    local index
    for index = 1, #block.rows do
        table.insert(rows, block.rows[index])
    end
    local row
    for row = 1, #rows do
        local left, tallest = x, 0
        local column
        for column = 1, count do
            local share = shares[column] or (1 / count)
            local cell = width * share
            local header = row == 1
            local height = self:Text(rows[row][column] or "", left, y, cell - 10, header and "semibold" or "regular",
                header and 11 or 12, header and "label" or "text")
            tallest = math.max(tallest, height)
            left = left + cell
        end
        y = y + tallest + 6
    end
    return y - 6
end

-- Section `index`'s pane: a frame on the scroll content, made the first time
-- the section is shown.
function Page:Pane(index)
    local pane = self.panes[index]
    if pane == nil then
        pane = self.view:CreateFrame("Frame", self.content)
        pane:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, 0)
        pane:SetSize(FieldManualPage.WIDTH, 1)
        pane.texts, pane.used = {}, 0
        self.panes[index] = pane
    end
    return pane
end

-- Draws the chosen section into its pane and hides the others. Runs again
-- each time the page shows, so the heights are measured once the fonts have
-- loaded.
function Page:Layout()
    local data = addon.FieldManual
    local width = FieldManualPage.WIDTH - FieldManualPage.MARGIN * 2
    local x = FieldManualPage.MARGIN
    local y = 14
    local section = data.SECTIONS[self.selected]
    local index
    for index, pane in pairs(self.panes) do
        if index ~= self.selected then
            pane:Hide()
        end
    end
    self.pane = self:Pane(self.selected)
    self.pane.used = 0
    self.pane:Show()
    y = y + self:Text(section.title, x, y, width, "semibold", 16, "text") + FieldManualPage.BLOCK_GAP
    local at
    for at = 1, #section.blocks do
        local block = section.blocks[at]
        if block.type == "heading" then
            y = y + 4
            y = y + self:Text(block.text, x, y, width, "semibold", 13, "soft")
        elseif block.type == "paragraph" then
            y = y + self:Text(block.text, x, y, width, "regular", 12, "text")
        elseif block.type == "bullets" then
            y = self:List(block, x, y, width, false)
        elseif block.type == "numbered" then
            y = self:List(block, x, y, width, true)
        elseif block.type == "table" then
            y = self:Table(block, x, y, width)
        end
        y = y + FieldManualPage.BLOCK_GAP
    end
    y = y + FieldManualPage.SECTION_GAP - FieldManualPage.BLOCK_GAP
    self.height = y
    self.pane:SetHeight(math.max(1, y))
    self.content:SetHeight(math.max(1, y))
    -- Still in range if the text got shorter.
    local offset = math.max(0, math.min(self.scroll.offset or 0, y - self:ViewHeight()))
    self.scroll.offset = offset
    self.scroll:SetVerticalScroll(offset)
    self:RefreshTabs()
end

-- One tab per section, in a row under the title; the chosen one is filled.
function Page:BuildTabs()
    local data = addon.FieldManual
    local width = FieldManualPage.WIDTH - FieldManualPage.MARGIN * 2
    local strip = self.view:CreateFrame("Frame", self.frame)
    strip:SetSize(width, FieldManualPage.TAB_HEIGHT + 4)
    strip:SetPoint("TOPLEFT", self.frame, "TOPLEFT", FieldManualPage.MARGIN, -FieldManualPage.TABS_TOP)
    Theme.Fill(strip, "raised")
    Theme.Border(strip, "border")
    local count = #data.SECTIONS
    local tabWidth = math.floor((width - 4) / count)
    local index
    for index = 1, count do
        local tab = self.view:CreateFrame("Button", strip)
        tab:SetSize(tabWidth, FieldManualPage.TAB_HEIGHT)
        tab:SetPoint("LEFT", strip, "LEFT", 2 + (index - 1) * tabWidth, 0)
        tab.fill = Theme.Fill(tab, "primary")
        tab.label = Theme.Text(tab, data.SECTIONS[index].tab, "semibold", 12, "label")
        tab.label:SetPoint("LEFT", tab, "LEFT", 4, 0)
        tab.label:SetPoint("RIGHT", tab, "RIGHT", -4, 0)
        tab.label:SetJustifyH("CENTER")
        tab.label:SetWordWrap(false)
        tab.sectionIndex = index
        tab:SetScript("OnClick", function()
            self:Select(index)
        end)
        self.tabs[index] = tab
    end
    self.tabStrip = strip
end

function Page:RefreshTabs()
    local index, tab
    for index, tab in pairs(self.tabs) do
        if index == self.selected then
            tab.fill:Show()
            tab.label:SetTextColor(Theme.Color("onPrimary"))
        else
            tab.fill:Hide()
            tab.label:SetTextColor(Theme.Color("label"))
        end
    end
end

-- Shows section `index` from its top.
function Page:Select(index)
    if addon.FieldManual.SECTIONS[index] == nil or index == self.selected then
        return
    end
    self.selected = index
    self.scroll.offset = 0
    self.scroll:SetVerticalScroll(0)
    self:Layout()
end

function Page:ViewHeight()
    local height = type(self.scroll.GetHeight) == "function" and self.scroll:GetHeight() or nil
    return tonumber(height) or 0
end

-- Builds the page in `parent`. `view` makes frames: it has CreateFrame(kind,
-- parent) (the EDC window does). Returns the page frame.
function FieldManualPage.Build(view, parent)
    local frame = view:CreateFrame("Frame", parent)
    frame:SetAllPoints(parent)
    local title = Theme.Text(frame, string.upper(addon.FieldManual.TITLE), "semibold", 12, "label")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", FieldManualPage.MARGIN, -18)
    local scroll = view:CreateFrame("ScrollFrame", frame)
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -FieldManualPage.BODY_TOP)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    local content = view:CreateFrame("Frame", scroll)
    content:SetSize(FieldManualPage.WIDTH, 1)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    local page = setmetatable({ view = view, frame = frame, scroll = scroll, content = content,
        title = title, panes = {}, tabs = {}, selected = 1 }, Page)
    page:BuildTabs()
    scroll.offset = 0
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local range = math.max(0, page.height - page:ViewHeight())
        local offset = math.max(0, math.min(range, (scroll.offset or 0) - delta * FieldManualPage.STEP))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    page:Layout()
    frame:SetScript("OnShow", function()
        page:Layout()
    end)
    frame.manual = page
    return frame
end
