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
    -- The tallest the list gets before it scrolls.
    MAX_ROWS = 8,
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

function View:BuildNeed(page)
    local need = self:CreateFrame("Frame", page)
    need:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -KitCheck.CHIPS_HEIGHT - 14)
    need:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    local heading = Theme.Text(need, "", "semibold", 12, "label")
    heading:SetPoint("TOPLEFT", need, "TOPLEFT", 16, 0)
    need.heading = heading

    -- The rows scroll once there are more than MAX_ROWS.
    local scroll = self:CreateFrame("ScrollFrame", need)
    scroll:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("RIGHT", need, "RIGHT", -16, 0)
    scroll:SetHeight(KitCheck.MAX_ROWS * (KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP))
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

-- One Still need row: icon tile, name, the list that needs it, have / need.
function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    local list = self.need.list
    row = self:CreateFrame("Button", list)
    row:SetHeight(KitCheck.ROW_HEIGHT)
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(index - 1) * (KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP))
    row:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    Theme.Fill(row, "surface")
    Theme.Border(row, "divider")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -1)
    row.name:SetPoint("RIGHT", row, "RIGHT", -80, 0)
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
    return "|cff5aa9f2" .. tostring(have) .. "|r|cff8a939b / " .. tostring(need) .. "|r"
end

function View:Refresh()
    if self.page == nil then
        return
    end
    local summary = self.state:Summary()
    self.summary = summary
    if summary.allSet then
        self.need:Hide()
        self.squared:Show()
        if #self.state.base == 0 then
            self.squared.body:SetText("Your Base loadout is empty.\n✎ opens the editor to add what you always carry.")
        else
            self.squared.body:SetText("Every item on your Base loadout is on target.")
        end
    else
        self.squared:Hide()
        self.need:Show()
        self.need.heading:SetText("STILL NEED · " .. #summary.stillNeed)
        local index
        for index = 1, #summary.stillNeed do
            local item = summary.stillNeed[index]
            local row = self:Row(index)
            local name, icon = self.itemInfo:Get(item.itemID)
            row.itemID = item.itemID
            row.icon:SetTexture(icon)
            row.name:SetText(name)
            row.source:SetText(item.source or "")
            row.count:SetText(KitCheck.CountText(item.have, item.need))
            row:Show()
        end
        for index = #summary.stillNeed + 1, #self.rows do
            self.rows[index]:Hide()
        end
        local shown = math.min(#summary.stillNeed, KitCheck.MAX_ROWS)
        local step = KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP
        self.need.list.contentHeight = #summary.stillNeed * step
        self.need.list:SetHeight(math.max(1, #summary.stillNeed * step))
        self.need.scroll.viewHeight = shown * step
        self.need.scroll:SetHeight(math.max(1, shown * step))
    end
    if self.onLayout ~= nil then
        self.onLayout()
    end
end

-- The view's height under the window header.
function View:Height()
    local summary = self.summary or self.state:Summary()
    if summary.allSet then
        return KitCheck.CHIPS_HEIGHT + KitCheck.SQUARED_HEIGHT
    end
    local shown = math.min(#summary.stillNeed, KitCheck.MAX_ROWS)
    return KitCheck.CHIPS_HEIGHT + 14 + 20 + shown * (KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP) + 10
end
