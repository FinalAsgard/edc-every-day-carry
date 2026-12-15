local _, addon = ...

-- The compact view, drawn as in the canvas: the active lists (just "Base"
-- for now), then Still need as "have / need" rows, or Squared away. It
-- redraws when the carry state changes (edits, bag changes, an item's data
-- arriving), and tells the window its height so the window fits it.
local Theme = addon.Theme

local KitCheck = {
    CHIPS_HEIGHT = 38,
    ROW_HEIGHT = 44,
    ROW_GAP = 6,
    SQUARED_HEIGHT = 230,
}
addon.KitCheck = KitCheck

local View = {}
View.__index = View

-- options: environment, state (CarryState), itemInfo (ItemInfo)
function KitCheck.Create(options)
    local view = setmetatable({
        environment = options.environment,
        state = options.state,
        itemInfo = options.itemInfo,
        rows = {},
    }, View)
    view.state:OnChange(function()
        view:Refresh()
    end)
    view.itemInfo:OnLoaded(function()
        view:Refresh()
    end)
    return view
end

function View:CreateFrame(frameType, parent)
    return self.environment.CreateFrame(frameType, nil, parent)
end

-- The "Base" chip: always on, so it carries a lock.
function View:BuildChips(page)
    local chip = self:CreateFrame("Frame", page)
    chip:SetSize(64, 26)
    chip:SetPoint("TOPLEFT", page, "TOPLEFT", 16, 0)
    Theme.Fill(chip, "raised")
    Theme.Border(chip, "border")
    local lock = Theme.Texture(chip, "ARTWORK", Theme.TEXTURES.lock, "muted")
    lock:SetSize(11, 11)
    lock:SetPoint("LEFT", chip, "LEFT", 10, 0)
    local label = Theme.Text(chip, addon.CarryState.BASE, "semibold", 12, "text")
    label:SetPoint("LEFT", lock, "RIGHT", 6, 0)
    self.baseChip = chip
    local divider = Theme.Texture(page, "BORDER", nil, "divider")
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -KitCheck.CHIPS_HEIGHT)
    divider:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -KitCheck.CHIPS_HEIGHT)
end

function View:BuildSquaredAway(page)
    local squared = self:CreateFrame("Frame", page)
    squared:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -KitCheck.CHIPS_HEIGHT)
    squared:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    local ring = Theme.Texture(squared, "ARTWORK", Theme.TEXTURES.ring, "gold")
    ring:SetSize(64, 64)
    ring:SetPoint("TOP", squared, "TOP", 0, -36)
    local check = Theme.Texture(squared, "OVERLAY", Theme.TEXTURES.check, "gold")
    check:SetSize(30, 30)
    check:SetPoint("CENTER", ring, "CENTER", 0, 0)
    local heading = Theme.Text(squared, "SQUARED AWAY", "semibold", 22, "text")
    heading:SetPoint("TOP", ring, "BOTTOM", 0, -14)
    local body = Theme.Text(squared, "", "regular", 12, "muted")
    body:SetPoint("TOP", heading, "BOTTOM", 0, -10)
    body:SetWidth(300)
    body:SetJustifyH("CENTER")
    squared.body = body
    self.squared = squared
end

-- Still need and Leave behind share one list, which scrolls once it's
-- taller than MAX_HEIGHT.
function View:BuildNeed(page)
    local need = self:CreateFrame("Frame", page)
    need:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -KitCheck.CHIPS_HEIGHT - 12)
    need:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 0)
    local scroll = self:CreateFrame("ScrollFrame", need)
    scroll:SetPoint("TOPLEFT", need, "TOPLEFT", 0, 0)
    scroll:SetPoint("RIGHT", need, "RIGHT", 0, 0)
    scroll:SetHeight(1)
    local list = self:CreateFrame("Frame", scroll)
    list:SetSize(348, 1)
    scroll:SetScrollChild(list)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local range = math.max(0, (list.contentHeight or 0) - (scroll.viewHeight or 0))
        local offset = math.max(0, math.min(range, (scroll.offset or 0) - delta * (KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP)))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    need.scroll, need.list = scroll, list
    need.needHeading = Theme.Text(list, "", "semibold", 12, "label")
    need.leaveHeading = Theme.Text(list, "", "semibold", 12, "label")
    self.need = need
end

function View:Build(parent)
    local page = self:CreateFrame("Frame", parent)
    page:SetAllPoints(parent)
    self.page = page
    self:BuildChips(page)
    self:BuildSquaredAway(page)
    self:BuildNeed(page)
    self:Refresh()
    return page
end

-- One row: icon tile, name, the list that set it, and the numbers.
function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    local list = self.need.list
    row = self:CreateFrame("Button", list)
    row:SetHeight(KitCheck.ROW_HEIGHT)
    Theme.Fill(row, "surface")
    Theme.Border(row, "divider")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -1)
    row.name:SetPoint("RIGHT", row, "RIGHT", -96, 0)
    row.name:SetJustifyH("LEFT")
    row.source = Theme.Text(row, "", "regular", 11, "label")
    row.source:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.count = Theme.Text(row, "", "regular", 13, "label")
    row.count:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    row:SetScript("OnEnter", function()
        addon.ItemTooltip.Show(self.environment, row, row.itemID)
    end)
    row:SetScript("OnLeave", function()
        addon.ItemTooltip.Hide(self.environment)
    end)
    self.rows[index] = row
    return row
end

-- "12 / 20": the count carried in the short color, the need muted.
function KitCheck.CountText(have, need)
    return Theme.ColorCode("short") .. tostring(have) .. "|r" .. Theme.ColorCode("label") .. " / "
        .. tostring(need) .. "|r"
end

-- "8 (carry 20)" or "12 (limit 0)": how many to leave behind in the over
-- color, then the rule it's over, muted.
function KitCheck.LeaveText(extra, mode, max)
    return Theme.ColorCode("over") .. tostring(extra) .. "|r" .. Theme.ColorCode("label") .. " ("
        .. (mode == "limit" and "limit " or "carry ") .. tostring(max) .. ")|r"
end

KitCheck.SECTION_HEADING = 20
KitCheck.SECTION_GAP = 14
KitCheck.MAX_HEIGHT = 8 * (KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP)

-- Lays out one section from y (going down). Returns the next y and row index.
function View:Section(heading, title, items, countText, y, rowIndex)
    local list = self.need.list
    if #items == 0 then
        heading:Hide()
        return y, rowIndex
    end
    if y > 0 then
        y = y + KitCheck.SECTION_GAP
    end
    heading:SetText(title .. " · " .. #items)
    heading:ClearAllPoints()
    heading:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
    heading:Show()
    y = y + KitCheck.SECTION_HEADING
    local index
    for index = 1, #items do
        local item = items[index]
        local row = self:Row(rowIndex)
        local name, icon = self.itemInfo:Get(item.itemID)
        row.itemID = item.itemID
        row.icon:SetTexture(icon)
        row.name:SetText(name)
        row.source:SetText(item.source or "")
        row.count:SetText(countText(item))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", list, "RIGHT", 0, 0)
        row:Show()
        y = y + KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP
        rowIndex = rowIndex + 1
    end
    return y, rowIndex
end

function View:Refresh()
    if self.page == nil then
        return
    end
    local summary = self.state:Summary()
    self.summary = summary
    local need = self.need
    if summary.allSet then
        need:Hide()
        self.squared:Show()
        if #self.state.base == 0 then
            self.squared.body:SetText("Your Base loadout is empty.\n✎ opens the editor to add what you always carry.")
        else
            self.squared.body:SetText("Every item on your Base loadout is on target.")
        end
        self.contentHeight = 0
    else
        self.squared:Hide()
        need:Show()
        local y, rowIndex = self:Section(need.needHeading, "STILL NEED", summary.stillNeed, function(item)
            return KitCheck.CountText(item.have, item.need)
        end, 0, 1)
        y, rowIndex = self:Section(need.leaveHeading, "LEAVE BEHIND", summary.leaveBehind, function(item)
            return KitCheck.LeaveText(item.extra, item.mode, item.max)
        end, y, rowIndex)
        local index
        for index = rowIndex, #self.rows do
            self.rows[index].itemID = nil
            self.rows[index]:Hide()
        end
        local view = math.min(y, KitCheck.MAX_HEIGHT)
        need.list.contentHeight = y
        need.list:SetHeight(math.max(1, y))
        need.scroll.viewHeight = view
        need.scroll:SetHeight(math.max(1, view))
        Theme.ClampScroll(need.scroll, y, view)
        self.contentHeight = view
    end
    if self.onLayout ~= nil then
        self.onLayout()
    end
end

-- The view's height under the window header.
function View:Height()
    if self.summary == nil then
        self:Refresh()
    end
    if self.summary == nil or self.summary.allSet then
        return KitCheck.CHIPS_HEIGHT + KitCheck.SQUARED_HEIGHT
    end
    return KitCheck.CHIPS_HEIGHT + 12 + self.contentHeight + 6
end
