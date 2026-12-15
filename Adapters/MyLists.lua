local _, addon = ...

-- The My lists page of the expanded view, drawn as in the canvas (board
-- 4b): this character's lists grouped by category, each row with its item
-- count, an on/off switch and a chevron. Clicking a row opens the list in
-- the same editor as the base list, with ‹ back to the overview. "New list"
-- opens the New list dialog; "Add existing" opens the library browser.
local Theme = addon.Theme

local MyLists = {
    ROW_HEIGHT = 38,
    ROW_GAP = 4,
    GROUP_HEADING = 24,
    GROUP_GAP = 10,
    HINT = "Click a list to edit its items.",
    EMPTY = "No lists yet. New list makes one for a situation, like healing a dungeon or a raid; Add existing links one from another character.",
    EDITOR_EMPTY = "Nothing yet. Add what this list needs on top of your Base loadout.",
}
addon.MyLists = MyLists

local View = {}
View.__index = View

-- "Shared with Brin Hollowmere. Edits change it for them too.", or nil
-- when no other character uses the list.
function MyLists.SharedText(others)
    if #others == 0 then
        return nil
    end
    return "Shared with " .. table.concat(others, ", ") .. ". Edits change it for "
        .. (#others == 1 and "them" or "all of them") .. " too."
end

-- options: environment, state (CarryState), itemInfo (ItemInfo),
-- onNewList (function: open the New list dialog), onAddExisting (function:
-- open the library browser)
function MyLists.Create(options)
    local view = setmetatable({
        environment = options.environment,
        state = options.state,
        onNewList = options.onNewList or function() end,
        onAddExisting = options.onAddExisting or function() end,
        rows = {},
        headings = {},
        -- Stands in when the list being edited is gone.
        none = addon.EditableList.Create({}),
    }, View)
    view.editor = addon.BaseEditor.Create({
        environment = options.environment,
        state = options.state,
        itemInfo = options.itemInfo,
        target = function()
            return view:EditingList()
        end,
        title = function()
            local list = view.editing and view.state:List(view.editing)
            return list and list.name or ""
        end,
        subtitle = function()
            local list = view.editing and view.state:List(view.editing)
            if list == nil then
                return ""
            end
            return view:CategoryName(list) .. " · " .. (view.state:IsActive(view.editing) and "on" or "off")
        end,
        label = function()
            local list = view.editing and view.state:List(view.editing)
            return list and list.name or "this list"
        end,
        -- A shared list says so, and who else it changes for.
        banner = function()
            if view.editing == nil then
                return nil
            end
            return MyLists.SharedText(view.state:SharedWith(view.editing))
        end,
        clearLabel = "Clear list…",
        emptyText = MyLists.EDITOR_EMPTY,
        onBack = function()
            view:ShowOverview()
        end,
    })
    view.state:OnChange(function()
        view:Refresh()
    end)
    return view
end

function View:CreateFrame(frameType, parent)
    return self.environment.CreateFrame(frameType, nil, parent)
end

function View:EditingList()
    return self.editing and self.state:ListEditor(self.editing) or self.none
end

function View:CategoryName(list)
    if self.state.library == nil then
        return addon.Library.UNCATEGORIZED
    end
    return (select(2, self.state.library:CategoryOf(list)))
end

-- A small "+ New list" button.
function View:NewListButton(parent)
    local button = self:CreateFrame("Button", parent)
    button:SetSize(96, 30)
    Theme.Fill(button, "raised")
    Theme.Border(button, "dash")
    local plus = Theme.Texture(button, "ARTWORK", Theme.TEXTURES.plus, "text")
    plus:SetSize(13, 13)
    plus:SetPoint("LEFT", button, "LEFT", 12, 0)
    button.label = Theme.Text(button, "New list", "semibold", 12, "text")
    button.label:SetPoint("LEFT", plus, "RIGHT", 6, 0)
    button:SetScript("OnClick", function()
        self.onNewList()
    end)
    return button
end

function View:BuildOverview(page)
    local overview = self:CreateFrame("Frame", page)
    overview:SetAllPoints(page)
    self.overview = overview

    self.heading = Theme.Text(overview, "My lists", "semibold", 17, "text")
    self.heading:SetPoint("TOPLEFT", overview, "TOPLEFT", 20, -18)
    self.count = Theme.Text(overview, "", "regular", 12, "label")
    self.count:SetPoint("BOTTOMLEFT", self.heading, "BOTTOMRIGHT", 10, 1)
    self.newButton = self:NewListButton(overview)
    self.newButton:SetPoint("TOPRIGHT", overview, "TOPRIGHT", -20, -12)
    -- "Add existing": a quiet text button beside New list.
    local add = self:CreateFrame("Button", overview)
    add:SetSize(100, 30)
    add:SetPoint("RIGHT", self.newButton, "LEFT", -6, 0)
    add.label = Theme.Text(add, "Add existing", "regular", 12, "soft")
    add.label:SetPoint("CENTER", add, "CENTER", 0, 0)
    add:SetScript("OnEnter", function()
        add.label:SetTextColor(Theme.Color("text"))
    end)
    add:SetScript("OnLeave", function()
        add.label:SetTextColor(Theme.Color("soft"))
    end)
    add:SetScript("OnClick", function()
        self.onAddExisting()
    end)
    self.addExistingButton = add

    self.hint = Theme.Text(overview, MyLists.HINT, "regular", 11, "label")
    self.hint:SetPoint("BOTTOMLEFT", overview, "BOTTOMLEFT", 20, 14)

    local scroll = self:CreateFrame("ScrollFrame", overview)
    scroll:SetPoint("TOPLEFT", overview, "TOPLEFT", 20, -56)
    scroll:SetPoint("BOTTOMRIGHT", overview, "BOTTOMRIGHT", -20, 36)
    local list = self:CreateFrame("Frame", scroll)
    list:SetSize(660, 1)
    scroll:SetScrollChild(list)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local height = type(scroll.GetHeight) == "function" and scroll:GetHeight() or 0
        local range = math.max(0, (list.contentHeight or 0) - (height or 0))
        local offset = math.max(0, math.min(range, (scroll.offset or 0) - delta * (MyLists.ROW_HEIGHT + MyLists.ROW_GAP)))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    self.scroll, self.list = scroll, list

    self.empty = Theme.Text(list, MyLists.EMPTY, "regular", 12, "muted")
    self.empty:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
    self.empty:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    self.empty:SetJustifyH("LEFT")
end

function View:Build(parent)
    local page = self:CreateFrame("Frame", parent)
    page:SetAllPoints(parent)
    self.page = page
    self:BuildOverview(page)
    self.editorPage = self.editor:Build(page)
    self:ShowOverview()
    return page
end

-- A switch track and knob, drawn on or off.
local function drawSwitch(switch, on)
    switch.on = on
    switch.track:SetVertexColor(Theme.Color(on and "switchOn" or "raised"))
    switch.knob:SetVertexColor(Theme.Color(on and "text" or "faint"))
    switch.knob:ClearAllPoints()
    switch.knob:SetPoint("LEFT", switch, "LEFT", on and 17 or 3, 0)
end

function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Button", self.list)
    row:SetHeight(MyLists.ROW_HEIGHT)
    Theme.Fill(row, "surface")
    Theme.Border(row, "divider")
    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("LEFT", row, "LEFT", 12, 0)
    row.items = Theme.Text(row, "", "regular", 12, "label")
    row.items:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.chevron = Theme.Texture(row, "ARTWORK", Theme.TEXTURES.chevronRight, "faint")
    row.chevron:SetSize(14, 14)
    row.chevron:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row:SetScript("OnClick", function()
        if row.listId ~= nil then
            self:Edit(row.listId)
        end
    end)

    local switch = self:CreateFrame("Button", row)
    switch:SetSize(32, 18)
    switch:SetPoint("RIGHT", row.chevron, "LEFT", -10, 0)
    switch.track = Theme.Texture(switch, "BACKGROUND", Theme.TEXTURES.pill, "raised")
    switch.track:SetAllPoints(switch)
    switch.knob = Theme.Texture(switch, "ARTWORK", Theme.TEXTURES.circle, "faint")
    switch.knob:SetSize(12, 12)
    switch:SetScript("OnClick", function()
        if row.listId ~= nil then
            self.state:SetActive(row.listId, not switch.on)
        end
    end)
    row.switch = switch
    self.rows[index] = row
    return row
end

function View:Heading(index)
    local heading = self.headings[index]
    if heading == nil then
        heading = Theme.Text(self.list, "", "semibold", 12, "label")
        self.headings[index] = heading
    end
    return heading
end

local function itemsText(count)
    return count .. (count == 1 and " item" or " items")
end

function View:Refresh()
    if self.page == nil then
        return
    end
    -- The list being edited went away: back to the overview.
    if self.editing ~= nil and self.state:ListEditor(self.editing) == nil then
        self:ShowOverview()
        return
    end
    local groups = self.state:Groups()
    local total, on = 0, 0
    local y, rowIndex, headingIndex = 0, 1, 1
    local groupIndex
    for groupIndex = 1, #groups do
        local group = groups[groupIndex]
        if y > 0 then
            y = y + MyLists.GROUP_GAP
        end
        local heading = self:Heading(headingIndex)
        heading:SetText(string.upper(group.name))
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -y - 6)
        heading:Show()
        headingIndex = headingIndex + 1
        y = y + MyLists.GROUP_HEADING
        local index
        for index = 1, #group.lists do
            local entry = group.lists[index]
            local row = self:Row(rowIndex)
            row.listId = entry.id
            row.name:SetText(entry.list.name)
            local shared = #self.state:SharedWith(entry.id) > 0
            row.items:SetText(itemsText(#entry.list.items) .. (shared and " · shared" or ""))
            drawSwitch(row.switch, entry.active)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -y)
            row:SetPoint("RIGHT", self.list, "RIGHT", 0, 0)
            row:Show()
            y = y + MyLists.ROW_HEIGHT + MyLists.ROW_GAP
            rowIndex = rowIndex + 1
            total = total + 1
            if entry.active then
                on = on + 1
            end
        end
    end
    local index
    for index = rowIndex, #self.rows do
        self.rows[index].listId = nil
        self.rows[index]:Hide()
    end
    for index = headingIndex, #self.headings do
        self.headings[index]:Hide()
    end
    if total == 0 then
        self.empty:Show()
        self.count:SetText("")
    else
        self.empty:Hide()
        self.count:SetText(on .. " of " .. total .. " on")
    end
    self.list.contentHeight = y
    self.list:SetHeight(math.max(1, y))
    local height = type(self.scroll.GetHeight) == "function" and self.scroll:GetHeight() or nil
    Theme.ClampScroll(self.scroll, y, tonumber(height) or 0)
end

-- Opens list `id` in the editor.
function View:Edit(id)
    if self.state:ListEditor(id) == nil then
        return false
    end
    self.editor:Retarget()
    self.editing = id
    if self.page ~= nil then
        self.overview:Hide()
        self.editorPage:Show()
        self.editor:Refresh()
    end
    return true
end

function View:ShowOverview()
    if self.editing ~= nil then
        self.editor:Retarget()
    end
    self.editing = nil
    if self.page ~= nil then
        self.editorPage:Hide()
        self.overview:Show()
        self:Refresh()
    end
end

-- The side panel's My lists button always lands on the overview.
function View:Reset()
    self:ShowOverview()
end
