local _, addon = ...

-- The Base loadout page of the expanded view, drawn as in the canvas: the
-- add box, then the Carry rows (icon, name, count box, remove).
--
-- Adding: with the add box focused, shift-clicking an item link anywhere
-- (chat, a vendor, the Auction House, the bags) adds the item. The game
-- sends shift-clicked links through ChatEdit_InsertLink; EDC post-hooks it
-- (and ChatFrameUtil.InsertLink, where a client has moved it there) and
-- takes the link while its box has focus. This is a best guess for Forever,
-- not yet confirmed in game. As a fallback that needs no hook, typing an
-- item ID or pasting a link and pressing Enter adds it too.
local Theme = addon.Theme
local ItemInfo = addon.ItemInfo

local BaseEditor = {
    ROW_HEIGHT = 44,
    ROW_GAP = 6,
    HIGHLIGHT_SECONDS = 2,
    MESSAGE_SECONDS = 4,
    PLACEHOLDER = "Shift-click an item link, or type an item ID and press Enter",
}
addon.BaseEditor = BaseEditor

local View = {}
View.__index = View

-- options: environment, state (CarryState), itemInfo (ItemInfo),
-- characterName (function -> the character's name)
function BaseEditor.Create(options)
    local view = setmetatable({
        environment = options.environment,
        state = options.state,
        itemInfo = options.itemInfo,
        characterName = options.characterName or function()
            return ""
        end,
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

-- Runs fn after `seconds`, where the client has C_Timer.
function View:After(seconds, fn)
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(seconds, fn)
    end
end

-- Adds the item in `link` (a link or an item ID). Returns whether it did.
function View:AddFrom(text)
    local itemID = ItemInfo.IDFromLink(text)
    if itemID == nil and type(text) == "string" then
        itemID = tonumber(string.match(text, "^%s*(%d+)%s*$"))
    end
    if itemID == nil then
        self:Message("That isn't an item link or item ID.")
        return false
    end
    local ok, reason, index = self.state:Add(itemID)
    if ok then
        self:Message("")
        return true
    end
    if reason == "duplicate" then
        self:Message("Already on your Base loadout.")
        self:Highlight(itemID)
    else
        self:Message("That isn't an item link or item ID.")
    end
    return false
end

function View:Message(text)
    if self.message == nil then
        return
    end
    self.message:SetText(text or "")
    self.messageSerial = (self.messageSerial or 0) + 1
    local serial = self.messageSerial
    if text ~= nil and text ~= "" then
        self:After(BaseEditor.MESSAGE_SECONDS, function()
            if self.messageSerial == serial then
                self.message:SetText("")
            end
        end)
    end
end

-- Picks out an existing row (a refused duplicate) for a moment.
function View:Highlight(itemID)
    self.highlighted = itemID
    self:Refresh()
    self:After(BaseEditor.HIGHLIGHT_SECONDS, function()
        if self.highlighted == itemID then
            self.highlighted = nil
            self:Refresh()
        end
    end)
end

-- A shift-clicked link, while the add box has focus.
function View:OnInsertLink(link)
    local box = self.addBox
    if box == nil or type(box.HasFocus) ~= "function" or not box:HasFocus() then
        return
    end
    if self:AddFrom(link) then
        box:SetText("")
    end
end

function View:HookLinks()
    local environment = self.environment
    local hook = environment.hooksecurefunc
    if type(hook) ~= "function" then
        return
    end
    local function onLink(link)
        self:OnInsertLink(link)
    end
    if type(environment.ChatEdit_InsertLink) == "function" then
        pcall(hook, "ChatEdit_InsertLink", onLink)
    end
    local util = environment.ChatFrameUtil
    if type(util) == "table" and type(util.InsertLink) == "function" then
        pcall(hook, util, "InsertLink", onLink)
    end
end

function View:BuildAddBox(page)
    local holder = self:CreateFrame("Frame", page)
    holder:SetHeight(40)
    holder:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -56)
    holder:SetPoint("RIGHT", page, "RIGHT", -20, 0)
    Theme.Border(holder, "dashed")
    local plus = Theme.Texture(holder, "ARTWORK", Theme.TEXTURES.plus, "label")
    plus:SetSize(14, 14)
    plus:SetPoint("LEFT", holder, "LEFT", 12, 0)

    local box = self:CreateFrame("EditBox", holder)
    box:SetPoint("LEFT", plus, "RIGHT", 8, 0)
    box:SetPoint("RIGHT", holder, "RIGHT", -12, 0)
    box:SetHeight(30)
    box:SetAutoFocus(false)
    Theme.Font(box, "regular", 12, "text")
    local placeholder = Theme.Text(holder, BaseEditor.PLACEHOLDER, "regular", 12, "label")
    placeholder:SetPoint("LEFT", box, "LEFT", 0, 0)
    local function showPlaceholder()
        local text = box:GetText()
        if (text == nil or text == "") and not box:HasFocus() then
            placeholder:Show()
        else
            placeholder:Hide()
        end
    end
    box:SetScript("OnEditFocusGained", function()
        placeholder:Hide()
    end)
    box:SetScript("OnEditFocusLost", showPlaceholder)
    box:SetScript("OnTextChanged", showPlaceholder)
    box:SetScript("OnEnterPressed", function()
        local text = box:GetText()
        if text ~= nil and text ~= "" and self:AddFrom(text) then
            box:SetText("")
        end
    end)
    box:SetScript("OnEscapePressed", function()
        box:SetText("")
        box:ClearFocus()
    end)
    holder:EnableMouse(true)
    holder:SetScript("OnMouseDown", function()
        box:SetFocus()
    end)
    self.addBox, self.addHolder, self.placeholder = box, holder, placeholder

    self.message = Theme.Text(page, "", "regular", 11, "label")
    self.message:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 2, -6)
end

function View:Build(parent)
    local page = self:CreateFrame("Frame", parent)
    page:SetAllPoints(parent)
    self.page = page

    self.heading = Theme.Text(page, "Base loadout", "semibold", 17, "text")
    self.heading:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -18)
    self.subheading = Theme.Text(page, "", "regular", 12, "label")
    self.subheading:SetPoint("BOTTOMLEFT", self.heading, "BOTTOMRIGHT", 10, 1)

    self:BuildAddBox(page)

    self.carryHeading = Theme.Text(page, "", "semibold", 12, "label")
    self.carryHeading:SetPoint("TOPLEFT", self.addHolder, "BOTTOMLEFT", 0, -28)
    self.carryHint = Theme.Text(page, "bring exactly this many", "regular", 11, "label")
    self.carryHint:SetPoint("LEFT", self.carryHeading, "RIGHT", 8, 0)
    self.empty = Theme.Text(page, "Nothing yet. Add the things you always want to carry.", "regular", 12, "muted")
    self.empty:SetPoint("TOPLEFT", self.carryHeading, "BOTTOMLEFT", 0, -12)

    local scroll = self:CreateFrame("ScrollFrame", page)
    scroll:SetPoint("TOPLEFT", self.carryHeading, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -20, 16)
    local list = self:CreateFrame("Frame", scroll)
    list:SetSize(660, 1)
    scroll:SetScrollChild(list)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local height = type(scroll.GetHeight) == "function" and scroll:GetHeight() or 0
        local range = math.max(0, (list.contentHeight or 0) - (height or 0))
        local offset = math.max(0, math.min(range, (scroll.offset or 0) - delta * (BaseEditor.ROW_HEIGHT + BaseEditor.ROW_GAP)))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    self.scroll, self.list = scroll, list

    self:HookLinks()
    self:Refresh()
    return page
end

-- Saves what's in a count box, or puts the saved count back.
function View:CommitCount(row)
    -- A row removed while its box had focus has nothing to save.
    if row.itemID == nil or addon.ListEditing.Find(self.state.base, row.itemID) == nil then
        return
    end
    local ok = self.state:SetCount(row.itemID, row.countBox:GetText())
    if not ok then
        local index = addon.ListEditing.Find(self.state.base, row.itemID)
        if index ~= nil then
            row.countBox:SetText(tostring(self.state.base[index].count))
        end
        self:Message("Counts are whole numbers from 0 to 9999.")
    end
end

function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    local list = self.list
    row = self:CreateFrame("Frame", list)
    row:SetHeight(BaseEditor.ROW_HEIGHT)
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(index - 1) * (BaseEditor.ROW_HEIGHT + BaseEditor.ROW_GAP))
    row:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    Theme.Fill(row, "surface")
    row.edges = Theme.Border(row, "divider")

    local iconButton = self:CreateFrame("Button", row)
    iconButton:SetSize(30, 30)
    iconButton:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.icon = iconButton:CreateTexture(nil, "ARTWORK")
    row.icon:SetAllPoints(iconButton)
    iconButton:SetScript("OnEnter", function()
        addon.ItemTooltip.Show(self.environment, iconButton, row.itemID)
    end)
    iconButton:SetScript("OnLeave", function()
        addon.ItemTooltip.Hide(self.environment)
    end)
    row.iconButton = iconButton

    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("LEFT", iconButton, "RIGHT", 10, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -110, 0)
    row.name:SetJustifyH("LEFT")

    row.removeButton = self:CreateFrame("Button", row)
    row.removeButton:SetSize(28, 28)
    row.removeButton:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    local trash = Theme.Texture(row.removeButton, "ARTWORK", Theme.TEXTURES.trash, "label")
    trash:SetSize(14, 14)
    trash:SetPoint("CENTER", row.removeButton, "CENTER", 0, 0)
    row.removeButton:SetScript("OnEnter", function()
        trash:SetVertexColor(Theme.Color("text"))
    end)
    row.removeButton:SetScript("OnLeave", function()
        trash:SetVertexColor(Theme.Color("label"))
    end)
    row.removeButton:SetScript("OnClick", function()
        if row.itemID ~= nil then
            self.state:Remove(row.itemID)
        end
    end)

    local countBox = self:CreateFrame("EditBox", row)
    countBox:SetSize(52, 28)
    countBox:SetPoint("RIGHT", row.removeButton, "LEFT", -6, 0)
    countBox:SetAutoFocus(false)
    countBox:SetNumeric(true)
    countBox:SetMaxLetters(4)
    countBox:SetJustifyH("CENTER")
    Theme.Font(countBox, "regular", 12, "text")
    Theme.Fill(countBox, "input")
    Theme.Border(countBox, "inputEdge")
    countBox:SetScript("OnEnterPressed", function()
        countBox:ClearFocus()
    end)
    countBox:SetScript("OnEditFocusLost", function()
        self:CommitCount(row)
    end)
    countBox:SetScript("OnEscapePressed", function()
        local index = addon.ListEditing.Find(self.state.base, row.itemID)
        if index ~= nil then
            countBox:SetText(tostring(self.state.base[index].count))
        end
        countBox:ClearFocus()
    end)
    row.countBox = countBox

    self.rows[index] = row
    return row
end

function View:Refresh()
    if self.page == nil then
        return
    end
    local name = self.characterName()
    self.subheading:SetText((name ~= nil and name ~= "" and (name .. " only · ") or "") .. "always on")
    local entries = self.state.base
    self.carryHeading:SetText("CARRY · " .. #entries)
    if #entries == 0 then
        self.empty:Show()
    else
        self.empty:Hide()
    end
    local index
    for index = 1, #entries do
        local entry = entries[index]
        local row = self:Row(index)
        local itemName, icon = self.itemInfo:Get(entry.itemID)
        row.itemID = entry.itemID
        row.icon:SetTexture(icon)
        row.name:SetText(itemName)
        -- Never overwrite what the player is typing.
        if not row.countBox:HasFocus() then
            row.countBox:SetText(tostring(entry.count))
        end
        local edge = entry.itemID == self.highlighted and "highlight" or "divider"
        local side
        for side = 1, #row.edges do
            row.edges[side]:SetVertexColor(Theme.Color(edge))
        end
        row:Show()
    end
    for index = #entries + 1, #self.rows do
        self.rows[index].itemID = nil
        self.rows[index]:Hide()
    end
    local height = #entries * (BaseEditor.ROW_HEIGHT + BaseEditor.ROW_GAP)
    self.list.contentHeight = height
    self.list:SetHeight(math.max(1, height))
end
