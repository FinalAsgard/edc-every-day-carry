local _, addon = ...

-- The Library page of the expanded view, drawn as in the canvas (board 5):
-- every modifier list on the account, by name, with category filter tabs
-- (All, then the player's top-level categories). A category's tab shows its
-- subcategories first, each a collapsible group (closed to start), then,
-- after a gap and a "Lists in <category>" label, the lists directly in the
-- category. Each row shows the list's name,
-- category and item count, the characters that use it (or "Not used"),
-- and two actions: "Use list" (a link: one shared list, edited for every
-- character using it; "Using" once this character does) and "Make a copy"
-- (a list of its own on My lists, unlinked). A short tooltip says which is
-- which. A bin deletes a list from the library and every character, after
-- a confirmation naming everyone using it. My lists' "Add existing" opens
-- this page. (Forgetting a character is on the Settings page.)
local Theme = addon.Theme

local LibraryBrowser = {
    ROW_HEIGHT = 44,
    ROW_GAP = 4,
    GROUP_HEIGHT = 30,
    GROUP_INDENT = 16,
    -- Above the category's own lists, after its groups.
    OWN_GAP = 14,
    OWN_LABEL = 22,
    TAB_HEIGHT = 26,
    TAB_GAP = 6,
    WIDTH = 660,
    ALL = "All",
    HELP = "Every list on your account, from all your characters, in one place.\n\n"
        .. "Use list: adds the list to My lists. Updates are shared with every character using it.\n\n"
        .. "Make a copy: makes your own copy of the list, not shared with your other characters.\n\n"
        .. "Used by: the characters using a list.\n\n"
        .. "The trash can deletes a list from every character.",
    EMPTY = "No lists in the library yet. New list on My lists makes one.",
    EMPTY_FILTER = "No lists in this category.",
    USE_TIP = "Add this list to My lists. Updates are shared with all characters using this list.",
    COPY_TIP = "Create your own copy of this list that is not shared with your other characters.",
    DELETE_TIP = "Delete this list from every character.",
}
addon.LibraryBrowser = LibraryBrowser

local View = {}
View.__index = View

-- options: environment, state (CarryState), onCopied (function(id): a copy
-- was made)
function LibraryBrowser.Create(options)
    local view = setmetatable({
        environment = options.environment,
        state = options.state,
        onCopied = options.onCopied or function() end,
        rows = {},
        tabs = {},
        groups = {},
        -- Subcategory groups opened this session, by id.
        expanded = {},
        filter = nil,
    }, View)
    view.state:OnChange(function()
        view:Refresh()
    end)
    return view
end

function View:CreateFrame(frameType, parent)
    return self.environment.CreateFrame(frameType, nil, parent)
end

function View:Build(parent)
    local page = self:CreateFrame("Frame", parent)
    page:SetAllPoints(parent)
    self.page = page

    self.heading = Theme.Text(page, "Library", "semibold", 17, "text")
    self.heading:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -18)
    self.help = Theme.HelpButton(self:CreateFrame("Button", page), self.environment, "Library", LibraryBrowser.HELP)
    self.help:SetPoint("LEFT", self.heading, "RIGHT", 6, 0)

    local tabs = self:CreateFrame("Frame", page)
    tabs:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -50)
    tabs:SetPoint("RIGHT", page, "RIGHT", -20, 0)
    tabs:SetHeight(LibraryBrowser.TAB_HEIGHT)
    self.tabArea = tabs

    local scroll = self:CreateFrame("ScrollFrame", page)
    scroll:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -12)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -20, 16)
    local list = self:CreateFrame("Frame", scroll)
    list:SetSize(LibraryBrowser.WIDTH, 1)
    scroll:SetScrollChild(list)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local height = type(scroll.GetHeight) == "function" and scroll:GetHeight() or 0
        local range = math.max(0, (list.contentHeight or 0) - (height or 0))
        local offset = math.max(0, math.min(range,
            (scroll.offset or 0) - delta * (LibraryBrowser.ROW_HEIGHT + LibraryBrowser.ROW_GAP)))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    self.scroll, self.list = scroll, list
    self.empty = Theme.Text(list, "", "regular", 12, "muted")
    self.empty:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
    self.ownLabel = Theme.Text(list, "", "semibold", 12, "label")
    self.ownLabel:Hide()

    self:Refresh()
    return page
end

-- One filter tab.
function View:Tab(index)
    local tab = self.tabs[index]
    if tab ~= nil then
        return tab
    end
    tab = self:CreateFrame("Button", self.tabArea)
    tab:SetHeight(LibraryBrowser.TAB_HEIGHT)
    tab.fill = Theme.Fill(tab, "selected")
    tab.edges = Theme.Border(tab, "divider")
    tab.label = Theme.Text(tab, "", "regular", 12, "muted")
    tab.label:SetPoint("CENTER", tab, "CENTER", 0, 0)
    tab:SetScript("OnClick", function()
        self:SetFilter(tab.categoryId)
    end)
    self.tabs[index] = tab
    return tab
end

local function textWidth(fontString, text)
    local width = fontString:GetStringWidth()
    if type(width) ~= "number" or width <= 0 then
        width = 7 * string.len(text)
    end
    return math.floor(width + 24)
end

-- Lays the tabs out in rows that wrap; returns their height.
function View:LayoutTabs()
    local filters = { { name = LibraryBrowser.ALL } }
    local categories = self.state.library ~= nil and self.state.library:Filters() or {}
    local index
    for index = 1, #categories do
        -- Subcategories are groups inside their category's tab.
        if (categories[index].depth or 0) == 0 then
            table.insert(filters, categories[index])
        end
    end
    -- A category that's gone (or Uncategorized emptied) falls back to All.
    local found = self.filter == nil
    for index = 2, #filters do
        if filters[index].id == self.filter then
            found = true
        end
    end
    if not found then
        self.filter = nil
    end
    local x, y = 0, 0
    for index = 1, #filters do
        local tab = self:Tab(index)
        tab.categoryId = filters[index].id
        local label = filters[index].label or filters[index].name
        tab.label:SetText(label)
        local width = textWidth(tab.label, label)
        if x > 0 and x + width > LibraryBrowser.WIDTH then
            x = 0
            y = y + LibraryBrowser.TAB_HEIGHT + LibraryBrowser.TAB_GAP
        end
        tab:SetWidth(width)
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", self.tabArea, "TOPLEFT", x, -y)
        local selected = tab.categoryId == self.filter
        tab.selected = selected
        if selected then
            tab.fill:Show()
        else
            tab.fill:Hide()
        end
        local side
        for side = 1, #tab.edges do
            tab.edges[side]:SetVertexColor(Theme.Color(selected and "dash" or "divider"))
        end
        Theme.Font(tab.label, "regular", 12, selected and "text" or "muted")
        tab:Show()
        x = x + width + LibraryBrowser.TAB_GAP
    end
    for index = #filters + 1, #self.tabs do
        self.tabs[index]:Hide()
    end
    local height = y + LibraryBrowser.TAB_HEIGHT
    self.tabArea:SetHeight(height)
    return height
end

function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Frame", self.list)
    row:SetHeight(LibraryBrowser.ROW_HEIGHT)
    Theme.Fill(row, "surface")
    Theme.Border(row, "divider")
    row.title = Theme.Text(row, "", "semibold", 12, "text")
    row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 12, -8)
    row.title:SetPoint("RIGHT", row, "RIGHT", -230, 0)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)
    row.used = Theme.Text(row, "", "regular", 11, "muted")
    row.used:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -4)
    row.used:SetPoint("RIGHT", row, "RIGHT", -230, 0)
    row.used:SetJustifyH("LEFT")
    row.used:SetWordWrap(false)

    row.copyButton = self:ActionButton(row, "Make a copy", 96, LibraryBrowser.COPY_TIP, function()
        if row.listId ~= nil then
            local copyId = self.state:CopyList(row.listId)
            if copyId ~= nil then
                self.onCopied(copyId)
            end
        end
    end)
    local delete = self:CreateFrame("Button", row)
    delete:SetSize(26, 26)
    delete:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    delete.icon = Theme.Texture(delete, "ARTWORK", Theme.TEXTURES.trash, "faint")
    delete.icon:SetSize(12, 12)
    delete.icon:SetPoint("CENTER", delete, "CENTER", 0, 0)
    delete.tip = LibraryBrowser.DELETE_TIP
    delete:SetScript("OnEnter", function()
        delete.icon:SetVertexColor(Theme.Color("text"))
        self:ShowTip(delete, delete.tip)
    end)
    delete:SetScript("OnLeave", function()
        delete.icon:SetVertexColor(Theme.Color("faint"))
        self:HideTip()
    end)
    delete:SetScript("OnClick", function()
        if row.listId ~= nil then
            self:ConfirmDelete(row.listId)
        end
    end)
    row.deleteButton = delete
    row.copyButton:SetPoint("RIGHT", delete, "LEFT", -4, 0)
    row.linkButton = self:ActionButton(row, "Use list", 76, LibraryBrowser.USE_TIP, function()
        if row.listId ~= nil then
            self.state:Link(row.listId)
        end
    end)
    row.linkButton:SetPoint("RIGHT", row.copyButton, "LEFT", -6, 0)

    -- "✓ Using": this character already uses the list.
    local linked = self:CreateFrame("Frame", row)
    linked:SetSize(76, 28)
    linked:SetPoint("RIGHT", row.copyButton, "LEFT", -6, 0)
    local check = Theme.Texture(linked, "ARTWORK", Theme.TEXTURES.check, "gold")
    check:SetSize(13, 13)
    check:SetPoint("LEFT", linked, "LEFT", 10, 0)
    linked.label = Theme.Text(linked, "Using", "regular", 12, "muted")
    linked.label:SetPoint("LEFT", check, "RIGHT", 5, 0)
    row.linkedMark = linked

    self.rows[index] = row
    return row
end

local function itemsText(count)
    return count .. (count == 1 and " item" or " items")
end

function View:ShowTip(owner, tip)
    local tooltip = self.environment.GameTooltip
    if type(tooltip) == "table" then
        pcall(tooltip.SetOwner, tooltip, owner, "ANCHOR_TOP")
        pcall(tooltip.SetText, tooltip, tip, 1, 1, 1, 1, true)
        pcall(tooltip.Show, tooltip)
    end
end

function View:HideTip()
    local tooltip = self.environment.GameTooltip
    if type(tooltip) == "table" and type(tooltip.Hide) == "function" then
        pcall(tooltip.Hide, tooltip)
    end
end

-- The question before Delete: a title, a body and a primary
-- button that runs `confirm.action`.
function View:BuildConfirm()
    local confirm = self:CreateFrame("Frame", self.page)
    confirm:SetSize(360, 140)
    confirm:SetPoint("CENTER", self.page, "CENTER", 0, 20)
    confirm:SetFrameStrata("DIALOG")
    confirm:EnableMouse(true)
    Theme.Fill(confirm, "menu")
    Theme.Border(confirm, "iconEdge")
    confirm.title = Theme.Text(confirm, "", "semibold", 14, "text")
    confirm.title:SetPoint("TOPLEFT", confirm, "TOPLEFT", 16, -16)
    confirm.title:SetPoint("RIGHT", confirm, "RIGHT", -16, 0)
    confirm.title:SetJustifyH("LEFT")
    confirm.body = Theme.Text(confirm, "", "regular", 12, "muted")
    confirm.body:SetPoint("TOPLEFT", confirm.title, "BOTTOMLEFT", 0, -8)
    confirm.body:SetPoint("RIGHT", confirm, "RIGHT", -16, 0)
    confirm.body:SetJustifyH("LEFT")
    local function button()
        local b = self:CreateFrame("Button", confirm)
        b:SetSize(84, 28)
        b.label = Theme.Text(b, "", "semibold", 12, "text")
        b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
        return b
    end
    confirm.ok = button()
    confirm.ok:SetPoint("BOTTOMRIGHT", confirm, "BOTTOMRIGHT", -14, 14)
    Theme.Primary(confirm.ok, confirm.ok.label)
    confirm.cancel = button()
    confirm.cancel:SetPoint("RIGHT", confirm.ok, "LEFT", -6, 0)
    Theme.Fill(confirm.cancel, "raised")
    confirm.cancel.label:SetText("Cancel")
    confirm.ok:SetScript("OnClick", function()
        confirm:Hide()
        local action = confirm.action
        confirm.action = nil
        if action ~= nil then
            action()
        end
    end)
    confirm.cancel:SetScript("OnClick", function()
        confirm.action = nil
        confirm:Hide()
    end)
    confirm:Hide()
    self.confirm = confirm
end

function View:Ask(title, body, okLabel, action)
    if self.confirm == nil then
        self:BuildConfirm()
    end
    self.confirm.title:SetText(title)
    self.confirm.body:SetText(body)
    self.confirm.ok.label:SetText(okLabel)
    -- Wide enough for a long label ("Yes, delete from all characters").
    local width = self.confirm.ok.label:GetStringWidth()
    if type(width) ~= "number" or width <= 0 then
        width = 7 * string.len(okLabel)
    end
    self.confirm.ok:SetWidth(math.max(84, math.floor(width + 28)))
    self.confirm.action = action
    self.confirm:Show()
end

-- The trash can, in up to two steps. First, when this character uses the
-- list: "Delete Molten Core?" takes it off this character. Then, when other
-- characters use it: "Delete this from Brin, Cora?" with "Yes, delete from
-- all characters" deletes it everywhere (Cancel keeps it for them). A list
-- this character doesn't use asks only the second; one nobody uses is
-- deleted after the first.
function View:ConfirmDelete(id)
    local library = self.state.library
    local list = library ~= nil and library:Get(id) or nil
    if list == nil then
        return
    end
    local others = library:UsedBy(id, self.state.characterKey)
    local function askOthers()
        self:Ask("Delete this from " .. table.concat(others, ", ") .. "?",
            "It's deleted for every character. This can't be undone.", "Yes, delete from all characters",
            function()
                self.state:DeleteList(id)
            end)
    end
    if self.state:IsLinked(id) then
        local body = #others > 0 and ("It comes off " .. (self.state.characterName or "this character") .. ".")
            or "No other character uses it. This can't be undone."
        self:Ask("Delete " .. list.name .. "?", body, "Delete", function()
            if #others > 0 then
                self.state:Unlink(id)
                askOthers()
            else
                self.state:DeleteList(id)
            end
        end)
    elseif #others > 0 then
        askOthers()
    else
        self:Ask("Delete " .. list.name .. "?", "No character uses it. This can't be undone.", "Delete", function()
            self.state:DeleteList(id)
        end)
    end
end

-- A small neutral button with a one-line tooltip.
function View:ActionButton(parent, label, width, tip, onClick)
    local button = self:CreateFrame("Button", parent)
    button:SetSize(width, 28)
    button.fill = Theme.Fill(button, "raised")
    Theme.Border(button, "dash")
    button.label = Theme.Text(button, label, "semibold", 12, "text")
    button.label:SetPoint("CENTER", button, "CENTER", 0, 0)
    button.tip = tip
    button:SetScript("OnEnter", function()
        button.fill:SetVertexColor(Theme.Color("border"))
        if tip ~= nil then
            self:ShowTip(button, tip)
        end
    end)
    button:SetScript("OnLeave", function()
        button.fill:SetVertexColor(Theme.Color("raised"))
        if tip ~= nil then
            self:HideTip()
        end
    end)
    button:SetScript("OnClick", onClick)
    return button
end

-- A subcategory group's heading: a chevron, its name and its list count.
-- Clicking it opens or closes the group.
function View:Group(index)
    local group = self.groups[index]
    if group ~= nil then
        return group
    end
    group = self:CreateFrame("Button", self.list)
    group:SetHeight(LibraryBrowser.GROUP_HEIGHT)
    group.chevron = Theme.Texture(group, "ARTWORK", Theme.TEXTURES.chevronRight, "label")
    group.chevron:SetSize(12, 12)
    group.chevron:SetPoint("LEFT", group, "LEFT", 4, 0)
    group.label = Theme.Text(group, "", "semibold", 12, "label")
    group.label:SetPoint("LEFT", group.chevron, "RIGHT", 8, 0)
    group.count = Theme.Text(group, "", "regular", 11, "faint")
    group.count:SetPoint("LEFT", group.label, "RIGHT", 8, 0)
    group:SetScript("OnClick", function()
        if group.categoryId ~= nil then
            self:ToggleGroup(group.categoryId)
        end
    end)
    self.groups[index] = group
    return group
end

-- Opens or closes subcategory `id`'s group.
function View:ToggleGroup(id)
    self.expanded[id] = not self.expanded[id] or nil
    self:Refresh()
end

-- What the list shows, in order: { kind = "group", category, count } and
-- { kind = "list", entry, indent }. On a category's tab its subcategories
-- come first as groups (their lists only while open), then its own lists;
-- elsewhere just the lists.
function View:Items()
    local library = self.state.library
    local items = {}
    if library == nil then
        return items
    end
    local subs = self.filter ~= nil and library:Subcategories(self.filter) or {}
    if #subs == 0 then
        local lists = library:All(self.filter)
        local index
        for index = 1, #lists do
            table.insert(items, { kind = "list", entry = lists[index] })
        end
        return items
    end
    local index
    for index = 1, #subs do
        local sub = subs[index]
        local lists = library:All(sub.id)
        table.insert(items, { kind = "group", category = sub, count = #lists })
        if self.expanded[sub.id] then
            local listIndex
            for listIndex = 1, #lists do
                table.insert(items, { kind = "list", entry = lists[listIndex], indent = LibraryBrowser.GROUP_INDENT })
            end
        end
    end
    local own = library:All(self.filter)
    local labeled = false
    for index = 1, #own do
        if library:CategoryOf(own[index].list) == self.filter then
            if not labeled then
                local category = library:Category(self.filter)
                table.insert(items, { kind = "label", text = "Lists in " .. (category ~= nil and category.name or "") })
                labeled = true
            end
            table.insert(items, { kind = "list", entry = own[index] })
        end
    end
    return items
end

function View:Refresh()
    if self.page == nil then
        return
    end
    self:LayoutTabs()
    local library = self.state.library
    local items = self:Items()
    local total = library ~= nil and #library:All(self.filter) or 0
    if total == 0 then
        items = {}
    end
    local y = 0
    local rowIndex, groupIndex = 1, 1
    local index
    self.ownLabel:Hide()
    for index = 1, #items do
        local item = items[index]
        if item.kind == "label" then
            y = y + LibraryBrowser.OWN_GAP
            self.ownLabel:SetText(string.upper(item.text))
            self.ownLabel:ClearAllPoints()
            self.ownLabel:SetPoint("TOPLEFT", self.list, "TOPLEFT", 4, -(y + 4))
            self.ownLabel:Show()
            y = y + LibraryBrowser.OWN_LABEL
        elseif item.kind == "group" then
            local group = self:Group(groupIndex)
            group.categoryId = item.category.id
            group.open = self.expanded[item.category.id] == true
            group.label:SetText(string.upper(item.category.name))
            group.count:SetText(item.count .. (item.count == 1 and " list" or " lists"))
            group.chevron:SetTexture(group.open and Theme.TEXTURES.chevron or Theme.TEXTURES.chevronRight)
            group:ClearAllPoints()
            group:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -y)
            group:SetPoint("RIGHT", self.list, "RIGHT", 0, 0)
            group:Show()
            groupIndex = groupIndex + 1
            y = y + LibraryBrowser.GROUP_HEIGHT + LibraryBrowser.ROW_GAP
        else
            self:ShowRow(rowIndex, item.entry, y, item.indent or 0)
            rowIndex = rowIndex + 1
            y = y + LibraryBrowser.ROW_HEIGHT + LibraryBrowser.ROW_GAP
        end
    end
    for index = rowIndex, #self.rows do
        self.rows[index].listId = nil
        self.rows[index]:Hide()
    end
    for index = groupIndex, #self.groups do
        self.groups[index].categoryId = nil
        self.groups[index]:Hide()
    end
    if total == 0 then
        self.empty:SetText(self.filter == nil and LibraryBrowser.EMPTY or LibraryBrowser.EMPTY_FILTER)
        self.empty:Show()
    else
        self.empty:Hide()
    end
    self.list.contentHeight = y
    self.list:SetHeight(math.max(1, y))
    local height = type(self.scroll.GetHeight) == "function" and self.scroll:GetHeight() or nil
    Theme.ClampScroll(self.scroll, y, tonumber(height) or 0)
end

-- Fills row `index` with list `entry`, `y` down and `indent` in.
function View:ShowRow(index, entry, y, indent)
    local library = self.state.library
    do
        local row = self:Row(index)
        row.listId = entry.id
        row.title:SetText(entry.list.name .. Theme.ColorCode("label") .. " · " .. select(2, library:CategoryOf(entry.list))
            .. " · " .. itemsText(#entry.list.items) .. "|r")
        local users = library:Users(entry.id)
        if #users > 0 then
            -- Each name in its class color.
            row.used:SetText("Used by " .. Theme.ClassNames(self.environment, users, "muted"))
            row.used:SetTextColor(Theme.Color("muted"))
        else
            row.used:SetText("Not used")
            row.used:SetTextColor(Theme.Color("gold"))
        end
        row.linked = self.state:IsLinked(entry.id)
        if row.linked then
            row.linkButton:Hide()
            row.linkedMark:Show()
        else
            row.linkedMark:Hide()
            row.linkButton:Show()
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.list, "TOPLEFT", indent, -y)
        row:SetPoint("RIGHT", self.list, "RIGHT", 0, 0)
        row:Show()
    end
end

-- Shows only one category's lists, by id (nil: all of them).
function View:SetFilter(categoryId)
    self.filter = categoryId
    if self.scroll ~= nil then
        self.scroll.offset = 0
        self.scroll:SetVerticalScroll(0)
    end
    self:Refresh()
end

-- The side panel's Library button opens on All.
function View:Reset()
    self:SetFilter(nil)
end
