local _, addon = ...

-- The Mission profiles page of the expanded view: a profile editor. A
-- picker at the top chooses the profile being viewed (with "New profile…"),
-- a pencil renames it and a bin deletes it, and the Lists dropdown (the same
-- one the Kit check shows for Custom) ticks the lists it uses. Below, two
-- sections: On Hand (the Carry entries of every ticked list) and Leave
-- Behind (the Limit entries), each grouped under a heading per list, with
-- the My lists editor's row controls. The always-on Universal list and this
-- character's own list come first. Custom isn't here: it's the Kit check's
-- own pick-lists-by-hand choice.
local Theme = addon.Theme
local ListsMenu = addon.ListsMenu
local ListEditing = addon.ListEditing

local MissionProfiles = {
    TITLE = "Mission profiles",
    HINT = "Drop an item on a list's heading to add it · right-click an item for more",
    HELP = "A profile is a saved set of your lists for one kind of trip, like Questing or Crafting.\n\n"
        .. "Pick one at the top, tick the lists it uses, and edit what they ask you to carry (On Hand) or leave behind (Leave Behind).\n\n"
        .. "To use one, choose it from the menu at the top of the Kit check.\n\n"
        .. "Each character has its own profiles.",
    PICKER_WIDTH = 210,
    CHIP_WIDTH = 84,
    MENU_WIDTH = 230,
    MENU_ROW = 28,
    -- The profile dropdown scrolls past this many rows (#79).
    MENU_MAX_ROWS = 10,
    ROW_HEIGHT = 44,
    ROW_GAP = 6,
    SECTION_HEADING = 24,
    SECTION_GAP = 18,
    GROUP_HEADING = 26,
    EMPTY_GROUP = 24,
    SHARED_LINE = 14,
    LIST_WIDTH = 660,
    HIGHLIGHT_SECONDS = 2,
    MESSAGE_SECONDS = 4,
    NO_PROFILES = "No profiles yet. Choose New profile above, then tick the lists it uses.",
    NOTHING = "Nothing here yet.",
    -- Section heading colors (Theme names) and what each section means.
    SECTION_COLORS = { onHand = "gold", leaveBehind = "short" },
    SECTION_INFO = {
        onHand = "On Hand: items this profile has you carry (the Carry entries of its lists).",
        leaveBehind = "Leave Behind: items this profile limits, so extras are left behind (the Limit entries).",
    },
    HINTS = {
        carry = "bring exactly this many",
        limit = "carry at most this many",
    },
    PROBLEMS = {
        ["empty name"] = "Give the profile a name.",
        ["too long"] = "Keep it to 24 letters.",
        taken = "There's already a profile called that.",
    },
}
addon.MissionProfiles = MissionProfiles

local View = {}
View.__index = View

-- options: environment, state (CarryState), itemInfo (ItemInfo),
-- onNewList (function: open the New list dialog), characterName (function
-- -> this character's name)
function MissionProfiles.Create(options)
    local view = setmetatable({
        environment = options.environment,
        state = options.state,
        itemInfo = options.itemInfo,
        onNewList = options.onNewList or function() end,
        onSetStorage = options.onSetStorage,
        characterName = options.characterName or function()
            return ""
        end,
        rows = {},
        groupHeadings = {},
        groupEmpties = {},
        sharedLines = {},
        sectionHeadings = {},
        menuItems = {},
    }, View)
    view.state:OnChange(function()
        view:Refresh()
    end)
    if view.itemInfo ~= nil then
        view.itemInfo:OnLoaded(function()
            view:Refresh()
        end)
    end
    return view
end

function MissionProfiles.ProblemText(reason)
    return MissionProfiles.PROBLEMS[reason] or "That didn't work."
end

function View:CreateFrame(frameType, parent)
    return self.environment.CreateFrame(frameType, nil, parent)
end

local function nameBox(view, parent)
    local box = view:CreateFrame("EditBox", parent)
    box:SetHeight(26)
    box:SetAutoFocus(false)
    box:SetMaxLetters(addon.Profiles.MAX_NAME)
    box:SetTextInsets(8, 8, 0, 0)
    Theme.Font(box, "regular", 12, "text")
    Theme.Fill(box, "input")
    Theme.Border(box, "highlight")
    return box
end

local function iconButton(view, parent, texture, tooltip)
    local button = view:CreateFrame("Button", parent)
    button:SetSize(26, 26)
    button.tooltip = tooltip
    button.icon = Theme.Texture(button, "ARTWORK", texture, "faint")
    button.icon:SetSize(13, 13)
    button.icon:SetPoint("CENTER", button, "CENTER", 0, 0)
    button:SetScript("OnEnter", function()
        button.icon:SetVertexColor(Theme.Color("text"))
        local gameTooltip = view.environment.GameTooltip
        if type(gameTooltip) == "table" and type(gameTooltip.SetOwner) == "function" then
            gameTooltip:SetOwner(button, "ANCHOR_TOP")
            gameTooltip:SetText(tooltip, 1, 1, 1)
            gameTooltip:Show()
        end
    end)
    button:SetScript("OnLeave", function()
        button.icon:SetVertexColor(Theme.Color("faint"))
        addon.ItemTooltip.Hide(view.environment)
    end)
    return button
end

function View:Build(parent)
    local page = self:CreateFrame("Frame", parent)
    page:SetAllPoints(parent)
    -- Closing the window or leaving the page closes its menus (they belong
    -- to UIParent), so none stays open over the game.
    page:SetScript("OnHide", function()
        self:CloseMenus()
    end)
    self.page = page

    self.heading = Theme.Text(page, MissionProfiles.TITLE, "semibold", 17, "text")
    self.heading:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -18)
    self.help = Theme.HelpButton(self:CreateFrame("Button", page), self.environment, MissionProfiles.TITLE,
        MissionProfiles.HELP)
    self.help:SetPoint("LEFT", self.heading, "RIGHT", 6, 0)
    self.hint = Theme.Text(page, MissionProfiles.HINT, "regular", 11, "label")
    self.hint:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 20, 14)
    self.message = Theme.Text(page, "", "regular", 11, "over")
    self.message:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -20, 14)

    self:BuildPicker(page)
    self:BuildNameBoxes(page)
    self:BuildListsChip(page)

    self.rename = iconButton(self, page, Theme.TEXTURES.pencil, "Rename")
    self.rename:SetPoint("LEFT", self.listsChip, "RIGHT", 8, 0)
    self.rename:SetScript("OnClick", function()
        if self.chosen ~= nil then
            self:StartRename(self.chosen)
        end
    end)
    self.delete = iconButton(self, page, Theme.TEXTURES.trash, "Delete profile")
    self.delete:SetPoint("LEFT", self.rename, "RIGHT", 2, 0)
    self.delete:SetScript("OnClick", function()
        if self.chosen ~= nil then
            self:Delete(self.chosen)
        end
    end)
    self.problem = Theme.Text(page, "", "regular", 11, "over")
    self.problem:SetPoint("TOPLEFT", self.picker, "BOTTOMLEFT", 0, -6)

    local scroll = self:CreateFrame("ScrollFrame", page)
    scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -104)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -20, 36)
    local list = self:CreateFrame("Frame", scroll)
    list:SetSize(MissionProfiles.LIST_WIDTH, 1)
    scroll:SetScrollChild(list)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local height = type(scroll.GetHeight) == "function" and scroll:GetHeight() or 0
        local range = math.max(0, (list.contentHeight or 0) - (height or 0))
        local offset = math.max(0, math.min(range,
            (scroll.offset or 0) - delta * (MissionProfiles.ROW_HEIGHT + MissionProfiles.ROW_GAP)))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    self.scroll, self.list = scroll, list
    self.empty = Theme.Text(list, "", "regular", 12, "muted")
    self.empty:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
    self.empty:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    self.empty:SetJustifyH("LEFT")

    self:Reset()
    return page
end

-- The viewed profile's name and a chevron; it opens the profile dropdown.
function View:BuildPicker(page)
    local picker = self:CreateFrame("Button", page)
    picker:SetSize(MissionProfiles.PICKER_WIDTH, 26)
    picker:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -52)
    Theme.Fill(picker, "raised")
    Theme.Border(picker, "border")
    picker.label = Theme.Text(picker, "", "semibold", 12, "text")
    picker.label:SetPoint("LEFT", picker, "LEFT", 10, 0)
    picker.label:SetPoint("RIGHT", picker, "RIGHT", -26, 0)
    picker.label:SetJustifyH("LEFT")
    picker.label:SetWordWrap(false)
    local chevron = Theme.Texture(picker, "ARTWORK", Theme.TEXTURES.chevron, "label")
    chevron:SetSize(10, 10)
    chevron:SetPoint("RIGHT", picker, "RIGHT", -8, 0)
    picker:SetScript("OnClick", function()
        self:ToggleProfileMenu()
    end)
    self.picker = picker
end

-- The rename and new-profile boxes sit over the picker while in use.
function View:BuildNameBoxes(page)
    local rename = nameBox(self, page)
    rename:SetWidth(MissionProfiles.PICKER_WIDTH)
    rename:SetPoint("TOPLEFT", self.picker, "TOPLEFT", 0, 0)
    rename:SetScript("OnEnterPressed", function()
        self:SubmitRename()
    end)
    rename:SetScript("OnEscapePressed", function()
        self:CancelRename()
    end)
    rename:Hide()
    self.renameBox = rename

    local new = nameBox(self, page)
    new:SetWidth(MissionProfiles.PICKER_WIDTH)
    new:SetPoint("TOPLEFT", self.picker, "TOPLEFT", 0, 0)
    new:SetScript("OnEnterPressed", function()
        self:SubmitNew()
    end)
    new:SetScript("OnEscapePressed", function()
        self:CancelNew()
    end)
    new:SetScript("OnTextChanged", function()
        self:Problem("")
        local text = new:GetText()
        if text == nil or text == "" then
            new.placeholder:Show()
        else
            new.placeholder:Hide()
        end
    end)
    new.placeholder = Theme.Text(new, "New profile", "regular", 12, "faint")
    new.placeholder:SetPoint("LEFT", new, "LEFT", 8, 0)
    new:Hide()
    self.newBox = new
end

-- "Lists", a count badge and a chevron: the shared Lists dropdown for the
-- viewed profile.
function View:BuildListsChip(page)
    local chip = self:CreateFrame("Button", page)
    chip:SetSize(MissionProfiles.CHIP_WIDTH, 26)
    chip:SetPoint("LEFT", self.picker, "RIGHT", 6, 0)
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
end

-- The shared Lists dropdown, ticking lists in the viewed profile.
function View:EnsureListsMenu()
    if self.listsMenu == nil then
        self.listsMenu = ListsMenu.Create({
            environment = self.environment,
            groups = function()
                return self:ListGroups()
            end,
            onToggle = function(listId, active)
                if self.chosen ~= nil then
                    self.state:SetChecked(self.chosen, listId, active)
                end
            end,
            onNewList = function()
                self:NewList()
            end,
        })
    end
    return self.listsMenu
end

-- The library groups, each list marked on when the viewed profile ticks it.
function View:ListGroups()
    local groups = self.state:Groups()
    local shown = {}
    local groupIndex
    for groupIndex = 1, #groups do
        local group = groups[groupIndex]
        local copy = {}
        local key
        for key, value in pairs(group) do
            copy[key] = value
        end
        copy.lists = {}
        local index
        for index = 1, #group.lists do
            local entry = group.lists[index]
            table.insert(copy.lists, { id = entry.id, list = entry.list,
                active = self.chosen ~= nil and self.state:IsChecked(self.chosen, entry.id) })
        end
        table.insert(shown, copy)
    end
    return shown
end

-- "New list…": the New list dialog, and the list it makes is ticked in the
-- viewed profile (the window stays on this page).
function View:NewList()
    local profileId = self.chosen
    self.onNewList(function(listId)
        if profileId ~= nil and self.state:Character() ~= nil
            and addon.Profiles.Get(self.state:Character(), profileId) ~= nil
        then
            self.state:SetChecked(profileId, listId, true)
        end
    end)
end

function View:ToggleListsMenu()
    if self.chosen == nil then
        return
    end
    self:CloseProfileMenu()
    self:EnsureListsMenu():Toggle(self.listsChip)
end

function View:OpenListsMenu()
    local menu = self:EnsureListsMenu()
    if not menu:IsShown() then
        menu:Toggle(self.listsChip)
    end
end

-- Back to the profile picked on the Kit check, or the first one.
function View:Reset()
    local selected = self.state:SelectedProfile()
    self.chosen = selected ~= nil and selected.id ~= addon.Profiles.CUSTOM_ID and selected.id or nil
    self.renaming, self.adding = nil, false
    if self.page ~= nil then
        self.renameBox:ClearFocus()
        self.newBox:ClearFocus()
        self:CloseMenus()
        self:Problem("")
        self:Refresh()
    end
end

-- The profile dropdown, the Lists dropdown and the row menu.
function View:CloseMenus()
    self:CloseProfileMenu()
    if self.listsMenu ~= nil then
        self.listsMenu:Close()
    end
    self:CloseMenu()
end

-- The profiles listed here: every one but Custom.
function View:Profiles()
    local profiles = {}
    local all = self.state:Profiles()
    local index
    for index = 1, #all do
        if not all[index].custom then
            table.insert(profiles, all[index])
        end
    end
    return profiles
end

-- The viewed profile; when it's gone, the one picked on the Kit check, else
-- the first. Nil when there are none.
function View:ChosenProfile()
    local profiles = self:Profiles()
    local fallback = profiles[1]
    local index
    for index = 1, #profiles do
        if profiles[index].id == self.chosen then
            return profiles[index]
        end
        if profiles[index].selected then
            fallback = profiles[index]
        end
    end
    self.chosen = fallback and fallback.id or nil
    return fallback
end

-- The lists the viewed profile ticks, as the model wants them: Universal
-- and this character's list first, then every ticked library list.
function View:ProfileLists(chosen)
    local lists = {}
    if chosen == nil then
        return lists
    end
    table.insert(lists, { id = addon.Ignores.UNIVERSAL, name = "Universal",
        entries = self.state:UniversalList().entries, fixed = true })
    local name = self.characterName()
    table.insert(lists, { id = addon.Ignores.CHARACTER,
        name = (name ~= nil and name ~= "") and (name .. "'s list") or "Character list",
        entries = self.state:BaseList().entries, fixed = true })
    local groups = self.state:Groups()
    local groupIndex
    for groupIndex = 1, #groups do
        local index
        for index = 1, #groups[groupIndex].lists do
            local entry = groups[groupIndex].lists[index]
            if self.state:IsChecked(chosen.id, entry.id) then
                table.insert(lists, { id = entry.id, name = entry.list.name, entries = entry.list.items,
                    sharedWith = self.state:SharedWith(entry.id),
                    alsoIn = self.state:AlsoIn(entry.id, chosen.id) })
            end
        end
    end
    return lists
end

function View:Refresh()
    if self.page == nil then
        return
    end
    local chosen = self:ChosenProfile()
    self:RefreshHeader(chosen)
    self:RefreshBody(chosen)
    if self.listsMenu ~= nil then
        self.listsMenu:Refresh()
    end
    if self.profileCatcher ~= nil and self.profileCatcher:IsShown() then
        self:FillProfileMenu()
    end
end

function View:RefreshHeader(chosen)
    self.picker.label:SetText(chosen ~= nil and chosen.name or "No profile yet")
    local editing = self.adding or self.renaming ~= nil
    if self.adding then
        self.newBox:Show()
        self.renameBox:Hide()
        self.picker:Hide()
        local text = self.newBox:GetText()
        if text == nil or text == "" then
            self.newBox.placeholder:Show()
        else
            self.newBox.placeholder:Hide()
        end
    elseif self.renaming ~= nil and chosen ~= nil and chosen.id == self.renaming then
        self.renameBox:Show()
        self.newBox:Hide()
        self.picker:Hide()
    else
        self.renaming = nil
        editing = false
        self.newBox:Hide()
        self.renameBox:Hide()
        self.picker:Show()
    end
    if chosen ~= nil and not editing then
        self.listsChip:Show()
        self.rename:Show()
        self.delete:Show()
    else
        self.listsChip:Hide()
        self.rename:Hide()
        self.delete:Hide()
    end
    local count = 0
    if chosen ~= nil then
        local groups = self.state:Groups()
        local groupIndex
        for groupIndex = 1, #groups do
            local index
            for index = 1, #groups[groupIndex].lists do
                if self.state:IsChecked(chosen.id, groups[groupIndex].lists[index].id) then
                    count = count + 1
                end
            end
        end
    end
    local badge = self.listsChip.badge
    badge.count:SetText(tostring(count))
    if count > 0 then
        badge.fill:SetVertexColor(Theme.Color("badgeGold"))
        badge.count:SetTextColor(Theme.Color("badgeText"))
    else
        badge.fill:SetVertexColor(Theme.Color("raised"))
        badge.count:SetTextColor(Theme.Color("label"))
    end
end

-- A list's heading in a section: a strip that takes drops from the bags.
function View:GroupHeading(index)
    local heading = self.groupHeadings[index]
    if heading == nil then
        heading = self:CreateFrame("Button", self.list)
        heading:SetHeight(MissionProfiles.GROUP_HEADING)
        heading:RegisterForClicks("LeftButtonUp")
        heading.text = Theme.Text(heading, "", "semibold", 12, "text")
        heading.text:SetPoint("LEFT", heading, "LEFT", 0, 0)
        heading.text:SetJustifyH("LEFT")
        heading:SetScript("OnClick", function()
            self:DropOnGroup(heading.listId, heading.sectionKey)
        end)
        heading:SetScript("OnReceiveDrag", function()
            self:DropOnGroup(heading.listId, heading.sectionKey)
        end)
        self.groupHeadings[index] = heading
    end
    return heading
end

-- A dim line in the list's empty space.
function View:TextLine(pool, index, text, color, size)
    local line = pool[index]
    if line == nil then
        line = Theme.Text(self.list, "", "regular", size or 11, color or "label")
        pool[index] = line
    end
    line:SetText(text)
    return line
end

function View:RefreshBody(chosen)
    local list = self.list
    local sections = addon.ProfileEditorModel.Build(self:ProfileLists(chosen))
    local y, rowIndex, groupIndex, emptyIndex, sharedIndex = 0, 1, 1, 1, 1
    local sectionIndex
    for sectionIndex = 1, #sections do
        local section = sections[sectionIndex]
        local heading = self.sectionHeadings[sectionIndex]
        if heading == nil then
            heading = {
                title = Theme.Text(list, "", "semibold", 12, "label"),
                hint = Theme.Text(list, MissionProfiles.HINTS[section.mode], "regular", 11, "label"),
            }
            heading.info = addon.KitCheck.IconButton(self, list, addon.KitCheck.INFO_ICON)
            heading.info:ClearAllPoints()
            heading.info:SetPoint("LEFT", heading.title, "RIGHT", 6, 0)
            heading.info.lines = { MissionProfiles.SECTION_INFO[section.key] }
            heading.info:Show()
            heading.hint:SetPoint("LEFT", heading.info, "RIGHT", 8, 0)
            self.sectionHeadings[sectionIndex] = heading
        end
        if chosen == nil then
            heading.title:Hide()
            heading.info:Hide()
            heading.hint:Hide()
        else
            if y > 0 then
                y = y + MissionProfiles.SECTION_GAP
            end
            heading.title:SetText(string.upper(section.title) .. " · " .. section.count
                .. (section.count == 1 and " item" or " items"))
            heading.title:SetTextColor(Theme.Color(MissionProfiles.SECTION_COLORS[section.key] or "label"))
            heading.info:Show()
            heading.title:ClearAllPoints()
            heading.title:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
            heading.title:Show()
            heading.hint:Show()
            y = y + MissionProfiles.SECTION_HEADING
            local index
            for index = 1, #section.groups do
                local group = section.groups[index]
                local label = self:GroupHeading(groupIndex)
                label.text:SetText(group.name)
                label:ClearAllPoints()
                label:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
                label:SetPoint("RIGHT", list, "RIGHT", 0, 0)
                label:Show()
                label.listId, label.sectionKey = group.id, section.key
                groupIndex = groupIndex + 1
                y = y + MissionProfiles.GROUP_HEADING
                if group.shared ~= nil then
                    local line = self:TextLine(self.sharedLines, sharedIndex, group.shared, "faint")
                    line:ClearAllPoints()
                    line:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -(y - 4))
                    line:Show()
                    sharedIndex = sharedIndex + 1
                    y = y + MissionProfiles.SHARED_LINE
                end
                if #group.entries == 0 then
                    local empty = self:TextLine(self.groupEmpties, emptyIndex, MissionProfiles.NOTHING, "faint")
                    empty:ClearAllPoints()
                    empty:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -y)
                    empty:Show()
                    emptyIndex = emptyIndex + 1
                    y = y + MissionProfiles.EMPTY_GROUP
                end
                local entryIndex
                for entryIndex = 1, #group.entries do
                    local row = self:Row(rowIndex)
                    self:FillRow(row, group.id, group.entries[entryIndex])
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
                    row:SetPoint("RIGHT", list, "RIGHT", 0, 0)
                    row:Show()
                    y = y + MissionProfiles.ROW_HEIGHT + MissionProfiles.ROW_GAP
                    rowIndex = rowIndex + 1
                end
            end
        end
    end
    local index
    for index = rowIndex, #self.rows do
        self.rows[index].itemID, self.rows[index].listId = nil, nil
        self.rows[index]:Hide()
    end
    for index = groupIndex, #self.groupHeadings do
        self.groupHeadings[index].listId = nil
        self.groupHeadings[index]:Hide()
    end
    for index = emptyIndex, #self.groupEmpties do
        self.groupEmpties[index]:Hide()
    end
    for index = sharedIndex, #self.sharedLines do
        self.sharedLines[index]:Hide()
    end
    if chosen == nil then
        self.empty:SetText(MissionProfiles.NO_PROFILES)
        self.empty:Show()
    else
        self.empty:Hide()
    end
    self.list.contentHeight = y
    self.list:SetHeight(math.max(1, y))
    local height = type(self.scroll.GetHeight) == "function" and self.scroll:GetHeight() or nil
    Theme.ClampScroll(self.scroll, y, tonumber(height) or 0)
end

-- The editor (EditableList) for the list a row belongs to.
function View:EditorFor(listId)
    return self.state:EditorFor(listId)
end

function View:Entries(listId)
    local editor = self:EditorFor(listId)
    return editor ~= nil and editor.entries or {}
end

-- Saves what's in a count box, or puts the saved count back.
function View:CommitCount(row)
    local editor = row.listId ~= nil and self:EditorFor(row.listId) or nil
    if row.itemID == nil or editor == nil or ListEditing.Find(editor.entries, row.itemID) == nil then
        return
    end
    if not editor:SetCount(row.itemID, row.countBox:GetText()) then
        local index = ListEditing.Find(editor.entries, row.itemID)
        row.countBox:SetText(tostring(editor.entries[index].count))
    end
end

function View:StepCount(row, delta)
    local editor = row.listId ~= nil and self:EditorFor(row.listId) or nil
    local index = editor ~= nil and row.itemID ~= nil and ListEditing.Find(editor.entries, row.itemID) or nil
    if index == nil then
        return
    end
    local entry = editor.entries[index]
    local current = ListEditing.ParseCount(row.countBox:GetText()) or entry.count
    local count = ListEditing.StepCount(current, delta, entry.mode)
    row.countBox:SetText(tostring(count))
    if count ~= entry.count then
        editor:SetCount(row.itemID, count)
    end
end

function View:SetMode(row, mode)
    local editor = row.listId ~= nil and self:EditorFor(row.listId) or nil
    if editor ~= nil and row.itemID ~= nil then
        editor:SetMode(row.itemID, mode)
    end
end

function View:Remove(row)
    local editor = row.listId ~= nil and self:EditorFor(row.listId) or nil
    if editor ~= nil and row.itemID ~= nil then
        editor:Remove(row.itemID)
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

function View:After(seconds, fn)
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(seconds, fn)
    end
end

function View:Message(text)
    self.messageSerial = (self.messageSerial or 0) + 1
    local serial = self.messageSerial
    self.message:SetText(text or "")
    if text ~= nil and text ~= "" then
        self:After(MissionProfiles.MESSAGE_SECONDS, function()
            if self.messageSerial == serial then
                self.message:SetText("")
            end
        end)
    end
end

-- Picks out the row of `itemID` on list `listId` for a moment.
function View:Highlight(listId, itemID)
    local mark = { listId = listId, itemID = itemID }
    self.highlighted = mark
    self:Refresh()
    self:After(MissionProfiles.HIGHLIGHT_SECONDS, function()
        if self.highlighted == mark then
            self.highlighted = nil
            self:Refresh()
        end
    end)
end

-- The name of a list shown here (for messages).
function View:ListName(listId)
    local lists = self:ProfileLists(self:ChosenProfile())
    local index
    for index = 1, #lists do
        if lists[index].id == listId then
            return lists[index].name
        end
    end
    return "that list"
end

-- An item dropped from the bags on a list's heading (or a row of it): it's
-- added to that list, as a Carry entry under On Hand or a Limit entry under
-- Leave Behind. One already on the list is picked out instead, as in My
-- lists. Returns whether there was an item to take.
function View:DropOnGroup(listId, sectionKey)
    local itemID = self:CursorItem()
    if itemID == nil then
        return false
    end
    if type(self.environment.ClearCursor) == "function" then
        pcall(self.environment.ClearCursor)
    end
    local editor = listId ~= nil and self:EditorFor(listId) or nil
    local mode = addon.ProfileEditorModel.DropMode(sectionKey)
    if editor == nil or mode == nil then
        return true
    end
    local ok, reason = editor:Add(itemID)
    if ok then
        if mode == "limit" then
            editor:SetMode(itemID, "limit")
        end
        self:Message("")
    elseif reason == "duplicate" then
        self:Message("Already on " .. self:ListName(listId) .. ".")
        self:Highlight(listId, itemID)
    end
    return true
end

-- One item row: icon, name, a dim tag for its routes, the count box, the
-- Carry/Limit switch and the bin; right-click for more.
function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Frame", self.list)
    row:SetHeight(MissionProfiles.ROW_HEIGHT)
    Theme.Fill(row, "surface")
    row:EnableMouse(true)
    row:SetScript("OnMouseUp", function(_, mouseButton)
        if mouseButton == "RightButton" then
            self:OpenRowMenu(row)
        else
            self:DropOnRow(row)
        end
    end)
    row:SetScript("OnReceiveDrag", function()
        self:DropOnRow(row)
    end)
    row.edges = Theme.Border(row, "divider")

    local iconHolder = self:CreateFrame("Button", row)
    iconHolder:SetSize(30, 30)
    iconHolder:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.icon = iconHolder:CreateTexture(nil, "ARTWORK")
    row.icon:SetAllPoints(iconHolder)
    iconHolder:SetScript("OnEnter", function()
        addon.ItemTooltip.Show(self.environment, iconHolder, row.itemID)
    end)
    iconHolder:SetScript("OnLeave", function()
        addon.ItemTooltip.Hide(self.environment)
    end)
    iconHolder:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    iconHolder:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            self:OpenRowMenu(row)
        else
            self:DropOnRow(row)
        end
    end)
    iconHolder:SetScript("OnReceiveDrag", function()
        self:DropOnRow(row)
    end)

    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("LEFT", iconHolder, "RIGHT", 10, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.routes = Theme.Text(row, "", "regular", 11, "label")
    row.routes:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.routes:SetJustifyH("LEFT")
    row.routes:SetWordWrap(false)
    row.routes:Hide()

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
        self:Remove(row)
    end)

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
        addon.ItemTooltip.Hide(self.environment)
    end)
    modeButton:SetScript("OnClick", function()
        self:SetMode(row, row.mode == "limit" and "carry" or "limit")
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
    countBox:EnableMouseWheel(true)
    countBox:SetScript("OnMouseWheel", function(_, delta)
        self:StepCount(row, delta)
    end)
    countBox:SetScript("OnEditFocusLost", function()
        self:CommitCount(row)
    end)
    countBox:SetScript("OnEscapePressed", function()
        local entries = self:Entries(row.listId)
        local at = ListEditing.Find(entries, row.itemID)
        if at ~= nil then
            countBox:SetText(tostring(entries[at].count))
        end
        countBox:ClearFocus()
    end)
    row.countBox = countBox
    row.plus = Theme.Text(row, "+", "semibold", 13, "soft")
    row.plus:SetPoint("LEFT", countBox, "RIGHT", 3, 0)
    row.plus:Hide()

    self.rows[index] = row
    return row
end

function View:FillRow(row, listId, entry)
    local itemName, icon = "", nil
    if self.itemInfo ~= nil then
        itemName, icon = self.itemInfo:Get(entry.itemID)
    end
    row.listId, row.itemID, row.mode = listId, entry.itemID, entry.mode == "limit" and "limit" or "carry"
    row.icon:SetTexture(icon)
    if row.mode == "limit" then
        row.modeButton.icon:SetTexture(Theme.TEXTURES.carry)
        row.modeButton.tooltip = "Move to Carry"
    else
        row.modeButton.icon:SetTexture(Theme.TEXTURES.limit)
        row.modeButton.tooltip = "Move to Limit (Never)"
    end
    row.name:SetText(itemName)
    local routeTag, forgotten = addon.RowRoutes.Tag(self.state:Routes(entry.itemID))
    local routeWidth = 0
    row.tag:ClearAllPoints()
    if routeTag ~= nil then
        row.routes:SetText(routeTag)
        row.routes:SetTextColor(Theme.Color(forgotten and "faint" or "label"))
        row.routes:Show()
        local measured = row.routes:GetStringWidth()
        measured = math.min(type(measured) == "number" and measured or 0, addon.BaseEditor.NAME_WIDTH - 120)
        row.routes:SetWidth(measured + 2)
        routeWidth = measured + 8
        row.tag:SetPoint("LEFT", row.routes, "RIGHT", 8, 0)
    else
        row.routes:SetText("")
        row.routes:Hide()
        row.tag:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    end
    local nameLimit = math.max(120, addon.BaseEditor.NAME_WIDTH - routeWidth)
    local width = row.name:GetStringWidth()
    row.name:SetWidth(math.min(type(width) == "number" and width + 2 or nameLimit, nameLimit))
    if not row.countBox:HasFocus() then
        row.countBox:SetText(tostring(entry.count))
    end
    local edge = (self.highlighted ~= nil and self.highlighted.listId == listId
        and self.highlighted.itemID == entry.itemID) and "highlight" or "divider"
    local side
    for side = 1, #row.edges do
        row.edges[side]:SetVertexColor(Theme.Color(edge))
    end
    row.allowExtras = row.mode ~= "limit" and entry.allowExtras == true
    if row.allowExtras then
        row.plus:Show()
    else
        row.plus:Hide()
    end
    if row.mode == "limit" and entry.count == 0 then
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
end

-- The right-click menu: the row's actions, as in the My lists editor.
function View:RowActions(row)
    local itemID, listId = row.itemID, row.listId
    local actions = {}
    if row.mode ~= "limit" then
        local allow = not row.allowExtras
        table.insert(actions, { "Allow extras", function()
            local editor = self:EditorFor(listId)
            if editor ~= nil then
                editor:SetAllowExtras(itemID, allow)
            end
        end, row.allowExtras })
    end
    if row.mode == "limit" then
        table.insert(actions, { "Move to Carry", function()
            self:SetMode(row, "carry")
        end })
    else
        table.insert(actions, { "Move to Limit", function()
            self:SetMode(row, "limit")
        end })
    end
    if row.mode ~= "limit" then
        table.insert(actions, { addon.RowRoutes.SOURCE_MENU .. " ›", nil, submenu = function()
            local _, _, characters = self.state:RouteCharacters()
            return addon.RouteMenus.Source(self.state:SourceChoice(itemID), characters,
                function(kind, key, name)
                    self.state:SetSource(itemID, kind, key, name)
                end)
        end })
    end
    table.insert(actions, { addon.RowRoutes.DISPOSITION_MENU .. " ›", nil, submenu = function()
        local _, _, characters = self.state:RouteCharacters()
        return addon.RouteMenus.Action(self.state:ActionChoice(itemID), characters, function(kind, key, name)
            self.state:SetAction(itemID, kind, key, name)
        end)
    end })
    if self.onSetStorage ~= nil then
        table.insert(actions, { addon.KitCheck.SET_STORAGE, function()
            self.onSetStorage(itemID)
        end })
    end
    table.insert(actions, { "Remove", function()
        self:Remove({ listId = listId, itemID = itemID })
    end })
    return actions
end

-- Dropped on a row: the same as on its list's heading, in its section.
function View:DropOnRow(row)
    if row.listId == nil then
        return false
    end
    return self:DropOnGroup(row.listId, addon.ProfileEditorModel.SectionOf(row.mode))
end

function View:OpenRowMenu(row)
    if row.itemID == nil then
        return
    end
    self:ShowMenu(self:RowActions(row), row)
end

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
    menu:SetSize(addon.BaseEditor.MENU_WIDTH, 1)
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
        item = self:CreateFrame("Button", menu)
        item:SetHeight(26)
        item:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4 - (index - 1) * 26)
        item:SetPoint("RIGHT", menu, "RIGHT", -4, 0)
        item.fill = Theme.Fill(item, "selected")
        item.fill:Hide()
        item.check = Theme.Texture(item, "ARTWORK", Theme.TEXTURES.check, "text")
        item.check:SetSize(12, 12)
        item.check:SetPoint("RIGHT", item, "RIGHT", -8, 0)
        item.label = Theme.Text(item, "", "regular", 12, "text")
        item.label:SetPoint("LEFT", item, "LEFT", 10, 0)
        item:SetScript("OnEnter", function()
            item.fill:Show()
        end)
        item:SetScript("OnLeave", function()
            item.fill:Hide()
        end)
        item:SetScript("OnClick", function()
            if item.submenu ~= nil then
                self:ShowMenu(item.submenu(), nil, true)
                return
            end
            local action = item.action
            self:CloseMenu()
            if action ~= nil then
                action()
            end
        end)
        menu.items[index] = item
    end
    return item
end

-- Opens the menu with `actions` by the cursor, or by `anchor`. An action
-- with a `submenu` (function -> actions) opens those in its place.
function View:ShowMenu(actions, anchor, inPlace)
    if self.menu == nil then
        self:BuildMenu()
    end
    local index
    for index = 1, #actions do
        local item = self:MenuItem(index)
        item.label:SetText(actions[index][1])
        item.action = actions[index][2]
        item.submenu = actions[index].submenu
        item.checked = actions[index][3] == true
        if item.checked then
            item.check:Show()
        else
            item.check:Hide()
        end
        item:Show()
    end
    for index = #actions + 1, #self.menu.items do
        self.menu.items[index].action = nil
        self.menu.items[index].submenu = nil
        self.menu.items[index]:Hide()
    end
    self.menu:SetHeight(#actions * 26 + 8)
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
    if self.menuCatcher ~= nil then
        self.menuCatcher:Hide()
    end
end

-- The profile dropdown: this character's profiles but Custom, then
-- "New profile…".
function View:BuildProfileMenu()
    local environment = self.environment
    local catcher = self:CreateFrame("Button", environment.UIParent)
    catcher:SetAllPoints(environment.UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    catcher:SetScript("OnClick", function()
        self:CloseProfileMenu()
    end)
    catcher:Hide()
    local menu = self:CreateFrame("Frame", catcher)
    menu:SetWidth(MissionProfiles.MENU_WIDTH)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    menu:EnableKeyboard(true)
    menu:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then
            self:CloseProfileMenu()
        end
    end)
    Theme.Fill(menu, "menu")
    Theme.Border(menu, "iconEdge")
    menu.scroll = Theme.Scroller(function(kind, parent)
        return self:CreateFrame(kind, parent)
    end, menu, MissionProfiles.MENU_WIDTH - 12, MissionProfiles.MENU_ROW)
    menu.scroll:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -6)
    menu.scroll:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
    menu.newProfile = self:MenuRow(menu.scroll.content)
    menu.newProfile.label:SetText("New profile…")
    menu.newProfile.plus = Theme.Texture(menu.newProfile, "ARTWORK", Theme.TEXTURES.plus, "soft")
    menu.newProfile.plus:SetSize(14, 14)
    menu.newProfile.plus:SetPoint("LEFT", menu.newProfile, "LEFT", 8, 0)
    menu.newProfile.label:ClearAllPoints()
    menu.newProfile.label:SetPoint("LEFT", menu.newProfile.plus, "RIGHT", 10, 0)
    menu.newProfile.check:Hide()
    menu.newProfile:SetScript("OnClick", function()
        self:CloseProfileMenu()
        self:StartNew()
    end)
    self.profileMenu, self.profileCatcher = menu, catcher
end

function View:MenuRow(parent)
    local item = self:CreateFrame("Button", parent)
    item:SetHeight(MissionProfiles.MENU_ROW)
    item.fill = Theme.Fill(item, "selected")
    item.fill:Hide()
    item:SetScript("OnEnter", function()
        item.fill:Show()
    end)
    item:SetScript("OnLeave", function()
        item.fill:Hide()
    end)
    item.label = Theme.Text(item, "", "regular", 12, "text")
    item.label:SetPoint("LEFT", item, "LEFT", 10, 0)
    item.label:SetPoint("RIGHT", item, "RIGHT", -28, 0)
    item.label:SetJustifyH("LEFT")
    item.label:SetWordWrap(false)
    item.check = Theme.Texture(item, "ARTWORK", Theme.TEXTURES.check, "soft")
    item.check:SetSize(12, 12)
    item.check:SetPoint("RIGHT", item, "RIGHT", -8, 0)
    return item
end

function View:FillProfileMenu()
    local menu = self.profileMenu
    local profiles = self:Profiles()
    local content = menu.scroll.content
    local y = 0
    local index
    for index = 1, #profiles do
        local item = menu.scroll.items and menu.scroll.items[index]
        menu.scroll.items = menu.scroll.items or {}
        if item == nil then
            item = self:MenuRow(content)
            item:SetScript("OnClick", function()
                if item.profileId ~= nil then
                    self:CloseProfileMenu()
                    self:Choose(item.profileId)
                end
            end)
            menu.scroll.items[index] = item
            self.menuItems[index] = item
        end
        item.profileId = profiles[index].id
        item.label:SetText(profiles[index].name)
        if profiles[index].id == self.chosen then
            item.check:Show()
        else
            item.check:Hide()
        end
        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        item:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        item:Show()
        y = y + MissionProfiles.MENU_ROW
    end
    local items = menu.scroll.items or {}
    for index = #profiles + 1, #items do
        items[index].profileId = nil
        items[index]:Hide()
    end
    menu.newProfile:ClearAllPoints()
    menu.newProfile:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    menu.newProfile:SetPoint("RIGHT", content, "RIGHT", 0, 0)
    y = y + MissionProfiles.MENU_ROW
    local view = Theme.FitScroll(menu.scroll, y, MissionProfiles.MENU_MAX_ROWS * MissionProfiles.MENU_ROW)
    menu:SetHeight(view + 12)
end

function View:ToggleProfileMenu()
    if self.profileCatcher ~= nil and self.profileCatcher:IsShown() then
        self:CloseProfileMenu()
        return
    end
    if self.listsMenu ~= nil then
        self.listsMenu:Close()
    end
    if self.profileMenu == nil then
        self:BuildProfileMenu()
    end
    self:FillProfileMenu()
    self.profileMenu:ClearAllPoints()
    self.profileMenu:SetPoint("TOPLEFT", self.picker, "BOTTOMLEFT", 0, -4)
    self.profileCatcher:Show()
end

function View:CloseProfileMenu()
    if self.profileCatcher ~= nil then
        self.profileCatcher:Hide()
    end
end

-- Views profile `id` (doesn't pick it on the Kit check).
function View:Choose(id)
    self.chosen = id
    self.renaming, self.adding = nil, false
    self:Problem("")
    self:Refresh()
end

function View:Problem(text)
    if self.problem ~= nil then
        self.problem:SetText(text or "")
    end
end

function View:StartNew()
    self:CancelRename()
    self.adding = true
    self.newBox:SetText("")
    self:Problem("")
    self:Refresh()
    self.newBox:SetFocus()
end

-- Enter in the new box: makes a blank profile, views it, and opens the
-- Lists dropdown to tick its lists.
function View:SubmitNew()
    local id, reason = self.state:CreateProfile(self.newBox:GetText() or "")
    if id == nil then
        self:Problem(MissionProfiles.ProblemText(reason))
        return nil
    end
    self.chosen = id
    self:CancelNew()
    self:OpenListsMenu()
    return id
end

function View:CancelNew()
    self.adding = false
    if self.newBox ~= nil then
        self.newBox:SetText("")
        self.newBox:ClearFocus()
    end
    self:Problem("")
    self:Refresh()
end

function View:StartRename(id)
    local character = self.state:Character()
    local profile = character ~= nil and addon.Profiles.Get(character, id) or nil
    if profile == nil or id == addon.Profiles.CUSTOM_ID then
        return
    end
    self.adding = false
    self.renaming = id
    self.chosen = id
    self.renameBox:SetText(profile.name)
    self:Problem("")
    self:Refresh()
    self.renameBox:SetFocus()
end

function View:SubmitRename()
    if self.renaming == nil then
        return false
    end
    local ok, reason = self.state:RenameProfile(self.renaming, self.renameBox:GetText() or "")
    if not ok then
        self:Problem(MissionProfiles.ProblemText(reason))
        return false
    end
    self:CancelRename()
    return true
end

function View:CancelRename()
    self.renaming = nil
    if self.renameBox ~= nil then
        self.renameBox:ClearFocus()
        self.renameBox:Hide()
    end
    self:Problem("")
    self:Refresh()
end

-- The bin: asks first. Its lists stay; only the profile goes.
function View:Delete(id)
    local character = self.state:Character()
    local profile = character ~= nil and addon.Profiles.Get(character, id) or nil
    if profile == nil or id == addon.Profiles.CUSTOM_ID then
        return
    end
    if self.confirm == nil then
        self:BuildConfirm()
    end
    self.confirm.profileId = id
    self.confirm.title:SetText("Delete " .. profile.name .. "?")
    local selected = self.state:SelectedProfile()
    self.confirm.body:SetText("Your lists stay as they are."
        .. ((selected ~= nil and selected.id == id) and " The Kit check goes back to Custom." or ""))
    self.confirm:Show()
end

function View:BuildConfirm()
    local confirm = self:CreateFrame("Frame", self.page)
    confirm:SetSize(340, 124)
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
    local function button(label, x)
        local b = self:CreateFrame("Button", confirm)
        b:SetSize(84, 28)
        b:SetPoint("BOTTOMRIGHT", confirm, "BOTTOMRIGHT", x, 14)
        b.label = Theme.Text(b, label, "semibold", 12, "text")
        b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
        return b
    end
    confirm.ok = button("Delete", -14)
    Theme.Primary(confirm.ok, confirm.ok.label)
    confirm.cancel = button("Cancel", -104)
    Theme.Fill(confirm.cancel, "raised")
    confirm.ok:SetScript("OnClick", function()
        confirm:Hide()
        if confirm.profileId ~= nil then
            self.state:DeleteProfile(confirm.profileId)
        end
        confirm.profileId = nil
    end)
    confirm.cancel:SetScript("OnClick", function()
        confirm.profileId = nil
        confirm:Hide()
    end)
    confirm:Hide()
    self.confirm = confirm
end
