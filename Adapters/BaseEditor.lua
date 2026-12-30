local _, addon = ...

-- The Base loadout page of the expanded view, drawn as in the canvas: the
-- add box, then the Carry and Limit rows (icon, name, count box, remove).
--
-- On the Base kit page (no `target`), a switch at the top picks between two
-- lists: Universal, shared by every character, and the character's own.
--
-- The same editor serves a modifier list (My lists): it edits whatever
-- list `target` gives, and names it in its heading and messages.
--
-- Items are added by dragging, or by typing an item ID (or an item's exact
-- name, when the game has seen it) into the add box and pressing Enter.
-- Shift-click isn't used: in the bags it splits stacks. Dragging an item
-- onto the add box or the list's empty space adds it; onto a row, a small
-- popup asks whether to add it as a new row or replace that row's item
-- (an item already on the list flashes its row instead). Either way the
-- item goes back to the bag (ClearCursor). Remove, replace and clear show a short
-- notice with Undo.
local Theme = addon.Theme

local BaseEditor = {
    ROW_HEIGHT = 44,
    ROW_GAP = 6,
    HIGHLIGHT_SECONDS = 2,
    MESSAGE_SECONDS = 4,
    NOTICE_SECONDS = 6,
    PLACEHOLDER = "Drag an item here, or type an item ID or name and press Enter",
    HINT = "Drop an item on a row to replace it · right-click for more",
    ALREADY = "Already on this list.",
    SECTION_HEADING = 22,
    -- The widest a row's name gets (the row is 660; the count, remove and
    -- tag need the rest).
    NAME_WIDTH = 430,
    MENU_WIDTH = 190,
    IGNORED_ALPHA = 0.45,
    SECTION_GAP = 18,
    EMPTY = "Nothing yet. Add the things you always want to carry.",
    UNIVERSAL_EMPTY = "Nothing yet. Add what every character always carries, or never should.",
    TAB_WIDTH = 110,
    HELP = "What you always carry, whichever Mission profile is picked.\n\n"
        .. "Universal: shared by every character on your account.\n\n"
        .. "The tab with your character's name: this character only.",
}
addon.BaseEditor = BaseEditor

local View = {}
View.__index = View

-- options: environment, state (CarryState), itemInfo (ItemInfo),
-- characterName (function -> the character's name). For a modifier list:
--   target     function -> the EditableList to edit (default: the Base
--              kit, with its Universal | character switch)
--   title      function -> the heading (default "Base loadout")
--   subtitle   function -> the text beside it (the Base loadout has none:
--              its ? explains it)
--   label      function -> how messages name the list (default "your Base
--              loadout")
--   clearLabel the ⋯ menu's clear action (default "Clear base list…")
--   emptyText  what an empty list says
--   onBack     when given, a ‹ button before the heading calls it
--   banner     function -> lead, note: a line under the heading, the lead
--              in gold and the note in gray (a shared list), or nil for none
--   bannerLink { label, onClick }: a text link after the banner
--   subtitleMenu function -> { label, action, checked } for a small pencil
--              after the subtitle (a list's category), or nil for none
--   moreActions function -> more { label, action } for the ⋯ menu, after
--              the clear action (a list's Delete)
--   listId     function -> the list's library id, for "Ignore on this
--              character" (the Base kit's Universal tab has its own)
function BaseEditor.Create(options)
    local view = setmetatable({
        environment = options.environment,
        state = options.state,
        itemInfo = options.itemInfo,
        characterName = options.characterName or function()
            return ""
        end,
        target = options.target,
        title = options.title or function()
            return "Base loadout"
        end,
        subtitle = options.subtitle,
        label = options.label,
        clearLabel = options.clearLabel,
        emptyText = options.emptyText,
        -- The Base kit's tab: "universal" or "character".
        tab = "character",
        onBack = options.onBack,
        banner = options.banner,
        bannerLink = options.bannerLink,
        moreActions = options.moreActions,
        onSetStorage = options.onSetStorage,
        subtitleMenu = options.subtitleMenu,
        listId = options.listId,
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

-- Whether this is the Base kit page's Universal tab.
function View:OnUniversal()
    return self.target == nil and self.tab == "universal"
end

-- The list being edited (an EditableList) and its entries.
function View:Target()
    if self.target ~= nil then
        return self.target()
    end
    if self.tab == "universal" then
        return self.state:UniversalList()
    end
    return self.state:BaseList()
end

-- The ⋯ menu's clear action and the empty list's text.
function View:ClearLabel()
    if self.clearLabel ~= nil then
        return self.clearLabel
    end
    return self:OnUniversal() and "Clear Universal list…" or "Clear base list…"
end

function View:EmptyText()
    if self.emptyText ~= nil then
        return self.emptyText
    end
    return self:OnUniversal() and BaseEditor.UNIVERSAL_EMPTY or BaseEditor.EMPTY
end

-- Switches the Base kit page to tab `tab` ("universal" or "character").
function View:SelectTab(tab)
    if self.target ~= nil or self.tab == tab then
        return
    end
    self:Retarget()
    self.tab = tab
    self:Refresh()
end

-- Universal | <Character>: a segmented switch at the top of the Base kit
-- page. The chosen side is filled dark red; the other is plain text.
function View:BuildTabs(page)
    local switch = self:CreateFrame("Frame", page)
    switch:SetSize(BaseEditor.TAB_WIDTH * 2 + 4, 28)
    switch:SetPoint("RIGHT", self.moreButton, "LEFT", -8, 0)
    Theme.Fill(switch, "raised")
    Theme.Border(switch, "border")
    switch.buttons = {}
    local keys = { "universal", "character" }
    local index
    for index = 1, #keys do
        local key = keys[index]
        local button = self:CreateFrame("Button", switch)
        button:SetSize(BaseEditor.TAB_WIDTH, 24)
        button:SetPoint("LEFT", switch, "LEFT", 2 + (index - 1) * BaseEditor.TAB_WIDTH, 0)
        button.fill = Theme.Fill(button, "primary")
        button.label = Theme.Text(button, "", "semibold", 12, "label")
        button.label:SetPoint("LEFT", button, "LEFT", 8, 0)
        button.label:SetPoint("RIGHT", button, "RIGHT", -8, 0)
        button.label:SetWordWrap(false)
        button.key = key
        button:SetScript("OnClick", function()
            self:SelectTab(key)
        end)
        switch.buttons[key] = button
    end
    self.tabs = switch
end

function View:RefreshTabs()
    if self.tabs == nil then
        return
    end
    local name = self.characterName()
    self.tabs.buttons.universal.label:SetText("Universal")
    self.tabs.buttons.character.label:SetText(name ~= nil and name ~= "" and name or "Character")
    local key, button
    for key, button in pairs(self.tabs.buttons) do
        if key == self.tab then
            button.fill:Show()
            button.label:SetTextColor(Theme.Color("onPrimary"))
        else
            button.fill:Hide()
            button.label:SetTextColor(Theme.Color("label"))
        end
    end
end

function View:Entries()
    return self:Target().entries
end

-- Call before `target` starts giving another list: a count being typed is
-- saved to the list it belongs to, and the old list's notice, message and
-- scroll position go.
function View:Retarget()
    local index
    for index = 1, #self.rows do
        local box = self.rows[index].countBox
        Theme.FlushSave(box)
        if box:HasFocus() then
            box:ClearFocus()
        end
    end
    self:CloseMenu()
    self:CloseDropPopup()
    self:HideNotice()
    self:Message("")
    self.highlighted = nil
    if self.confirm ~= nil then
        self.confirm:Hide()
    end
    if self.scroll ~= nil then
        self.scroll.offset = 0
        self.scroll:SetVerticalScroll(0)
    end
end

-- "your Base loadout", or a modifier list's name; "Your Base loadout" with
-- `capital`.
function View:Label(capital)
    local label
    if self.label ~= nil then
        label = self.label() or ""
    else
        label = self:OnUniversal() and "the Universal list" or "your Base loadout"
    end
    if capital then
        return string.upper(string.sub(label, 1, 1)) .. string.sub(label, 2)
    end
    return label
end

-- Runs fn after `seconds`, where the client has C_Timer.
function View:After(seconds, fn)
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(seconds, fn)
    end
end

-- Adds itemID as a Carry row of 1; a duplicate is refused and its row
-- picked out. Returns whether it was added.
function View:AddItem(itemID)
    local ok, reason = self:Target():Add(itemID)
    if ok then
        self:Message("")
        return true
    end
    if reason == "duplicate" then
        self:Message("Already on " .. self:Label() .. ".")
        self:Highlight(itemID)
    end
    return false
end

BaseEditor.TYPED_MESSAGES = {
    ["unknown id"] = "No item has that ID.",
    ["unknown name"] = "No item by that name that the game has seen yet. Try its item ID.",
}

-- What was typed into the add box: an item ID or an item's exact name.
-- Returns whether an item was added.
function View:AddTyped(text)
    local itemID, reason = self.itemInfo:Resolve(text)
    if itemID == nil then
        if reason ~= "empty" then
            self:Message(BaseEditor.TYPED_MESSAGES[reason])
        end
        return false
    end
    return self:AddItem(itemID)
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
    local label = Theme.Text(holder, BaseEditor.PLACEHOLDER, "regular", 12, "label")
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
    -- A picked-up item clicked onto the box adds too.
    holder:SetScript("OnMouseUp", function()
        self:DropAdd()
    end)
    box:SetScript("OnMouseUp", function()
        self:DropAdd()
    end)
    self:AcceptDrops(holder, function()
        self:DropAdd()
    end)
    self:AcceptDrops(box, function()
        self:DropAdd()
    end)
    self.addHolder, self.addBox, self.placeholder = holder, box, label

    self.message = Theme.Text(page, "", "regular", 11, "label")
    self.message:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 2, -6)
end

function View:Build(parent)
    local page = self:CreateFrame("Frame", parent)
    page:SetAllPoints(parent)
    self.page = page

    self.heading = Theme.Text(page, "", "semibold", 17, "text")
    if self.onBack ~= nil then
        -- ‹ back: the right chevron, mirrored.
        local back = self:CreateFrame("Button", page)
        back:SetSize(24, 24)
        back:SetPoint("TOPLEFT", page, "TOPLEFT", 14, -14)
        local arrow = Theme.Texture(back, "ARTWORK", Theme.TEXTURES.chevronRight, "label")
        arrow:SetSize(14, 14)
        arrow:SetPoint("CENTER", back, "CENTER", 0, 0)
        arrow:SetTexCoord(1, 0, 0, 1)
        back:SetScript("OnEnter", function()
            arrow:SetVertexColor(Theme.Color("text"))
        end)
        back:SetScript("OnLeave", function()
            arrow:SetVertexColor(Theme.Color("label"))
        end)
        back:SetScript("OnClick", function()
            self.onBack()
        end)
        self.backButton = back
        self.heading:SetPoint("LEFT", back, "RIGHT", 4, 0)
    else
        self.heading:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -18)
    end
    self.subheading = Theme.Text(page, "", "regular", 12, "label")
    self.subheading:SetPoint("BOTTOMLEFT", self.heading, "BOTTOMRIGHT", 10, 1)
    if self.target == nil then
        -- The Base loadout page: a ? explains its two tabs.
        self.help = Theme.HelpButton(self:CreateFrame("Button", page), self.environment, "Base loadout",
            BaseEditor.HELP)
        self.help:SetPoint("LEFT", self.heading, "RIGHT", 6, 0)
    end
    if self.subtitleMenu ~= nil then
        -- A small pencil after the subtitle opens its menu.
        local pencil = self:CreateFrame("Button", page)
        pencil:SetSize(18, 18)
        pencil:SetPoint("LEFT", self.subheading, "RIGHT", 4, 0)
        pencil.icon = Theme.Texture(pencil, "ARTWORK", Theme.TEXTURES.pencil, "faint")
        pencil.icon:SetSize(11, 11)
        pencil.icon:SetPoint("CENTER", pencil, "CENTER", 0, 0)
        pencil:SetScript("OnEnter", function()
            pencil.icon:SetVertexColor(Theme.Color("text"))
        end)
        pencil:SetScript("OnLeave", function()
            pencil.icon:SetVertexColor(Theme.Color("faint"))
        end)
        pencil:SetScript("OnClick", function()
            local actions = self.subtitleMenu()
            if actions ~= nil and #actions > 0 then
                self:ShowMenu(actions, pencil)
            end
        end)
        self.subtitleButton = pencil
    end
    self.bannerText = Theme.Text(page, "", "semibold", 11, "badgeText")
    self.bannerText:SetPoint("TOPLEFT", self.heading, "BOTTOMLEFT", 0, -5)
    self.bannerText:SetWordWrap(false)
    self.bannerText:Hide()
    self.bannerNote = Theme.Text(page, "", "regular", 11, "label")
    self.bannerNote:SetPoint("LEFT", self.bannerText, "RIGHT", 4, 0)
    self.bannerNote:SetWordWrap(false)
    self.bannerNote:Hide()
    if self.bannerLink ~= nil then
        self:BuildBannerLink(page)
    end

    local more = self:CreateFrame("Button", page)
    more:SetSize(28, 28)
    more:SetPoint("TOPRIGHT", page, "TOPRIGHT", -16, -12)
    local dots = Theme.Texture(more, "ARTWORK", Theme.TEXTURES.more, "label")
    dots:SetSize(16, 16)
    dots:SetPoint("CENTER", more, "CENTER", 0, 0)
    more:SetScript("OnEnter", function()
        dots:SetVertexColor(Theme.Color("text"))
    end)
    more:SetScript("OnLeave", function()
        dots:SetVertexColor(Theme.Color("label"))
    end)
    more:SetScript("OnClick", function()
        self:OpenListMenu()
    end)
    self.moreButton = more
    if self.target == nil then
        self:BuildTabs(page)
    end

    self:BuildAddBox(page)

    -- One line at the bottom: what right-click offers.
    self.hint = Theme.Text(page, BaseEditor.HINT, "regular", 11, "label")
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
        local offset = math.max(0, math.min(range, (scroll.offset or 0) - delta * (BaseEditor.ROW_HEIGHT + BaseEditor.ROW_GAP)))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
        Theme.MarkScroll(scroll, self.environment)
    end)
    self.scroll, self.list = scroll, list
    -- The list's empty space takes drops too.
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseUp", function()
        self:DropAdd()
    end)
    self:AcceptDrops(scroll, function()
        self:DropAdd()
    end)

    -- The Carry and Limit section headings live in the list, above their
    -- rows.
    self.carryHeading = Theme.Text(list, "", "semibold", 12, "label")
    self.carryHint = Theme.Text(list, "bring exactly this many", "regular", 11, "label")
    self.carryHint:SetPoint("LEFT", self.carryHeading, "RIGHT", 8, 0)
    self.limitHeading = Theme.Text(list, "", "semibold", 12, "label")
    self.limitHint = Theme.Text(list, "carry at most this many", "regular", 11, "label")
    self.limitHint:SetPoint("LEFT", self.limitHeading, "RIGHT", 8, 0)
    self.empty = Theme.Text(list, "", "regular", 12, "muted")

    self:BuildNotice(page)
    self:BuildConfirm(page)
    self:Refresh()
    return page
end

-- Saves what's in a count box, or puts the saved count back.
function View:CommitCount(row)
    -- Unsaved wheel steps first; nothing more to save if the box still shows them.
    local typed = row.countBox:GetText()
    local flushed = Theme.SettleSave(row.countBox, row.itemID, typed)
    -- A row removed while its box had focus has nothing to save.
    local index = row.itemID ~= nil and addon.ListEditing.Find(self:Entries(), row.itemID) or nil
    if index == nil or (flushed and tostring(self:Entries()[index].count) == typed) then
        return
    end
    local ok = self:Target():SetCount(row.itemID, typed)
    if not ok then
        local index = addon.ListEditing.Find(self:Entries(), row.itemID)
        if index ~= nil then
            row.countBox:SetText(tostring(self:Entries()[index].count))
        end
        self:Message("Counts are whole numbers from 0 to 9999.")
    end
end

-- One mouse-wheel notch on a row's count box. Starts from what's typed
-- there when it's a valid count, else from the saved count. The box shows
-- the new count at once; it is saved once the wheel rests (Theme.DeferSave).
function View:StepCount(row, delta)
    local itemID = row.itemID
    local index = itemID and addon.ListEditing.Find(self:Entries(), itemID)
    if index == nil then
        return
    end
    local current = addon.ListEditing.ParseCount(row.countBox:GetText()) or self:Entries()[index].count
    local count = addon.ListEditing.StepCount(current, delta, self:Entries()[index].mode)
    row.countBox:SetText(tostring(count))
    local target = self:Target()
    if count ~= self:Entries()[index].count then
        Theme.DeferSave(row.countBox, self.environment, itemID, count, function()
            local at = addon.ListEditing.Find(target.entries, itemID)
            if at ~= nil and target.entries[at].count ~= count then
                target:SetCount(itemID, count)
            end
        end)
    elseif Theme.PendingValue(row.countBox, itemID) ~= nil then
        -- Stepped back to the saved count: nothing left to save.
        row.countBox.pendingSave = nil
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
    Theme.Fill(row, "surface")
    row:EnableMouse(true)
    row:SetScript("OnMouseUp", function(_, mouseButton)
        if mouseButton == "RightButton" then
            self:OpenMenu(row)
        else
            self:DropOn(row)
        end
    end)
    self:AcceptDrops(row, function()
        self:DropOn(row)
    end)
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
    iconButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    iconButton:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            self:OpenMenu(row)
        else
            self:DropOn(row)
        end
    end)
    self:AcceptDrops(iconButton, function()
        self:DropOn(row)
    end)
    row.iconButton = iconButton

    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("LEFT", iconButton, "RIGHT", 10, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    -- A dim tag after the name when this character's source or disposition
    -- for the item is off the defaults ("Source: Craft on Thrall · ...").
    row.routes = Theme.Text(row, "", "regular", 11, "label")
    row.routes:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.routes:SetJustifyH("LEFT")
    row.routes:SetWordWrap(false)
    row.routes:Hide()

    -- A small tag after the name: "Never" for a Limit of 0.
    local tag = self:CreateFrame("Frame", row)
    tag:SetHeight(18)
    tag:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    Theme.Fill(tag, "raised")
    Theme.Border(tag, "border")
    tag.label = Theme.Text(tag, "", "semibold", 10, "soft")
    tag.label:SetPoint("CENTER", tag, "CENTER", 0, 0)
    tag:Hide()
    row.tag = tag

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

    -- Left of the bin: move the row to the other section. A Carry row shows
    -- the circle with a slash (Move to Limit), a Limit row the circle with
    -- a plus (Move to Carry).
    local modeButton = self:CreateFrame("Button", row)
    modeButton:SetSize(28, 28)
    modeButton:SetPoint("RIGHT", row.removeButton, "LEFT", -2, 0)
    modeButton.icon = Theme.Texture(modeButton, "ARTWORK", Theme.TEXTURES.limit, "label")
    modeButton.icon:SetSize(14, 14)
    modeButton.icon:SetPoint("CENTER", modeButton, "CENTER", 0, 0)
    modeButton:SetScript("OnEnter", function()
        modeButton.icon:SetVertexColor(Theme.Color("text"))
        local tooltip = self.environment.GameTooltip
        if type(tooltip) == "table" and modeButton.tooltip ~= nil then
            pcall(tooltip.SetOwner, tooltip, modeButton, "ANCHOR_TOP")
            pcall(tooltip.SetText, tooltip, modeButton.tooltip)
            pcall(tooltip.Show, tooltip)
        end
    end)
    modeButton:SetScript("OnLeave", function()
        modeButton.icon:SetVertexColor(Theme.Color("label"))
        local tooltip = self.environment.GameTooltip
        if type(tooltip) == "table" and type(tooltip.Hide) == "function" then
            pcall(tooltip.Hide, tooltip)
        end
    end)
    modeButton:SetScript("OnClick", function()
        if row.itemID ~= nil then
            self:SetMode(row.itemID, row.mode == "limit" and "carry" or "limit")
        end
    end)
    row.modeButton = modeButton

    local countBox = self:CreateFrame("EditBox", row)
    countBox:SetSize(52, 28)
    countBox:SetPoint("RIGHT", modeButton, "LEFT", -12, 0)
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
    -- The mouse wheel steps the count (down stops at 1 on Carry rows, 0 on
    -- Limit rows) and saves it.
    Theme.AmountWheel(countBox, self.scroll, self.environment, function(delta)
        self:StepCount(row, delta)
    end)
    countBox:SetScript("OnEditFocusLost", function()
        self:CommitCount(row)
    end)
    countBox:SetScript("OnEscapePressed", function()
        local index = addon.ListEditing.Find(self:Entries(), row.itemID)
        if index ~= nil then
            countBox:SetText(tostring(self:Entries()[index].count))
        end
        countBox:ClearFocus()
    end)
    row.countBox = countBox
    -- "N+": the count has no maximum.
    row.plus = Theme.Text(row, "+", "semibold", 13, "soft")
    row.plus:SetPoint("LEFT", countBox, "RIGHT", 3, 0)
    row.plus:Hide()

    self.rows[index] = row
    return row
end

-- Lays out one section's rows from y. Returns the next y and row index.
function View:Section(heading, hint, title, entries, y, rowIndex)
    local list = self.list
    if #entries == 0 then
        heading:Hide()
        hint:Hide()
        return y, rowIndex
    end
    if y > 0 then
        y = y + BaseEditor.SECTION_GAP
    end
    heading:SetText(title .. " · " .. #entries)
    heading:ClearAllPoints()
    heading:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
    heading:Show()
    hint:Show()
    y = y + BaseEditor.SECTION_HEADING
    local index
    for index = 1, #entries do
        local entry = entries[index]
        local row = self:Row(rowIndex)
        local itemName, icon = self.itemInfo:Get(entry.itemID)
        row.itemID = entry.itemID
        row.mode = entry.mode
        row.icon:SetTexture(icon)
        if entry.mode == "limit" then
            row.modeButton.icon:SetTexture(Theme.TEXTURES.carry)
            row.modeButton.tooltip = "Move to Carry"
        else
            row.modeButton.icon:SetTexture(Theme.TEXTURES.limit)
            row.modeButton.tooltip = "Move to Limit (Never)"
        end
        row.name:SetText(itemName)
        -- Source and action, dim, after the name; the pill tag follows them.
        local routeTag, forgotten = addon.RowRoutes.Tag(self.state:Routes(entry.itemID))
        local routeWidth = 0
        row.tag:ClearAllPoints()
        if routeTag ~= nil then
            row.routes:SetText(routeTag)
            row.routes:SetTextColor(Theme.Color(forgotten and "faint" or "label"))
            row.routes:Show()
            -- "Source: … · Disposition: …" can run long: it stops short of
            -- the name's minimum room, cut off.
            local measured = row.routes:GetStringWidth()
            measured = math.min(type(measured) == "number" and measured or 0, BaseEditor.NAME_WIDTH - 120)
            row.routes:SetWidth(measured + 2)
            routeWidth = measured + 8
            row.tag:SetPoint("LEFT", row.routes, "RIGHT", 8, 0)
        else
            row.routes:SetText("")
            row.routes:Hide()
            row.tag:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
        end
        -- The name is as wide as its text, so the tags sit right after it,
        -- but never run under the count box.
        local nameLimit = math.max(120, BaseEditor.NAME_WIDTH - routeWidth)
        local width = row.name:GetStringWidth()
        row.name:SetWidth(math.min(type(width) == "number" and width + 2 or nameLimit, nameLimit))
        -- Never overwrite what the player is typing.
        if not row.countBox:HasFocus() then
            row.countBox:SetText(tostring(Theme.PendingValue(row.countBox, entry.itemID) or entry.count))
        end
        row.allowExtras = entry.mode ~= "limit" and entry.allowExtras == true
        if row.allowExtras then
            row.plus:Show()
        else
            row.plus:Hide()
        end
        if entry.mode == "limit" and entry.count == 0 then
            row.tag.label:SetText("Never")
            row.tag:SetWidth(46)
            row.tag:Show()
        elseif row.allowExtras then
            row.tag.label:SetText("extras ok")
            row.tag:SetWidth(62)
            row.tag:Show()
        else
            row.tag.label:SetText("")
            row.tag:Hide()
        end
        -- Ignored on this character: dimmed, with "ignored" as its tag.
        row.ignored = self:IsIgnored(entry.itemID)
        if row.ignored then
            row.tag.label:SetText("ignored")
            row.tag:SetWidth(54)
            row.tag:Show()
            row:SetAlpha(BaseEditor.IGNORED_ALPHA)
        else
            row:SetAlpha(1)
        end
        local edge = entry.itemID == self.highlighted and "highlight" or "divider"
        local side
        for side = 1, #row.edges do
            row.edges[side]:SetVertexColor(Theme.Color(edge))
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", list, "RIGHT", 0, 0)
        row:Show()
        y = y + BaseEditor.ROW_HEIGHT + BaseEditor.ROW_GAP
        rowIndex = rowIndex + 1
    end
    return y, rowIndex
end

function View:Refresh()
    if self.page == nil then
        return
    end
    self.heading:SetText(self.title() or "")
    local banner, note
    if self.banner ~= nil then
        banner, note = self.banner()
    end
    if banner ~= nil and banner ~= "" then
        self.bannerText:SetText(banner)
        self.bannerText:Show()
        self.bannerNote:SetText(note or "")
        self.bannerNote:Show()
        if self.linkButton ~= nil then
            local label = self.linkButton.label
            local measured = type(label.GetStringWidth) == "function" and label:GetStringWidth() or nil
            if tonumber(measured) ~= nil and tonumber(measured) > 0 then
                self.linkButton:SetWidth(tonumber(measured))
            end
            self.linkButton:Show()
        end
    else
        self.bannerText:SetText("")
        self.bannerText:Hide()
        self.bannerNote:SetText("")
        self.bannerNote:Hide()
        if self.linkButton ~= nil then
            self.linkButton:Hide()
        end
    end
    self:RefreshTabs()
    self.empty:SetText(self:EmptyText())
    if self.subtitle ~= nil then
        self.subheading:SetText(self.subtitle() or "")
    else
        self.subheading:SetText("")
    end
    local carry, limit = {}, {}
    local index
    for index = 1, #self:Entries() do
        local entry = self:Entries()[index]
        table.insert(entry.mode == "limit" and limit or carry, entry)
    end
    if #self:Entries() == 0 then
        self.empty:ClearAllPoints()
        self.empty:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, 0)
        self.empty:Show()
    else
        self.empty:Hide()
    end
    local y, rowIndex = self:Section(self.carryHeading, self.carryHint, "CARRY", carry, 0, 1)
    y, rowIndex = self:Section(self.limitHeading, self.limitHint, "LIMIT", limit, y, rowIndex)
    for index = rowIndex, #self.rows do
        self.rows[index].itemID = nil
        self.rows[index]:Hide()
    end
    self.list.contentHeight = y
    self.list:SetHeight(math.max(1, y))
    local height = type(self.scroll.GetHeight) == "function" and self.scroll:GetHeight() or nil
    Theme.ClampScroll(self.scroll, y, tonumber(height) or 0)
end

-- Menu layout shared by the list editors and Mission profiles -------------

BaseEditor.MENU_MAX_WIDTH = 340
BaseEditor.MENU_ROW = 26
BaseEditor.MENU_SEARCH_HEIGHT = 30
BaseEditor.MENU_LIST_ROWS = 10
-- Pixels a label's room loses to the menu's edges, the row's inner margins
-- and the check.
BaseEditor.MENU_LABEL_PADDING = 46
BaseEditor.SEARCH_HINT = "Search recipes"

-- One menu row: a label cut off at the right with "…" when too long (its
-- full text then shows in a tooltip), and the check.
function BaseEditor.NewMenuItem(view, parent)
    local item = view:CreateFrame("Button", parent)
    item:SetHeight(BaseEditor.MENU_ROW)
    item.fill = Theme.Fill(item, "selected")
    item.fill:Hide()
    item.check = Theme.Texture(item, "ARTWORK", Theme.TEXTURES.check, "text")
    item.check:SetSize(12, 12)
    item.check:SetPoint("RIGHT", item, "RIGHT", -8, 0)
    item.label = Theme.Text(item, "", "regular", 12, "text")
    item.label:SetPoint("LEFT", item, "LEFT", 10, 0)
    item.label:SetPoint("RIGHT", item, "RIGHT", -28, 0)
    item.label:SetJustifyH("LEFT")
    item.label:SetWordWrap(false)
    -- Hides the tooltip this row put up (the row may be rebound under the
    -- pointer to a label with no tooltip of its own).
    function item:HideOwnedTooltip()
        local tooltip = view.environment.GameTooltip
        if self.tooltipOwned and type(tooltip) == "table" and type(tooltip.Hide) == "function" then
            tooltip:Hide()
        end
        self.tooltipOwned = nil
    end
    item:SetScript("OnEnter", function()
        item.fill:Show()
        local tooltip = view.environment.GameTooltip
        if item.fullText ~= nil and type(tooltip) == "table" and type(tooltip.SetOwner) == "function" then
            tooltip:SetOwner(item, "ANCHOR_RIGHT")
            tooltip:SetText(item.fullText, 1, 1, 1)
            tooltip:Show()
            item.tooltipOwned = true
        end
    end)
    item:SetScript("OnLeave", function()
        item.fill:Hide()
        item:HideOwnedTooltip()
    end)
    item:SetScript("OnClick", function()
        -- A submenu ("Source ›") opens in the same panel, where it is.
        if item.submenu ~= nil then
            view:ShowMenu(item.submenu(), nil, true)
            return
        end
        local action = item.action
        view:CloseMenu()
        if action ~= nil then
            action()
        end
    end)
    return item
end

-- Puts one action ({ label, function, checked, submenu = }) on a menu row.
function BaseEditor.SetMenuItem(item, action)
    -- A row reused under the pointer may still own the last label's tooltip.
    if item.HideOwnedTooltip ~= nil then
        item:HideOwnedTooltip()
    end
    item.label:SetText(action[1])
    item.action = action[2]
    item.submenu = action.submenu
    item.checked = action[3] == true
    if item.checked then
        item.check:Show()
    else
        item.check:Hide()
    end
    item.fullText = nil
    item:Show()
end

-- The label's full width: the label is anchored at both ends, so where the
-- client has it, the unbounded width (GetStringWidth may report the cut-off
-- width there).
local function textWidth(fontString)
    local width
    if type(fontString.GetUnboundedStringWidth) == "function" then
        width = fontString:GetUnboundedStringWidth()
    else
        width = fontString:GetStringWidth()
    end
    return type(width) == "number" and width or 0
end

-- Marks the rows whose label is wider than `width` allows: their full text
-- shows in a tooltip.
local function markCutOff(items, count, width)
    local room = width - BaseEditor.MENU_LABEL_PADDING
    local index
    for index = 1, count do
        local item = items[index]
        item.fullText = textWidth(item.label) > room and item.label:GetText() or nil
    end
end

local function hideSearch(view)
    local search = view.menu.search
    if search ~= nil then
        search.frame:Hide()
        search.box:ClearFocus()
    end
end

-- Takes the keyboard off the search box (when the menu closes or changes).
function BaseEditor.ReleaseMenuSearch(view)
    if view.menu ~= nil and view.menu.search ~= nil then
        view.menu.search.box:ClearFocus()
    end
end

-- Builds the search box and the scrollable recipe list inside the menu.
local function buildSearch(view)
    local menu = view.menu
    local frame = view:CreateFrame("Frame", menu)
    frame:SetAllPoints(menu)
    local box = view:CreateFrame("EditBox", frame)
    box:SetHeight(24)
    box:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -6)
    box:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
    box:SetAutoFocus(false)
    box:SetMaxLetters(60)
    Theme.Font(box, "regular", 12, "text")
    Theme.Fill(box, "input")
    Theme.Border(box, "inputEdge")
    local hint = Theme.Text(box, BaseEditor.SEARCH_HINT, "regular", 12, "faint")
    hint:SetPoint("LEFT", box, "LEFT", 6, 0)
    local search = { frame = frame, box = box, hint = hint, rows = {} }
    search.scroll = Theme.Scroller(function(kind, parent)
        return view:CreateFrame(kind, parent)
    end, frame, BaseEditor.MENU_WIDTH, BaseEditor.MENU_ROW)
    search.empty = Theme.Text(search.scroll.content, "", "regular", 12, "muted")
    search.empty:SetPoint("TOPLEFT", search.scroll.content, "TOPLEFT", 10, -6)
    box:SetScript("OnTextChanged", function()
        if box:GetText() == "" then
            hint:Show()
        else
            hint:Hide()
        end
        if search.model ~= nil then
            BaseEditor.FillMenuList(view)
        end
    end)
    box:SetScript("OnEscapePressed", function()
        view:CloseMenu()
    end)
    box:SetScript("OnEnterPressed", function()
        box:ClearFocus()
    end)
    menu.search = search
    return search
end

-- The search list: the entries that match the box, in the scroll area.
function BaseEditor.FillMenuList(view)
    local menu = view.menu
    local search = menu.search
    local model = search.model
    local scroll = search.scroll
    local content = scroll.content
    local entries = addon.RouteMenus.Filter(model.entries, search.box:GetText())
    local y = 0
    local index
    for index = 1, #entries do
        local item = search.rows[index]
        if item == nil then
            item = BaseEditor.NewMenuItem(view, content)
            search.rows[index] = item
        end
        BaseEditor.SetMenuItem(item, entries[index])
        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        item:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        y = y + BaseEditor.MENU_ROW
    end
    for index = #entries + 1, #search.rows do
        search.rows[index].action = nil
        search.rows[index]:Hide()
    end
    markCutOff(search.rows, #entries, search.width)
    if #entries == 0 then
        search.empty:SetText(model.emptyText or addon.RouteMenus.NO_MATCH)
        search.empty:Show()
        y = BaseEditor.MENU_ROW
    else
        search.empty:Hide()
    end
    scroll.offset = 0
    scroll:SetVerticalScroll(0)
    local listHeight = Theme.FitScroll(scroll, y, BaseEditor.MENU_LIST_ROWS * BaseEditor.MENU_ROW)
    menu:SetHeight(search.listTop + listHeight + 4)
end

-- Lays `actions` out in the menu: it is as wide as its widest label (up to
-- MENU_MAX_WIDTH; a longer label is cut off, its full text in a tooltip).
-- A Craft submenu (actions.search) gets a search box and a scrollable list.
function BaseEditor.FillMenu(view, actions)
    local menu = view.menu
    local search = actions.search
    local count = search ~= nil and #search.top or #actions
    local shown = search ~= nil and search.top or actions
    local widest = 0
    local index
    for index = 1, count do
        local item = view:MenuItem(index)
        BaseEditor.SetMenuItem(item, shown[index])
        widest = math.max(widest, textWidth(item.label))
    end
    for index = count + 1, #menu.items do
        menu.items[index].action = nil
        menu.items[index].submenu = nil
        menu.items[index]:Hide()
    end
    if search ~= nil then
        -- Every recipe counts toward the width, so it doesn't jump while
        -- typing.
        local probe = view:MenuItem(count + 1)
        for index = 1, #search.entries do
            probe.label:SetText(search.entries[index][1])
            widest = math.max(widest, textWidth(probe.label))
        end
        probe.label:SetText("")
        probe:Hide()
    end
    local width = addon.RouteMenus.MenuWidth(widest, BaseEditor.MENU_LABEL_PADDING + 8, BaseEditor.MENU_WIDTH,
        BaseEditor.MENU_MAX_WIDTH)
    menu:SetWidth(width)
    markCutOff(menu.items, count, width)
    if search == nil then
        hideSearch(view)
        for index = 1, count do
            local item = menu.items[index]
            item:ClearAllPoints()
            item:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4 - (index - 1) * BaseEditor.MENU_ROW)
            item:SetPoint("RIGHT", menu, "RIGHT", -4, 0)
        end
        menu:SetHeight(count * BaseEditor.MENU_ROW + 8)
        return
    end
    local box = menu.search or buildSearch(view)
    box.model, box.width = search, width
    for index = 1, count do
        local item = menu.items[index]
        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -BaseEditor.MENU_SEARCH_HEIGHT - 6 - (index - 1) * BaseEditor.MENU_ROW)
        item:SetPoint("RIGHT", menu, "RIGHT", -4, 0)
        item:SetFrameLevel((menu:GetFrameLevel() or 1) + 2)
    end
    box.listTop = BaseEditor.MENU_SEARCH_HEIGHT + 6 + count * BaseEditor.MENU_ROW
    box.scroll:ClearAllPoints()
    box.scroll:SetPoint("TOPLEFT", box.frame, "TOPLEFT", 4, -box.listTop)
    box.scroll:SetPoint("RIGHT", box.frame, "RIGHT", -4, 0)
    box.scroll.content:SetWidth(width - 8)
    box.box:SetText("")
    box.hint:Show()
    box.frame:Show()
    BaseEditor.FillMenuList(view)
    box.box:SetFocus()
end

-- The right-click menu: a small panel by the cursor with the row's actions,
-- closed by choosing, clicking anywhere else, or Escape.
function View:BuildMenu()
    local environment = self.environment
    local catcher = self:CreateFrame("Button", environment.UIParent)
    catcher:SetAllPoints(environment.UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    catcher:SetScript("OnClick", function()
        self:CloseMenu()
    end)
    catcher:Hide()

    local menu = self:CreateFrame("Frame", catcher)
    menu:SetSize(BaseEditor.MENU_WIDTH, 1)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    menu:EnableKeyboard(true)
    menu:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then
            self:CloseMenu()
        end
    end)
    Theme.Fill(menu, "menu")
    Theme.Border(menu, "border")
    menu.items = {}
    self.menu, self.menuCatcher = menu, catcher
end

function View:MenuItem(index)
    local menu = self.menu
    local item = menu.items[index]
    if item == nil then
        item = BaseEditor.NewMenuItem(self, menu)
        menu.items[index] = item
    end
    return item
end

-- The list's id for ignores: Universal's or the character list's on the
-- Base kit, the library id for a modifier list.
function View:ListId()
    if self.target == nil then
        return self:OnUniversal() and addon.Ignores.UNIVERSAL or addon.Ignores.CHARACTER
    end
    return self.listId ~= nil and self.listId() or nil
end

-- Whether this character ignores `itemID` on the list being edited.
function View:IsIgnored(itemID)
    local listId = self:ListId()
    return listId ~= nil and self.state:IsIgnored(listId, itemID)
end

-- The actions for a row, in menu order: { label, action, checked }.
function View:MenuActions(row)
    local itemID = row.itemID
    local actions = {}

    if row.mode ~= "limit" then
        local allow = not row.allowExtras
        table.insert(actions, { "Allow extras", function()
            self:Target():SetAllowExtras(itemID, allow)
        end, row.allowExtras })
    end
    if row.mode == "limit" then
        table.insert(actions, { "Move to Carry", function()
            self:SetMode(itemID, "carry")
        end })
    else
        table.insert(actions, { "Move to Limit", function()
            self:SetMode(itemID, "limit")
        end })
    end
    -- Where it comes from (Carry rows) and what to do with extras.
    if row.mode ~= "limit" then
        table.insert(actions, { addon.RowRoutes.SOURCE_MENU .. " ›", nil, submenu = function()
            return self:SourceActions(itemID)
        end })
    end
    table.insert(actions, { addon.RowRoutes.DISPOSITION_MENU .. " ›", nil, submenu = function()
        return self:ActionActions(itemID)
    end })
    if self.onSetStorage ~= nil then
        table.insert(actions, { addon.KitCheck.SET_STORAGE, function()
            self.onSetStorage(itemID)
        end })
    end
    -- Any of the character's lists can skip an item for this character.
    local listId = self:ListId()
    if listId ~= nil and self.state:CanIgnore(listId) then
        if self.state:IsIgnored(listId, itemID) then
            table.insert(actions, { "Stop ignoring", function()
                self.state:Unignore(listId, itemID)
            end })
        else
            table.insert(actions, { "Ignore on this character", function()
                self.state:Ignore(listId, itemID)
            end })
        end
    end
    table.insert(actions, { "Remove", function()
        self:Remove(itemID)
    end })
    return actions
end

-- "Source ›" and "Action ›": the same choices as the Kit check's.
function View:SourceActions(itemID)
    local _, _, characters = self.state:RouteCharacters()
    return addon.RouteMenus.Source(self.state:SourceChoice(itemID), characters, function(kind, key, name)
        self.state:SetSource(itemID, kind, key, name)
    end)
end

function View:ActionActions(itemID)
    local _, _, characters = self.state:RouteCharacters()
    return addon.RouteMenus.Action(self.state:ActionChoice(itemID), characters, function(kind, key, name, recipeID)
        self.state:SetAction(itemID, kind, key, name, recipeID)
    end, self.state:CraftMenuRecipes(itemID))
end

function View:OpenMenu(row)
    if row.itemID == nil then
        return
    end
    self:ShowMenu(self:MenuActions(row), row)
end

-- ⋯ by the heading: actions on the whole list.
function View:OpenListMenu()
    local actions = {
        { self:ClearLabel(), function()
            self:ConfirmClear()
        end },
    }
    if self.moreActions ~= nil then
        local more = self.moreActions() or {}
        local index
        for index = 1, #more do
            table.insert(actions, more[index])
        end
    end
    self:ShowMenu(actions, self.moreButton)
end

-- Opens the menu with `actions` by the cursor, or under `anchor`. An
-- action with a `submenu` (function -> actions) opens those in its place;
-- `inPlace` keeps the menu where it is.
function View:ShowMenu(actions, anchor, inPlace)
    if self.menu == nil then
        self:BuildMenu()
    end
    BaseEditor.FillMenu(self, actions)
    local menu = self.menu
    if inPlace then
        menu:Show()
        return
    end
    menu:ClearAllPoints()
    local getCursor = self.environment.GetCursorPosition
    local scale = type(self.environment.UIParent.GetEffectiveScale) == "function"
        and self.environment.UIParent:GetEffectiveScale() or 1
    local x, y
    if type(getCursor) == "function" then
        x, y = getCursor()
    end
    if type(x) == "number" and type(y) == "number" and scale and scale > 0 then
        menu:SetPoint("TOPLEFT", self.environment.UIParent, "BOTTOMLEFT", x / scale, y / scale)
    else
        menu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, 0)
    end
    self.menuCatcher:Show()
    menu:Show()
end

function View:CloseMenu()
    BaseEditor.ReleaseMenuSearch(self)
    if self.menuCatcher ~= nil then
        self.menuCatcher:Hide()
    end
end

-- The item on the cursor (being dragged), or nil.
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

-- Lets go of the dragged item; the game puts it back where it came from.
function View:ReleaseCursor()
    if type(self.environment.ClearCursor) == "function" then
        pcall(self.environment.ClearCursor)
    end
end

-- An item dropped on the add box or empty space: add it. Returns whether
-- there was an item to take.
function View:DropAdd()
    local itemID = self:CursorItem()
    if itemID == nil then
        return false
    end
    self:ReleaseCursor()
    self:AddItem(itemID)
    return true
end

-- An item dropped on a row: an item already on the list flashes its row;
-- anything else opens the popup asking Add or Replace.
function View:DropOn(row)
    local itemID = self:CursorItem()
    if itemID == nil then
        return false
    end
    self:ReleaseCursor()
    local outcome = addon.DropResolution.Resolve(self:Entries(), row.itemID, itemID)
    if outcome == "duplicate" then
        self:Message(BaseEditor.ALREADY)
        self:Highlight(itemID)
    elseif outcome == "add" then
        self:AddItem(itemID)
    else
        self:OpenDropPopup(row, row.itemID, itemID)
    end
    return true
end

-- The drop popup's choices. Each closes the popup first; the row's item
-- may have changed meanwhile, so the edits report what happened.
function View:DropAddNew()
    local popup = self.dropPopup
    local itemID = popup and popup.droppedItemID
    self:CloseDropPopup()
    if itemID ~= nil then
        self:AddItem(itemID)
    end
end

function View:DropReplace()
    local popup = self.dropPopup
    local oldItemID, itemID = popup and popup.targetItemID, popup and popup.droppedItemID
    self:CloseDropPopup()
    if itemID == nil or oldItemID == nil then
        return
    end
    local ok, reason = self:Target():Replace(oldItemID, itemID)
    if ok then
        self:Message("")
        self:Notice("Replaced " .. self.itemInfo:Name(oldItemID) .. " → " .. self.itemInfo:Name(itemID))
    elseif reason == "duplicate" then
        self:Message(BaseEditor.ALREADY)
        self:Highlight(itemID)
    end
end

-- "Dropped X on Y" with Add as new row (accent, Enter) and Replace.
-- Escape or a click anywhere else cancels.
function View:BuildDropPopup()
    local environment = self.environment
    local catcher = self:CreateFrame("Button", environment.UIParent)
    catcher:SetAllPoints(environment.UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    catcher:SetScript("OnClick", function()
        self:CloseDropPopup()
    end)
    catcher:Hide()

    local popup = self:CreateFrame("Frame", catcher)
    popup:SetSize(320, 74)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:EnableMouse(true)
    popup:EnableKeyboard(true)
    popup:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then
            self:CloseDropPopup()
        elseif key == "ENTER" then
            self:DropAddNew()
        end
    end)
    Theme.Fill(popup, "menu")
    Theme.Border(popup, "border")
    popup.text = Theme.Text(popup, "", "regular", 12, "text")
    popup.text:SetPoint("TOPLEFT", popup, "TOPLEFT", 14, -12)
    popup.text:SetPoint("RIGHT", popup, "RIGHT", -14, 0)
    popup.text:SetJustifyH("LEFT")
    popup.text:SetWordWrap(false)

    local function button(label, width)
        local b = self:CreateFrame("Button", popup)
        b:SetSize(width, 28)
        b.label = Theme.Text(b, label, "semibold", 12, "text")
        b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
        return b
    end
    popup.add = button("Add as new row", 130)
    popup.add:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -12, 10)
    Theme.Primary(popup.add, popup.add.label)
    popup.add:SetScript("OnClick", function()
        self:DropAddNew()
    end)
    popup.replace = button("Replace", 84)
    popup.replace:SetPoint("RIGHT", popup.add, "LEFT", -8, 0)
    Theme.Fill(popup.replace, "raised")
    popup.replace:SetScript("OnClick", function()
        self:DropReplace()
    end)

    self.dropPopup, self.dropCatcher = popup, catcher
end

-- Opens the popup under `row` for dropping droppedItemID on targetItemID.
function View:OpenDropPopup(row, targetItemID, droppedItemID)
    self:CloseMenu()
    if self.dropPopup == nil then
        self:BuildDropPopup()
    end
    local popup = self.dropPopup
    popup.targetItemID, popup.droppedItemID = targetItemID, droppedItemID
    popup.text:SetText("Dropped " .. self.itemInfo:Name(droppedItemID) .. " on " .. self.itemInfo:Name(targetItemID))
    popup:ClearAllPoints()
    popup:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", 0, -2)
    self.dropCatcher:Show()
    popup:Show()
end

function View:CloseDropPopup()
    if self.dropCatcher ~= nil then
        self.dropCatcher:Hide()
    end
    if self.dropPopup ~= nil then
        self.dropPopup.targetItemID, self.dropPopup.droppedItemID = nil, nil
    end
end

-- Makes `frame` take a dropped item with `drop` (dragging releases on it,
-- or a picked-up item is clicked onto it).
-- The banner's text link: soft text, underlined, brighter while hovered.
function View:BuildBannerLink(page)
    local link = self:CreateFrame("Button", page)
    link:SetHeight(16)
    link:SetPoint("LEFT", self.bannerNote, "RIGHT", 8, 0)
    link.label = Theme.Text(link, self.bannerLink.label, "regular", 11, "soft")
    link.label:SetPoint("LEFT", link, "LEFT", 0, 0)
    local measured = type(link.label.GetStringWidth) == "function" and link.label:GetStringWidth() or nil
    local width = tonumber(measured)
    link:SetWidth(width ~= nil and width > 0 and width or 120)
    link.underline = Theme.Texture(link, "ARTWORK", nil, "soft")
    link.underline:SetHeight(1)
    link.underline:SetPoint("TOPLEFT", link.label, "BOTTOMLEFT", 0, -1)
    link.underline:SetPoint("TOPRIGHT", link.label, "BOTTOMRIGHT", 0, -1)
    link:SetScript("OnEnter", function()
        link.label:SetTextColor(Theme.Color("text"))
        link.underline:SetVertexColor(Theme.Color("text"))
    end)
    link:SetScript("OnLeave", function()
        link.label:SetTextColor(Theme.Color("soft"))
        link.underline:SetVertexColor(Theme.Color("soft"))
    end)
    link:SetScript("OnClick", function()
        self.bannerLink.onClick()
    end)
    link:Hide()
    self.linkButton = link
end

function View:AcceptDrops(frame, drop)
    frame:SetScript("OnReceiveDrag", function()
        drop()
    end)
end

-- The Undo notice: a pop-up at the top of the page, over the heading, with
-- a primary Undo button.
function View:BuildNotice(page)
    local notice = self:CreateFrame("Frame", page)
    notice:SetSize(460, 40)
    notice:SetPoint("TOP", page, "TOP", 0, -10)
    notice:SetFrameStrata("DIALOG")
    notice:EnableMouse(true)
    Theme.Fill(notice, "menu")
    Theme.Border(notice, "highlight")
    notice.text = Theme.Text(notice, "", "regular", 12, "text")
    notice.text:SetPoint("LEFT", notice, "LEFT", 14, 0)
    notice.text:SetPoint("RIGHT", notice, "RIGHT", -88, 0)
    notice.text:SetJustifyH("LEFT")
    notice.text:SetWordWrap(false)
    local undo = self:CreateFrame("Button", notice)
    undo:SetSize(68, 28)
    undo:SetPoint("RIGHT", notice, "RIGHT", -6, 0)
    undo.label = Theme.Text(undo, "Undo", "semibold", 12, "text")
    undo.label:SetPoint("CENTER", undo, "CENTER", 0, 0)
    Theme.Primary(undo, undo.label)
    undo:SetScript("OnClick", function()
        self:HideNotice()
        self:Target():Undo()
    end)
    notice.undo = undo
    notice:Hide()
    self.notice = notice
end

-- Shows "text · Undo" for a few seconds.
function View:Notice(text)
    local notice = self.notice
    if notice == nil then
        return
    end
    notice.text:SetText(text)
    notice:Show()
    self.noticeSerial = (self.noticeSerial or 0) + 1
    local serial = self.noticeSerial
    self:After(BaseEditor.NOTICE_SECONDS, function()
        if self.noticeSerial == serial then
            self:HideNotice()
        end
    end)
end

function View:HideNotice()
    if self.notice ~= nil then
        self.notice:Hide()
    end
end

-- Moves a row to Carry or Limit, with "Moved X to Limit · Undo".
function View:SetMode(itemID, mode)
    local name = self.itemInfo:Name(itemID)
    if self:Target():SetMode(itemID, mode) then
        self:Notice("Moved " .. name .. " to " .. (mode == "limit" and "Limit" or "Carry"))
    end
end

function View:Remove(itemID)
    local name = self.itemInfo:Name(itemID)
    if self:Target():Remove(itemID) then
        self:Notice("Removed " .. name)
    end
end

-- "Clear base list" asks first, in a small panel over the page.
function View:BuildConfirm(page)
    local confirm = self:CreateFrame("Frame", page)
    confirm:SetSize(320, 120)
    confirm:SetPoint("CENTER", page, "CENTER", 0, 20)
    confirm:SetFrameStrata("DIALOG")
    confirm:EnableMouse(true)
    Theme.Fill(confirm, "menu")
    Theme.Border(confirm, "border")
    confirm.title = Theme.Text(confirm, "", "semibold", 14, "text")
    confirm.title:SetPoint("TOPLEFT", confirm, "TOPLEFT", 16, -16)
    confirm.body = Theme.Text(confirm, "", "regular", 12, "muted")
    confirm.body:SetPoint("TOPLEFT", confirm.title, "BOTTOMLEFT", 0, -8)
    local function button(label, fill)
        local b = self:CreateFrame("Button", confirm)
        b:SetSize(84, 28)
        if fill ~= nil then
            Theme.Fill(b, fill)
        end
        b.label = Theme.Text(b, label, "semibold", 12, "text")
        b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
        return b
    end
    confirm.clear = button("Clear", nil)
    confirm.clear:SetPoint("BOTTOMRIGHT", confirm, "BOTTOMRIGHT", -14, 14)
    Theme.Primary(confirm.clear, confirm.clear.label)
    confirm.cancel = button("Cancel", "raised")
    confirm.cancel:SetPoint("RIGHT", confirm.clear, "LEFT", -6, 0)
    confirm.clear:SetScript("OnClick", function()
        local action = confirm.action
        confirm.action, confirm.cancelAction = nil, nil
        confirm:Hide()
        if action ~= nil then
            action()
        end
    end)
    confirm.cancel:SetScript("OnClick", function()
        local cancelAction = confirm.cancelAction
        confirm.action, confirm.cancelAction = nil, nil
        confirm:Hide()
        if cancelAction ~= nil then
            cancelAction()
        end
    end)
    -- Closed without an answer (the window went away): as Cancel.
    confirm:SetScript("OnHide", function()
        local cancelAction = confirm.cancelAction
        confirm.action, confirm.cancelAction = nil, nil
        if cancelAction ~= nil then
            cancelAction()
        end
    end)
    confirm:Hide()
    self.confirm = confirm
end

function View:ConfirmClear()
    local count = #self:Entries()
    if count == 0 then
        self:Message(self:Label(true) .. " is already empty.")
        return
    end
    self:Confirm("Clear " .. self:Label() .. "?", "All " .. count .. (count == 1 and " item" or " items")
        .. " come off the list. You can undo it right after.", "Clear", function()
        if self:Target():Clear() then
            self:Notice("Cleared " .. self:Label())
        end
    end)
end

-- Asks `title` / `body`; the primary button (`okLabel`) runs `action`.
-- `onCancel` runs on Cancel, or when the question closes unanswered.
function View:Confirm(title, body, okLabel, action, onCancel)
    self.confirm.title:SetText(title)
    self.confirm.body:SetText(body)
    self.confirm.clear.label:SetText(okLabel)
    -- Wide enough for a long label ("Yes, delete from all characters"),
    -- with the panel growing to fit.
    local width = self.confirm.clear.label:GetStringWidth()
    if type(width) ~= "number" or width <= 0 then
        width = 7 * string.len(okLabel)
    end
    width = math.max(84, math.floor(width + 28))
    self.confirm.clear:SetWidth(width)
    self.confirm:SetWidth(math.max(320, width + 84 + 6 + 28 + 32))
    self.confirm.action = action
    self.confirm.cancelAction = onCancel
    self.confirm:Show()
end
