local _, addon = ...

-- The Manage Storage page: this character's list of items to keep in its
-- bank, each with a "keep N" amount. Items are added by dragging from the
-- bags or typing an item ID or exact name into the add box and pressing
-- Enter, as on the My lists editor. Each row shows the icon, the name, the
-- keep amount (a box; the mouse wheel steps it), the bank count as last
-- seen, and a remove button.
local Theme = addon.Theme

local StorageEditor = {
    ROW_HEIGHT = 44,
    ROW_GAP = 6,
    MESSAGE_SECONDS = 4,
    HIGHLIGHT_SECONDS = 2,
    TITLE = "Manage storage",
    PLACEHOLDER = "Drag an item here, or type an item ID or name and press Enter",
    HINT = "Items to keep in this character's bank · EDC sends only the surplus on",
    EMPTY = "Nothing yet. Add the items you want to keep in your bank.",
    ALREADY = "Already on the storage list.",
    NO_BANK = "Bank not seen",
    TYPED_MESSAGES = {
        ["unknown id"] = "No item has that ID.",
        ["unknown name"] = "No item by that name that the game has seen yet. Try its item ID.",
    },
}
addon.StorageEditor = StorageEditor

local View = {}
View.__index = View

-- options: environment, state (CarryState), itemInfo (ItemInfo),
-- characterName (function -> the character's name).
function StorageEditor.Create(options)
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

function View:After(seconds, fn)
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(seconds, fn)
    end
end

function View:Message(text)
    if self.message == nil then
        return
    end
    self.message:SetText(text or "")
    self.messageSerial = (self.messageSerial or 0) + 1
    local serial = self.messageSerial
    if text ~= nil and text ~= "" then
        self:After(StorageEditor.MESSAGE_SECONDS, function()
            if self.messageSerial == serial then
                self.message:SetText("")
            end
        end)
    end
end

-- Picks out a row for a moment (a refused duplicate).
function View:Highlight(itemID)
    self.highlighted = itemID
    self:Refresh()
    self:After(StorageEditor.HIGHLIGHT_SECONDS, function()
        if self.highlighted == itemID then
            self.highlighted = nil
            self:Refresh()
        end
    end)
end

function View:CursorItem()
    local getInfo = self.environment.GetCursorInfo
    if type(getInfo) ~= "function" then
        return nil
    end
    local ok, kind, itemID = pcall(getInfo)
    if ok and kind == "item" and type(itemID) == "number" then
        return itemID
    end
    return nil
end

function View:ReleaseCursor()
    if type(self.environment.ClearCursor) == "function" then
        pcall(self.environment.ClearCursor)
    end
end

-- Adds itemID with the default keep amount; a duplicate is refused and its
-- row picked out. Returns whether it was added.
function View:AddItem(itemID)
    local ok, reason = self.state:AddStorage(itemID)
    if ok then
        self:Message("")
        return true
    end
    if reason == "duplicate" then
        self:Message(StorageEditor.ALREADY)
        self:Highlight(itemID)
    end
    return false
end

-- What was typed into the add box: an item ID or an item's exact name.
function View:AddTyped(text)
    local itemID, reason = self.itemInfo:Resolve(text)
    if itemID == nil then
        if reason ~= "empty" then
            self:Message(StorageEditor.TYPED_MESSAGES[reason])
        end
        return false
    end
    return self:AddItem(itemID)
end

-- An item dropped on the add box, a row or the empty space: add it.
function View:DropAdd()
    local itemID = self:CursorItem()
    if itemID == nil then
        return false
    end
    self:ReleaseCursor()
    self:AddItem(itemID)
    return true
end

function View:AcceptDrops(frame)
    frame:SetScript("OnReceiveDrag", function()
        self:DropAdd()
    end)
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
    box:SetMaxLetters(80)
    Theme.Font(box, "regular", 12, "text")
    local label = Theme.Text(holder, StorageEditor.PLACEHOLDER, "regular", 12, "label")
    label:SetPoint("LEFT", box, "LEFT", 0, 0)
    local function showPlaceholder()
        local text = box:GetText()
        if (text == nil or text == "") and not box:HasFocus() then
            label:Show()
        else
            label:Hide()
        end
    end
    box:SetScript("OnEditFocusGained", showPlaceholder)
    box:SetScript("OnEditFocusLost", showPlaceholder)
    box:SetScript("OnTextChanged", showPlaceholder)
    box:SetScript("OnEnterPressed", function()
        if self:AddTyped(box:GetText()) then
            box:SetText("")
        end
    end)
    box:SetScript("OnEscapePressed", function()
        box:SetText("")
        box:ClearFocus()
    end)
    holder:EnableMouse(true)
    holder:SetScript("OnMouseDown", function()
        if self:CursorItem() == nil then
            box:SetFocus()
        end
    end)
    holder:SetScript("OnMouseUp", function()
        self:DropAdd()
    end)
    box:SetScript("OnMouseUp", function()
        self:DropAdd()
    end)
    self:AcceptDrops(holder)
    self:AcceptDrops(box)
    self.addHolder, self.addBox, self.placeholder = holder, box, label

    self.message = Theme.Text(page, "", "regular", 11, "label")
    self.message:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 2, -6)
end

function View:Build(parent)
    local page = self:CreateFrame("Frame", parent)
    page:SetAllPoints(parent)
    self.page = page

    self.heading = Theme.Text(page, StorageEditor.TITLE, "semibold", 17, "text")
    self.heading:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -18)
    self.subheading = Theme.Text(page, "", "regular", 12, "label")
    self.subheading:SetPoint("BOTTOMLEFT", self.heading, "BOTTOMRIGHT", 10, 1)

    self:BuildAddBox(page)

    self.hint = Theme.Text(page, StorageEditor.HINT, "regular", 11, "label")
    self.hint:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 20, 14)

    local scroll = self:CreateFrame("ScrollFrame", page)
    scroll:SetPoint("TOPLEFT", self.addHolder, "BOTTOMLEFT", 0, -28)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -20, 36)
    local list = self:CreateFrame("Frame", scroll)
    list:SetSize(660, 1)
    scroll:SetScrollChild(list)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local height = type(scroll.GetHeight) == "function" and scroll:GetHeight() or 0
        local range = math.max(0, (list.contentHeight or 0) - (height or 0))
        local offset = math.max(0, math.min(range,
            (scroll.offset or 0) - delta * (StorageEditor.ROW_HEIGHT + StorageEditor.ROW_GAP)))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
        Theme.MarkScroll(scroll, self.environment)
    end)
    self.scroll, self.list = scroll, list
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseUp", function()
        self:DropAdd()
    end)
    self:AcceptDrops(scroll)

    self.empty = Theme.Text(list, StorageEditor.EMPTY, "regular", 12, "muted")
    self.empty:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
    self:Refresh()
    return page
end

-- Saves what's in a keep box, or puts the saved amount back. The amount
-- goes to the item the box was focused for (row.editing): the rows may
-- re-sort while it is typed.
function View:CommitKeep(row)
    local itemID = row.editing or row.itemID
    row.editing = nil
    -- Unsaved wheel steps first; nothing more to save if the box still shows them.
    local typed = row.keepBox:GetText()
    if Theme.SettleSave(row.keepBox, itemID, typed) and itemID ~= nil
        and tostring(self.state:Storage()[itemID]) == typed then
        return
    end
    if itemID == nil or self.state:Storage()[itemID] == nil then
        return
    end
    local keep = self.state:SetStorageKeep(itemID, typed)
    if keep == nil and itemID == row.itemID then
        row.keepBox:SetText(tostring(self.state:Storage()[itemID]))
    end
    if itemID ~= row.itemID and row.itemID ~= nil and self.state:Storage()[row.itemID] ~= nil then
        row.keepBox:SetText(tostring(self.state:Storage()[row.itemID]))
    end
end

-- The mouse wheel steps the keep amount: the box shows it at once, and it
-- is saved once the wheel rests (Theme.DeferSave). In a focused box, a
-- typed amount is saved first and the box shows the stepped one, so leaving
-- the box doesn't save the old text over the step.
function View:StepKeep(row, delta)
    local focused = row.keepBox:HasFocus()
    if focused then
        self:CommitKeep(row)
    end
    local itemID = row.itemID
    local current = itemID ~= nil and (Theme.PendingValue(row.keepBox, itemID) or self.state:Storage()[itemID]) or nil
    if current ~= nil then
        local keep = math.max(1, math.min(addon.StorageList.MAX_KEEP, current + (delta > 0 and 1 or -1)))
        row.keepBox:SetText(tostring(keep))
        Theme.DeferSave(row.keepBox, self.environment, itemID, keep, function()
            self.state:SetStorageKeep(itemID, keep)
        end)
    end
    if focused then
        row.editing = row.itemID
    end
end

function View:Remove(itemID)
    self.state:RemoveStorage(itemID)
end

function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Frame", self.list)
    row:SetHeight(StorageEditor.ROW_HEIGHT)
    Theme.Fill(row, "surface")
    row:EnableMouse(true)
    row:SetScript("OnMouseUp", function()
        self:DropAdd()
    end)
    self:AcceptDrops(row)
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
    self:AcceptDrops(iconButton)
    row.iconButton = iconButton

    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("LEFT", iconButton, "RIGHT", 10, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.name:SetWidth(300)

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
            self:Remove(row.itemID)
        end
    end)

    row.bank = Theme.Text(row, "", "regular", 12, "label")
    row.bank:SetPoint("RIGHT", row.removeButton, "LEFT", -14, 0)
    row.bank:SetJustifyH("RIGHT")

    local keepBox = self:CreateFrame("EditBox", row)
    keepBox:SetSize(52, 28)
    keepBox:SetPoint("RIGHT", row.bank, "LEFT", -150, 0)
    keepBox:SetAutoFocus(false)
    keepBox:SetNumeric(true)
    keepBox:SetMaxLetters(4)
    keepBox:SetJustifyH("CENTER")
    Theme.Font(keepBox, "regular", 12, "text")
    Theme.Fill(keepBox, "input")
    Theme.Border(keepBox, "inputEdge")
    keepBox:SetScript("OnEnterPressed", function()
        keepBox:ClearFocus()
    end)
    Theme.AmountWheel(keepBox, self.scroll, self.environment, function(delta)
        self:StepKeep(row, delta)
    end)
    keepBox:SetScript("OnEditFocusGained", function()
        row.editing = row.itemID
    end)
    keepBox:SetScript("OnEditFocusLost", function()
        self:CommitKeep(row)
    end)
    keepBox:SetScript("OnEscapePressed", function()
        row.editing = nil
        if row.itemID ~= nil and self.state:Storage()[row.itemID] ~= nil then
            keepBox:SetText(tostring(self.state:Storage()[row.itemID]))
        end
        keepBox:ClearFocus()
    end)
    row.keepBox = keepBox
    row.keepLabel = Theme.Text(row, "keep", "regular", 11, "label")
    row.keepLabel:SetPoint("RIGHT", keepBox, "LEFT", -6, 0)

    self.rows[index] = row
    return row
end

function View:FillRow(row, entry)
    local itemName, icon = "", nil
    if self.itemInfo ~= nil then
        itemName, icon = self.itemInfo:Get(entry.itemID)
    end
    row.itemID = entry.itemID
    row.icon:SetTexture(icon)
    row.name:SetText(itemName)
    if not row.keepBox:HasFocus() then
        row.keepBox:SetText(tostring(Theme.PendingValue(row.keepBox, entry.itemID) or entry.keep))
    end
    local banked = self.state:BankCount(entry.itemID)
    if banked == nil then
        row.bank:SetText(StorageEditor.NO_BANK)
    else
        row.bank:SetText("In bank: " .. banked)
    end
    local side
    for side = 1, #row.edges do
        row.edges[side]:SetVertexColor(Theme.Color(self.highlighted == entry.itemID and "highlight" or "divider"))
    end
end

function View:Refresh()
    if self.page == nil then
        return
    end
    local name = self.characterName()
    self.subheading:SetText(name ~= nil and name or "")
    local entries = self.state:StorageEntries()
    if #entries == 0 then
        self.empty:Show()
    else
        self.empty:Hide()
    end
    local y = 0
    local index
    for index = 1, #entries do
        local row = self:Row(index)
        self:FillRow(row, entries[index])
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", self.list, "RIGHT", 0, 0)
        row:Show()
        y = y + StorageEditor.ROW_HEIGHT + StorageEditor.ROW_GAP
    end
    for index = #entries + 1, #self.rows do
        self.rows[index].itemID = nil
        self.rows[index]:Hide()
    end
    self.list.contentHeight = y
    self.list:SetHeight(math.max(1, y))
    local height = type(self.scroll.GetHeight) == "function" and self.scroll:GetHeight() or nil
    Theme.ClampScroll(self.scroll, y, tonumber(height) or 0)
end

-- Called when the window opens the page afresh.
function View:Reset()
    self:Message("")
    self.highlighted = nil
    if self.scroll ~= nil then
        self.scroll.offset = 0
        self.scroll:SetVerticalScroll(0)
        self:Refresh()
    end
end

-- Opens the page on itemID for the Kit check's "Set storage amount": adds
-- it when it isn't stored yet, scrolls its row into view, and focuses its
-- keep box. Returns whether the item is on the list afterwards.
function View:Reveal(itemID)
    if self.state:Storage()[itemID] == nil and not self:AddItem(itemID) then
        return false
    end
    if self.page == nil then
        return true
    end
    self:Refresh()
    local entries = self.state:StorageEntries()
    local index
    for index = 1, #entries do
        if entries[index].itemID == itemID then
            local top = (index - 1) * (StorageEditor.ROW_HEIGHT + StorageEditor.ROW_GAP)
            local height = type(self.scroll.GetHeight) == "function" and tonumber(self.scroll:GetHeight()) or 0
            local offset = self.scroll.offset or 0
            if top < offset then
                offset = top
            elseif height > 0 and top + StorageEditor.ROW_HEIGHT > offset + height then
                offset = top + StorageEditor.ROW_HEIGHT - height
            end
            offset = math.max(0, math.min(offset, math.max(0, (self.list.contentHeight or 0) - height)))
            self.scroll.offset = offset
            self.scroll:SetVerticalScroll(offset)
            self.rows[index].keepBox:SetFocus()
            return true
        end
    end
    return true
end
