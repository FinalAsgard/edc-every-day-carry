local _, addon = ...

-- The compact view, drawn as in the canvas: the header shows Base (always
-- on) and one Lists chip (a count badge, gray at 0 and gold at 1+, with the
-- active list names beside it), then Still need and Leave behind, or
-- Squared away. The chip opens a dropdown of this character's lists under
-- category headings, each with a checkbox, ending with "New list…". Each
-- row also has Delete (a list only this character uses, after asking) or
-- Stop using (a shared list; the others keep it). It
-- redraws when the carry state changes (edits, bag changes, lists switched
-- on or off, an item's data arriving), and tells the window its height so
-- the window fits it.
local Theme = addon.Theme

local KitCheck = {
    CHIPS_HEIGHT = 38,
    ROW_HEIGHT = 44,
    ROW_GAP = 6,
    SQUARED_HEIGHT = 230,
    LISTS_CHIP_WIDTH = 84,
    MENU_WIDTH = 260,
    MENU_ROW = 32,
    MENU_HEADING = 24,
    DELETE_TIP = "Delete this list.",
    STOP_TIP = "Stop using this list. Other characters keep it.",
}
addon.KitCheck = KitCheck

local View = {}
View.__index = View

-- options: environment, state (CarryState), itemInfo (ItemInfo),
-- onNewList (function: open the New list dialog)
function KitCheck.Create(options)
    local view = setmetatable({
        environment = options.environment,
        state = options.state,
        itemInfo = options.itemInfo,
        onNewList = options.onNewList or function() end,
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
    self:BuildListsChip(page)
    local divider = Theme.Texture(page, "BORDER", nil, "divider")
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -KitCheck.CHIPS_HEIGHT)
    divider:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -KitCheck.CHIPS_HEIGHT)
end

-- "Lists", a count badge and a chevron; then the active names, muted.
function View:BuildListsChip(page)
    local chip = self:CreateFrame("Button", page)
    chip:SetSize(KitCheck.LISTS_CHIP_WIDTH, 26)
    chip:SetPoint("LEFT", self.baseChip, "RIGHT", 6, 0)
    Theme.Fill(chip, "surface")
    Theme.Border(chip, "border")
    chip.label = Theme.Text(chip, "Lists", "regular", 12, "text")
    chip.label:SetPoint("LEFT", chip, "LEFT", 10, 0)
    local badge = self:CreateFrame("Frame", chip)
    badge:SetSize(20, 18)
    badge:SetPoint("LEFT", chip.label, "RIGHT", 6, 0)
    badge.fill = Theme.Fill(badge, "raised")
    badge.count = Theme.Text(badge, "0", "semibold", 11, "label")
    badge.count:SetPoint("CENTER", badge, "CENTER", 0, 0)
    chip.badge = badge
    local chevron = Theme.Texture(chip, "ARTWORK", Theme.TEXTURES.chevron, "label")
    chevron:SetSize(10, 10)
    chevron:SetPoint("RIGHT", chip, "RIGHT", -8, 0)
    chip:SetScript("OnClick", function()
        self:ToggleListsMenu()
    end)
    self.listsChip = chip

    self.activeNames = Theme.Text(page, "", "regular", 11, "label")
    self.activeNames:SetPoint("LEFT", chip, "RIGHT", 8, 0)
    self.activeNames:SetPoint("RIGHT", page, "RIGHT", -16, 0)
    self.activeNames:SetJustifyH("LEFT")
    self.activeNames:SetWordWrap(false)
end

-- The badge and names for the lists switched on.
function View:RefreshChips()
    local names = self.state:ActiveNames()
    local badge = self.listsChip.badge
    badge.count:SetText(tostring(#names))
    if #names > 0 then
        badge.fill:SetVertexColor(Theme.Color("badgeGold"))
        badge.count:SetTextColor(Theme.Color("badgeText"))
    else
        badge.fill:SetVertexColor(Theme.Color("raised"))
        badge.count:SetTextColor(Theme.Color("label"))
    end
    self.activeNames:SetText(table.concat(names, " · "))
    if self.menu ~= nil and self.menuCatcher:IsShown() then
        self:FillListsMenu()
    end
end

-- The Lists dropdown: under the chip, closed by clicking elsewhere or
-- Escape. Switching a list on or off keeps it open.
function View:BuildListsMenu()
    local environment = self.environment
    local catcher = self:CreateFrame("Button", environment.UIParent)
    catcher:SetAllPoints(environment.UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    catcher:SetScript("OnClick", function()
        self:CloseListsMenu()
    end)
    catcher:Hide()
    local menu = self:CreateFrame("Frame", catcher)
    menu:SetWidth(KitCheck.MENU_WIDTH)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    menu:EnableKeyboard(true)
    menu:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then
            self:CloseListsMenu()
        end
    end)
    Theme.Fill(menu, "menu")
    Theme.Border(menu, "iconEdge")
    menu.headings, menu.items = {}, {}
    menu.separator = Theme.Texture(menu, "ARTWORK", nil, "border")
    menu.separator:SetHeight(1)
    menu.newList = self:MenuButton(menu)
    menu.newList.label:SetText("New list…")
    menu.newList.box:Hide()
    menu.newList.plus = Theme.Texture(menu.newList, "ARTWORK", Theme.TEXTURES.plus, "soft")
    menu.newList.plus:SetSize(14, 14)
    menu.newList.plus:SetPoint("LEFT", menu.newList, "LEFT", 8, 0)
    menu.newList:SetScript("OnClick", function()
        self:CloseListsMenu()
        self.onNewList()
    end)
    self.menu, self.menuCatcher = menu, catcher
end

-- A dropdown row: a checkbox, the name and the item count.
function View:MenuButton(menu)
    local item = self:CreateFrame("Button", menu)
    item:SetHeight(KitCheck.MENU_ROW)
    item.fill = Theme.Fill(item, "selected")
    item.fill:Hide()
    item:SetScript("OnEnter", function()
        item.fill:Show()
    end)
    item:SetScript("OnLeave", function()
        item.fill:Hide()
    end)
    local box = self:CreateFrame("Frame", item)
    box:SetSize(16, 16)
    box:SetPoint("LEFT", item, "LEFT", 8, 0)
    box.fill = Theme.Fill(box, "input")
    box.edges = Theme.Border(box, "highlight")
    box.check = Theme.Texture(box, "ARTWORK", Theme.TEXTURES.check, "background")
    box.check:SetSize(12, 12)
    box.check:SetPoint("CENTER", box, "CENTER", 0, 0)
    item.box = box
    item.label = Theme.Text(item, "", "regular", 12, "text")
    item.label:SetPoint("LEFT", item, "LEFT", 34, 0)
    item.items = Theme.Text(item, "", "regular", 11, "label")
    item.items:SetPoint("RIGHT", item, "RIGHT", -8, 0)
    return item
end

-- A row's small icon button: Delete, or Stop using for a shared list.
function View:BuildRowAction(item)
    local action = self:CreateFrame("Button", item)
    action:SetSize(22, 22)
    action:SetPoint("RIGHT", item, "RIGHT", -4, 0)
    action.icon = Theme.Texture(action, "ARTWORK", Theme.TEXTURES.trash, "faint")
    action.icon:SetSize(12, 12)
    action.icon:SetPoint("CENTER", action, "CENTER", 0, 0)
    action:SetScript("OnEnter", function()
        action.icon:SetVertexColor(Theme.Color("text"))
        local tooltip = self.environment.GameTooltip
        if type(tooltip) == "table" then
            pcall(tooltip.SetOwner, tooltip, action, "ANCHOR_RIGHT")
            pcall(tooltip.SetText, tooltip, action.tip, 1, 1, 1, 1, true)
            pcall(tooltip.Show, tooltip)
        end
    end)
    action:SetScript("OnLeave", function()
        action.icon:SetVertexColor(Theme.Color("faint"))
        local tooltip = self.environment.GameTooltip
        if type(tooltip) == "table" and type(tooltip.Hide) == "function" then
            pcall(tooltip.Hide, tooltip)
        end
    end)
    action:SetScript("OnClick", function()
        if item.listId == nil then
            return
        end
        if item.shared then
            self.state:Unlink(item.listId)
        else
            self:CloseListsMenu()
            self:ConfirmDelete(item.listId, item.listName)
        end
    end)
    item.items:ClearAllPoints()
    item.items:SetPoint("RIGHT", action, "LEFT", -4, 0)
    item.action = action
end

-- "Delete <name>?": asks first, over the Kit check.
function View:BuildConfirm()
    local confirm = self:CreateFrame("Frame", self.environment.UIParent)
    confirm:SetSize(320, 124)
    confirm:SetFrameStrata("DIALOG")
    confirm:EnableMouse(true)
    Theme.Fill(confirm, "menu")
    Theme.Border(confirm, "iconEdge")
    confirm.title = Theme.Text(confirm, "", "semibold", 14, "text")
    confirm.title:SetPoint("TOPLEFT", confirm, "TOPLEFT", 16, -16)
    confirm.title:SetPoint("RIGHT", confirm, "RIGHT", -16, 0)
    confirm.title:SetJustifyH("LEFT")
    confirm.body = Theme.Text(confirm, "It comes out of your library. This can't be undone.", "regular", 12, "muted")
    confirm.body:SetPoint("TOPLEFT", confirm.title, "BOTTOMLEFT", 0, -8)
    confirm.body:SetPoint("RIGHT", confirm, "RIGHT", -16, 0)
    confirm.body:SetJustifyH("LEFT")
    local function button(label, x)
        local b = self:CreateFrame("Button", confirm)
        b:SetSize(84, 28)
        b:SetPoint("BOTTOMRIGHT", confirm, "BOTTOMRIGHT", x, 14)
        b.label = Theme.Text(b, label, "semibold", 12, "text")
        b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
        return b
    end
    confirm.delete = button("Delete", -14)
    Theme.Primary(confirm.delete, confirm.delete.label)
    confirm.cancel = button("Cancel", -104)
    Theme.Fill(confirm.cancel, "raised")
    confirm.delete:SetScript("OnClick", function()
        confirm:Hide()
        if confirm.listId ~= nil then
            self.state:DeleteList(confirm.listId)
        end
    end)
    confirm.cancel:SetScript("OnClick", function()
        confirm:Hide()
    end)
    confirm:Hide()
    self.confirm = confirm
end

function View:ConfirmDelete(id, name)
    if self.confirm == nil then
        self:BuildConfirm()
    end
    self.confirm.listId = id
    self.confirm.title:SetText("Delete " .. (name or "this list") .. "?")
    self.confirm:ClearAllPoints()
    self.confirm:SetPoint("CENTER", self.page or self.environment.UIParent, "CENTER", 0, 0)
    self.confirm:Show()
end

local function drawCheckbox(box, on)
    box.fill:SetVertexColor(Theme.Color(on and "soft" or "input"))
    if on then
        box.check:Show()
    else
        box.check:Hide()
    end
end

-- Lays the dropdown out: a heading per category, a row per list.
function View:FillListsMenu()
    local menu = self.menu
    local groups = self.state:Groups()
    local y = 6
    local headingIndex, itemIndex = 1, 1
    local groupIndex
    for groupIndex = 1, #groups do
        local group = groups[groupIndex]
        local heading = menu.headings[headingIndex]
        if heading == nil then
            heading = Theme.Text(menu, "", "semibold", 11, "label")
            menu.headings[headingIndex] = heading
        end
        heading:SetText(string.upper(group.name))
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", menu, "TOPLEFT", 14, -y - 8)
        heading:Show()
        headingIndex = headingIndex + 1
        y = y + KitCheck.MENU_HEADING
        local index
        for index = 1, #group.lists do
            local entry = group.lists[index]
            local item = menu.items[itemIndex]
            if item == nil then
                item = self:MenuButton(menu)
                item:SetScript("OnClick", function()
                    if item.listId ~= nil then
                        self.state:SetActive(item.listId, not item.active)
                    end
                end)
                self:BuildRowAction(item)
                menu.items[itemIndex] = item
            end
            item.listId, item.active, item.listName = entry.id, entry.active, entry.list.name
            item.shared = self.state:IsShared(entry.id)
            item.action.icon:SetTexture(item.shared and Theme.TEXTURES.close or Theme.TEXTURES.trash)
            item.action.tip = item.shared and KitCheck.STOP_TIP or KitCheck.DELETE_TIP
            item.label:SetText(entry.list.name)
            local count = #entry.list.items
            item.items:SetText(count .. (count == 1 and " item" or " items"))
            drawCheckbox(item.box, entry.active)
            item:ClearAllPoints()
            item:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -y)
            item:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
            item:Show()
            y = y + KitCheck.MENU_ROW
            itemIndex = itemIndex + 1
        end
    end
    local index
    for index = headingIndex, #menu.headings do
        menu.headings[index]:Hide()
    end
    for index = itemIndex, #menu.items do
        menu.items[index].listId = nil
        menu.items[index]:Hide()
    end
    if #groups > 0 then
        menu.separator:ClearAllPoints()
        menu.separator:SetPoint("TOPLEFT", menu, "TOPLEFT", 8, -y - 6)
        menu.separator:SetPoint("RIGHT", menu, "RIGHT", -8, 0)
        menu.separator:Show()
        y = y + 12
    else
        menu.separator:Hide()
    end
    menu.newList:ClearAllPoints()
    menu.newList:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -y)
    menu.newList:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
    menu.newList.label:ClearAllPoints()
    menu.newList.label:SetPoint("LEFT", menu.newList.plus, "RIGHT", 10, 0)
    y = y + KitCheck.MENU_ROW + 6
    menu:SetHeight(y)
end

function View:ToggleListsMenu()
    if self.menu ~= nil and self.menuCatcher:IsShown() then
        self:CloseListsMenu()
        return
    end
    if self.menu == nil then
        self:BuildListsMenu()
    end
    self:FillListsMenu()
    self.menu:ClearAllPoints()
    self.menu:SetPoint("TOPLEFT", self.listsChip, "BOTTOMLEFT", 0, -4)
    self.menuCatcher:Show()
end

function View:CloseListsMenu()
    if self.menuCatcher ~= nil then
        self.menuCatcher:Hide()
    end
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
    self:RefreshChips()
    local need = self.need
    if summary.allSet then
        need:Hide()
        self.squared:Show()
        if #summary.activeLists > 1 then
            self.squared.body:SetText("Every item on your active lists is on target.")
        elseif #self.state.base == 0 then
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
