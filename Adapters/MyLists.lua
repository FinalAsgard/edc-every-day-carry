local _, addon = ...

-- The My lists page of the expanded view, drawn as in the canvas (board
-- 4b): this character's lists grouped by category, each row with its item
-- count and a chevron. It manages lists only: which are on is set by the
-- Mission Profiles. Clicking a row opens the list in
-- the same editor as the base list, with ‹ back to the overview. "New list"
-- opens the New list dialog; "Add existing" opens the library browser.
-- Right-clicking a row opens its menu: Rename, Change category (both apply
-- on every character using the list) and Stop using (this character only).
local Theme = addon.Theme

local MyLists = {
    ROW_HEIGHT = 38,
    ROW_GAP = 4,
    GROUP_HEADING = 24,
    GROUP_GAP = 10,
    HINT = "Click a list to edit its items. Right-click for more list options.",
    HELP = "The lists this character uses on top of its Base loadout.\n\n"
        .. "Turn them on and off with a Mission profile.",
    MENU_WIDTH = 220,
    MENU_ROW = 26,
    MENU_PAD = 6,
    MAX_NAME = 40,
    EMPTY = "No lists yet. New list makes one for a situation, like healing a dungeon or a raid; Add existing links one from another character.",
    EDITOR_EMPTY = "Nothing yet. Add what this list needs on top of your Base loadout.",
}
addon.MyLists = MyLists

local View = {}
View.__index = View

-- "Shared with Brin Hollowmere." and "Edits change it for them too.", or
-- nil when no other character uses the list.
function MyLists.SharedText(others)
    if #others == 0 then
        return nil
    end
    return "Shared with " .. table.concat(others, ", ") .. ".",
        "Edits change it for " .. (#others == 1 and "them" or "all of them") .. " too."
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
        onSetStorage = options.onSetStorage,
        target = function()
            return view:EditingList()
        end,
        listId = function()
            return view.editing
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
            return view:CategoryName(list)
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
        -- Trade the shared list for a copy of this character's own.
        bannerLink = {
            label = "Make a copy instead",
            onClick = function()
                view:CopyInstead()
            end,
        },
        -- The ⋯ menu: the list's own actions. Rename, category and copy
        -- open the row menu's name box or choices under the ⋯.
        moreActions = function()
            local function open(show)
                return function()
                    view:OpenListMenu(view.editing, view.editor.moreButton, 0)
                    show(view)
                end
            end
            return {
                { "Rename…", open(View.ShowRename) },
                { "Change category…", open(View.ShowCategories) },
                { "Make a copy…", open(View.ShowCopy) },
                { "Delete list…", function()
                    view:ConfirmDelete()
                end },
            }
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
    self.help = Theme.HelpButton(self:CreateFrame("Button", overview), self.environment, "My lists", MyLists.HELP)
    self.help:SetPoint("LEFT", self.heading, "RIGHT", 6, 0)
    self.count = Theme.Text(overview, "", "regular", 12, "label")
    self.count:SetPoint("LEFT", self.help, "RIGHT", 6, 0)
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
    -- Closing the window or leaving the page closes the list menu and the
    -- editor's ⋯ menu, so neither can act on a list you've left.
    page:SetScript("OnHide", function()
        self:CloseListMenu()
        self.editor:CloseMenu()
    end)
    self.page = page
    self:BuildOverview(page)
    self.editorPage = self.editor:Build(page)
    self:ShowOverview()
    return page
end

function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Button", self.list)
    row:SetHeight(MyLists.ROW_HEIGHT)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    Theme.Fill(row, "surface")
    Theme.Border(row, "divider")
    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("LEFT", row, "LEFT", 12, 0)
    row.items = Theme.Text(row, "", "regular", 12, "label")
    row.items:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.chevron = Theme.Texture(row, "ARTWORK", Theme.TEXTURES.chevronRight, "faint")
    row.chevron:SetSize(14, 14)
    row.chevron:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row:SetScript("OnClick", function(_, mouseButton)
        if row.listId == nil then
            return
        end
        if mouseButton == "RightButton" then
            self:OpenListMenu(row.listId, row)
        else
            self:Edit(row.listId)
        end
    end)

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
    local total = 0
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
        -- A subcategory's heading sits a step in, under its category's.
        heading:SetPoint("TOPLEFT", self.list, "TOPLEFT", 12 * (group.depth or 0), -y - 6)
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
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -y)
            row:SetPoint("RIGHT", self.list, "RIGHT", 0, 0)
            row:Show()
            y = y + MyLists.ROW_HEIGHT + MyLists.ROW_GAP
            rowIndex = rowIndex + 1
            total = total + 1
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
        self.count:SetText(total .. (total == 1 and " list" or " lists"))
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

-- Delete list… for the list being edited, the same two steps as the
-- Library's trash can. "Delete <name>?" takes it off this character; when
-- other characters use it, "Delete this from <names>?" follows, and "Yes,
-- delete from all characters" deletes it everywhere. Cancel there (or
-- closing the window) leaves it with them, off this character. One no
-- other character uses is deleted after the first step. Either way My
-- lists goes back to the overview.
function View:ConfirmDelete()
    local id = self.editing
    local list = id ~= nil and self.state:List(id) or nil
    if list == nil then
        return
    end
    local others = self.state.library:UsedBy(id, self.state.characterKey)
    if #others == 0 then
        self.editor:Confirm("Delete " .. list.name .. "?", "No other character uses it. This can't be undone.",
            "Delete", function()
                self.state:DeleteList(id)
            end)
        return
    end
    self.editor:Confirm("Delete " .. list.name .. "?",
        "It comes off " .. (self.state.characterName or "this character") .. ".", "Delete", function()
            -- Off this character either way; the editor stays up for the
            -- second question, then goes.
            self.editor:Confirm("Delete this from " .. table.concat(others, ", ") .. "?",
                "It's deleted for every character. This can't be undone.", "Yes, delete from all characters",
                function()
                    self.state:DeleteList(id)
                end,
                function()
                    self.state:Unlink(id)
                end)
        end)
end

-- "Make a copy instead": the shared list being edited becomes a copy of
-- this character's own (same name and items, checked in the same
-- profiles), and the copy opens.
function View:CopyInstead()
    if self.editing == nil then
        return nil
    end
    local copyId = self.state:CopyInstead(self.editing)
    if copyId ~= nil then
        self:Edit(copyId)
    end
    return copyId
end

-- Another page was opened: the list menu and the editor's ⋯ menu close.
function View:Leave()
    self:CloseListMenu()
    self.editor:CloseMenu()
end

-- The side panel's My lists button always lands on the overview.
function View:Reset()
    self:CloseListMenu()
    self:ShowOverview()
end

-- The row menu, over a catcher that closes it when clicked. It has three
-- modes: the actions, the rename box, and the category choices.
function View:BuildListMenu()
    local catcher = self:CreateFrame("Button", self.page)
    catcher:SetAllPoints(self.page)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    catcher:SetScript("OnClick", function()
        self:CloseListMenu()
    end)
    catcher:Hide()
    local menu = self:CreateFrame("Frame", catcher)
    menu:SetWidth(MyLists.MENU_WIDTH)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    menu:EnableKeyboard(true)
    menu:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then
            self:CloseListMenu()
        end
    end)
    Theme.Fill(menu, "menu")
    Theme.Border(menu, "iconEdge")
    menu.buttons = {}

    local box = self:CreateFrame("EditBox", menu)
    box:SetHeight(28)
    box:SetPoint("TOPLEFT", menu, "TOPLEFT", MyLists.MENU_PAD, -MyLists.MENU_PAD)
    box:SetPoint("RIGHT", menu, "RIGHT", -MyLists.MENU_PAD, 0)
    box:SetAutoFocus(false)
    box:SetMaxLetters(MyLists.MAX_NAME)
    box:SetTextInsets(8, 8, 0, 0)
    Theme.Font(box, "regular", 12, "text")
    Theme.Fill(box, "input")
    Theme.Border(box, "highlight")
    box:SetScript("OnEnterPressed", function()
        if menu.mode == "copy" then
            self:SubmitCopy()
        else
            self:SubmitRename()
        end
    end)
    box:SetScript("OnEscapePressed", function()
        self:CloseListMenu()
    end)
    box:Hide()
    menu.nameBox = box
    self.listMenu, self.listMenuCatcher = menu, catcher
end

-- Menu button `index`: a label, and a check when `checked`.
function View:ListMenuButton(index)
    local menu = self.listMenu
    local button = menu.buttons[index]
    if button == nil then
        button = self:CreateFrame("Button", menu)
        button:SetHeight(MyLists.MENU_ROW)
        button.fill = Theme.Fill(button, "selected")
        button.fill:Hide()
        button.label = Theme.Text(button, "", "regular", 12, "text")
        button.label:SetPoint("LEFT", button, "LEFT", 26, 0)
        button.check = Theme.Texture(button, "ARTWORK", Theme.TEXTURES.check, "gold")
        button.check:SetSize(12, 12)
        button.check:SetPoint("LEFT", button, "LEFT", 8, 0)
        button:SetScript("OnEnter", function()
            button.fill:Show()
        end)
        button:SetScript("OnLeave", function()
            button.fill:Hide()
        end)
        button:SetScript("OnClick", function()
            if button.action ~= nil then
                button.action()
            end
        end)
        menu.buttons[index] = button
    end
    return button
end

-- Lays out `entries` ({label, action, checked}) under `top` pixels.
function View:FillListMenu(entries, top)
    local menu = self.listMenu
    local y = top or MyLists.MENU_PAD
    local index
    for index = 1, #entries do
        local button = self:ListMenuButton(index)
        button.label:SetText(entries[index].label)
        button.action = entries[index].action
        if entries[index].checked then
            button.check:Show()
        else
            button.check:Hide()
        end
        button.fill:Hide()
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", menu, "TOPLEFT", 0, -y)
        button:SetPoint("RIGHT", menu, "RIGHT", 0, 0)
        button:Show()
        y = y + MyLists.MENU_ROW
    end
    for index = #entries + 1, #menu.buttons do
        menu.buttons[index].action = nil
        menu.buttons[index]:Hide()
    end
    menu:SetHeight(y + MyLists.MENU_PAD)
end

-- Opens list `id`'s menu beside `anchor` (its row), `x` from its right
-- edge (-40 by default, clear of a row's buttons).
function View:OpenListMenu(id, anchor, x)
    if self.page == nil or self.state:List(id) == nil then
        return
    end
    if self.listMenu == nil then
        self:BuildListMenu()
    end
    self.menuList = id
    self.listMenu:ClearAllPoints()
    self.listMenu:SetPoint("TOPRIGHT", anchor or self.page, "BOTTOMRIGHT", x or -40, 2)
    self.listMenuCatcher:Show()
    self.listMenu:Show()
    self:ShowListActions()
end

function View:ShowListActions()
    self.listMenu.mode = "actions"
    self.listMenu.nameBox:Hide()
    self:FillListMenu({
        { label = "Rename…", action = function()
            self:ShowRename()
        end },
        { label = "Change category…", action = function()
            self:ShowCategories()
        end },
        { label = "Stop using", action = function()
            local id = self.menuList
            self:CloseListMenu()
            self.state:Unlink(id)
        end },
    })
end

function View:ShowRename()
    local menu = self.listMenu
    menu.mode = "rename"
    local list = self.state:List(self.menuList)
    menu.nameBox:SetText(list ~= nil and list.name or "")
    menu.nameBox:Show()
    menu.nameBox:SetFocus()
    self:FillListMenu({
        { label = "Save", action = function()
            self:SubmitRename()
        end },
    }, MyLists.MENU_PAD * 2 + 28)
end

-- Saves the rename box; an empty name changes nothing and keeps it open.
function View:SubmitRename()
    local menu = self.listMenu
    if menu == nil or self.menuList == nil then
        return false
    end
    if not self.state:RenameList(self.menuList, menu.nameBox:GetText() or "") then
        return false
    end
    self:CloseListMenu()
    if self.editing ~= nil then
        self.editor:Refresh()
    end
    return true
end

-- "Make a copy…": a name box (the name plus " (copy)"); Save makes a copy
-- of the list for this character only, with that name, and opens it.
function View:ShowCopy()
    local menu = self.listMenu
    menu.mode = "copy"
    local list = self.state:List(self.menuList)
    menu.nameBox:SetText(list ~= nil and (list.name .. " (copy)") or "")
    menu.nameBox:Show()
    menu.nameBox:SetFocus()
    self:FillListMenu({
        { label = "Make a copy", action = function()
            self:SubmitCopy()
        end },
    }, MyLists.MENU_PAD * 2 + 28)
end

-- Makes the copy; an empty name changes nothing and keeps the box open.
function View:SubmitCopy()
    local menu = self.listMenu
    if menu == nil or self.menuList == nil then
        return nil
    end
    local name = string.match(menu.nameBox:GetText() or "", "^%s*(.-)%s*$")
    if name == "" then
        return nil
    end
    local copyId = self.state:CopyList(self.menuList)
    if copyId == nil then
        return nil
    end
    self.state:RenameList(copyId, name)
    self:CloseListMenu()
    self:Edit(copyId)
    return copyId
end

-- Every category and subcategory for list `id` in tree order
-- ("Professions › Blacksmithing"), Uncategorized last, the current one
-- checked: { label, action, checked } (also as [1], [2], [3] for the
-- editor's menu). Choosing one moves the list on every character.
function View:CategoryActions(id)
    local list = id ~= nil and self.state:List(id) or nil
    if list == nil then
        return {}
    end
    local current = list.categoryId
    local actions = {}
    local function add(label, categoryId)
        local action = function()
            self:CloseListMenu()
            self.state:SetCategory(id, categoryId)
        end
        local checked = categoryId == current
        table.insert(actions, { label, action, checked, label = label, action = action, checked = checked })
    end
    local categories = self.state:CategoryTree()
    local index
    for index = 1, #categories do
        add(categories[index].label, categories[index].id)
    end
    add(addon.Library.UNCATEGORIZED, nil)
    return actions
end

function View:ShowCategories()
    local menu = self.listMenu
    menu.mode = "category"
    menu.nameBox:Hide()
    self:FillListMenu(self:CategoryActions(self.menuList))
end

function View:CloseListMenu()
    if self.listMenu ~= nil then
        self.listMenu.nameBox:ClearFocus()
        self.listMenu:Hide()
        self.listMenuCatcher:Hide()
    end
    self.menuList = nil
end
