local _, addon = ...

-- The Field Manual page: the guide in Core/FieldManual, drawn top to bottom
-- in a scrolling view. A jump list of the sections sits at the top; headings,
-- paragraphs, bullet and numbered lists and tables (aligned rows) follow.
local Theme = addon.Theme

local FieldManualPage = {
    -- The content area is 700 wide: 20 + 660 + 20.
    WIDTH = 700,
    MARGIN = 20,
    STEP = 40,
    LINE = 15,
    BLOCK_GAP = 10,
    SECTION_GAP = 26,
    INDENT = 18,
    -- Each table's column widths, as shares of the table's width.
    SHARES = {
        [2] = { 0.3, 0.7 },
        [3] = { 0.26, 0.2, 0.54 },
    },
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

-- Puts `text` at (x, -y) in the content, `width` wide, wrapped. Returns its
-- height.
function Page:Text(text, x, y, width, style, size, color)
    local fontString = Theme.Text(self.content, text, style, size, color)
    fontString:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
    fontString:SetWidth(width)
    fontString:SetJustifyH("LEFT")
    fontString:SetWordWrap(true)
    table.insert(self.texts, fontString)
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

-- Draws every section into the content; records where each starts so the
-- jump list can scroll to it.
function Page:Layout()
    local data = addon.FieldManual
    local width = FieldManualPage.WIDTH - FieldManualPage.MARGIN * 2
    local x = FieldManualPage.MARGIN
    local y = 18
    self.starts = {}
    y = y + self:Text(string.upper(data.TITLE), x, y, width, "semibold", 12, "label") + 8
    -- The jump list.
    local index
    for index = 1, #data.SECTIONS do
        local section = data.SECTIONS[index]
        local link = self.view:CreateFrame("Button", self.content)
        link:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
        link:SetSize(width, 20)
        link.label = Theme.Text(link, section.title, "regular", 12, "soft")
        link.label:SetPoint("LEFT", link, "LEFT", 0, 0)
        link:SetScript("OnEnter", function()
            link.label:SetTextColor(Theme.Color("text"))
        end)
        link:SetScript("OnLeave", function()
            link.label:SetTextColor(Theme.Color("soft"))
        end)
        link:SetScript("OnClick", function()
            self:JumpTo(index)
        end)
        link.sectionIndex = index
        self.links[index] = link
        y = y + 20
    end
    y = y + FieldManualPage.SECTION_GAP
    for index = 1, #data.SECTIONS do
        local section = data.SECTIONS[index]
        self.starts[index] = y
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
    end
    self.height = y
    self.content:SetHeight(math.max(1, y))
end

-- Scrolls so section `index` is at the top of the view.
function Page:JumpTo(index)
    local scroll = self.scroll
    local view = self:ViewHeight()
    local range = math.max(0, self.height - view)
    local offset = math.max(0, math.min(range, (self.starts[index] or 0) - 10))
    scroll.offset = offset
    scroll:SetVerticalScroll(offset)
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
    local scroll = view:CreateFrame("ScrollFrame", frame)
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    local content = view:CreateFrame("Frame", scroll)
    content:SetSize(FieldManualPage.WIDTH, 1)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    local page = setmetatable({ view = view, frame = frame, scroll = scroll, content = content,
        texts = {}, links = {} }, Page)
    scroll.offset = 0
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local range = math.max(0, page.height - page:ViewHeight())
        local offset = math.max(0, math.min(range, (scroll.offset or 0) - delta * FieldManualPage.STEP))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    page:Layout()
    frame.manual = page
    return frame
end
