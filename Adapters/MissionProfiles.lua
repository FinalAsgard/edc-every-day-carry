local _, addon = ...

-- The Mission profiles page of the expanded view: this character's
-- profiles on the left (New, and a pencil and bin on each), and
-- on the right the chosen profile's plan: every linked list under its
-- category heading, each with a checkbox. Checked lists are on while that
-- profile is picked on the Kit check; unchecked ones are grayed out.
-- Custom isn't listed here: it's the Kit check's own pick-lists-by-hand
-- choice, set from its Lists dropdown.
local Theme = addon.Theme

local MissionProfiles = {
    TITLE = "Mission profiles",
    HINT = "Pick a profile on the Kit check. Its checked lists are on while it's picked.",
    HELP = "A profile is a saved set of your lists for one kind of trip, like Questing or Crafting.\n\n"
        .. "To use one, choose it from the menu at the top of the Kit check. Its checked lists are added to your Base loadout.\n\n"
        .. "Each character has its own profiles.",
    PROFILE_WIDTH = 210,
    PROFILE_ROW = 32,
    -- The profile column scrolls past this height (#79): about 10 profiles
    -- and New profile.
    PROFILE_MAX_HEIGHT = 380,
    LIST_ROW = 32,
    HEADING = 24,
    GROUP_GAP = 8,
    EMPTY = "No lists yet. Make one on My lists, then check it here.",
    NO_PROFILES = "No profiles yet. Make one with New profile, then check the lists it uses.",
    PROBLEMS = {
        ["empty name"] = "Give the profile a name.",
        ["too long"] = "Keep it to 24 letters.",
        taken = "There's already a profile called that.",
    },
}
addon.MissionProfiles = MissionProfiles

local View = {}
View.__index = View

-- options: environment, state (CarryState)
function MissionProfiles.Create(options)
    local view = setmetatable({
        environment = options.environment,
        state = options.state,
        profileRows = {},
        listRows = {},
        headings = {},
    }, View)
    view.state:OnChange(function()
        view:Refresh()
    end)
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
    button:SetSize(22, 22)
    button.tooltip = tooltip
    button.icon = Theme.Texture(button, "ARTWORK", texture, "faint")
    button.icon:SetSize(12, 12)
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
    self.page = page

    self.heading = Theme.Text(page, MissionProfiles.TITLE, "semibold", 17, "text")
    self.heading:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -18)
    self.help = Theme.HelpButton(self:CreateFrame("Button", page), self.environment, MissionProfiles.TITLE,
        MissionProfiles.HELP)
    self.help:SetPoint("LEFT", self.heading, "RIGHT", 6, 0)
    self.hint = Theme.Text(page, MissionProfiles.HINT, "regular", 11, "label")
    self.hint:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 20, 14)

    -- Left: the profiles.
    local profiles = self:CreateFrame("Frame", page)
    profiles:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -56)
    profiles:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 20, 36)
    profiles:SetWidth(MissionProfiles.PROFILE_WIDTH)
    self.profiles = profiles
    -- The rows, the name boxes and New profile scroll together.
    local column = Theme.Scroller(function(kind, parent)
        return self:CreateFrame(kind, parent)
    end, profiles, MissionProfiles.PROFILE_WIDTH, MissionProfiles.PROFILE_ROW + 2)
    column:SetPoint("TOPLEFT", profiles, "TOPLEFT", 0, 0)
    column:SetPoint("RIGHT", profiles, "RIGHT", 0, 0)
    self.profileScroll = column
    local content = column.content

    local rename = nameBox(self, content)
    rename:SetScript("OnEnterPressed", function()
        self:SubmitRename()
    end)
    rename:SetScript("OnEscapePressed", function()
        self:CancelRename()
    end)
    rename:Hide()
    self.renameBox = rename

    local new = nameBox(self, content)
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

    local newButton = self:CreateFrame("Button", content)
    newButton:SetHeight(30)
    Theme.Fill(newButton, "raised")
    Theme.Border(newButton, "dash")
    local plus = Theme.Texture(newButton, "ARTWORK", Theme.TEXTURES.plus, "text")
    plus:SetSize(13, 13)
    plus:SetPoint("LEFT", newButton, "LEFT", 12, 0)
    newButton.label = Theme.Text(newButton, "New profile", "semibold", 12, "text")
    newButton.label:SetPoint("LEFT", plus, "RIGHT", 6, 0)
    newButton:SetScript("OnClick", function()
        self:StartNew()
    end)
    self.newButton = newButton
    self.problem = Theme.Text(profiles, "", "regular", 11, "over")

    local divider = Theme.Texture(page, "BORDER", nil, "divider")
    divider:SetWidth(1)
    divider:SetPoint("TOPLEFT", profiles, "TOPRIGHT", 14, 0)
    divider:SetPoint("BOTTOMLEFT", profiles, "BOTTOMRIGHT", 14, 0)

    -- Right: the chosen profile's lists.
    self.planTitle = Theme.Text(page, "", "semibold", 12, "label")
    self.planTitle:SetPoint("TOPLEFT", profiles, "TOPRIGHT", 30, 0)
    local scroll = self:CreateFrame("ScrollFrame", page)
    scroll:SetPoint("TOPLEFT", profiles, "TOPRIGHT", 30, -24)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -20, 36)
    local list = self:CreateFrame("Frame", scroll)
    list:SetSize(420, 1)
    scroll:SetScrollChild(list)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local height = type(scroll.GetHeight) == "function" and scroll:GetHeight() or 0
        local range = math.max(0, (list.contentHeight or 0) - (height or 0))
        local offset = math.max(0, math.min(range, (scroll.offset or 0) - delta * MissionProfiles.LIST_ROW))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    self.scroll, self.list = scroll, list
    self.empty = Theme.Text(list, MissionProfiles.EMPTY, "regular", 12, "muted")
    self.empty:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
    self.empty:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    self.empty:SetJustifyH("LEFT")

    self:Reset()
    return page
end

-- The side panel's button: back to the profile picked on the Kit check.
function View:Reset()
    local selected = self.state:SelectedProfile()
    self.chosen = selected ~= nil and selected.id ~= addon.Profiles.CUSTOM_ID and selected.id or nil
    self.renaming, self.adding = nil, false
    self.revealed = nil
    if self.page ~= nil then
        self.renameBox:ClearFocus()
        self.newBox:ClearFocus()
        self:Problem("")
        self:Refresh()
    end
end

-- A profile row: its name, "On the Kit check" when it's picked there, and
-- a pencil and a bin (not on Custom).
function View:ProfileRow(index)
    local row = self.profileRows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Button", self.profileScroll.content)
    row:SetHeight(MissionProfiles.PROFILE_ROW)
    row.fill = Theme.Fill(row, "selected")
    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("LEFT", row, "LEFT", 10, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -56, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.picked = Theme.Texture(row, "ARTWORK", Theme.TEXTURES.check, "soft")
    row.picked:SetSize(10, 10)
    row.delete = iconButton(self, row, Theme.TEXTURES.trash, "Delete profile")
    row.delete:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.delete:SetScript("OnClick", function()
        if row.profileId ~= nil then
            self:Delete(row.profileId)
        end
    end)
    row.rename = iconButton(self, row, Theme.TEXTURES.pencil, "Rename")
    row.rename:SetPoint("RIGHT", row.delete, "LEFT", -2, 0)
    row.rename:SetScript("OnClick", function()
        if row.profileId ~= nil then
            self:StartRename(row.profileId)
        end
    end)
    row:SetScript("OnClick", function()
        if row.profileId ~= nil then
            self:Choose(row.profileId)
        end
    end)
    self.profileRows[index] = row
    return row
end

-- A list row: a checkbox, the name and its item count.
function View:ListRow(index)
    local row = self.listRows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Button", self.list)
    row:SetHeight(MissionProfiles.LIST_ROW)
    row.hover = Theme.Fill(row, "selected")
    row.hover:Hide()
    row:SetScript("OnEnter", function()
        row.hover:Show()
    end)
    row:SetScript("OnLeave", function()
        row.hover:Hide()
    end)
    local box = self:CreateFrame("Frame", row)
    box:SetSize(16, 16)
    box:SetPoint("LEFT", row, "LEFT", 8, 0)
    box.fill = Theme.Fill(box, "input")
    box.edges = Theme.Border(box, "highlight")
    box.check = Theme.Texture(box, "ARTWORK", Theme.TEXTURES.check, "background")
    box.check:SetSize(12, 12)
    box.check:SetPoint("CENTER", box, "CENTER", 0, 0)
    row.box = box
    row.name = Theme.Text(row, "", "regular", 12, "text")
    row.name:SetPoint("LEFT", row, "LEFT", 34, 0)
    row.items = Theme.Text(row, "", "regular", 11, "label")
    row.items:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row:SetScript("OnClick", function()
        if row.listId ~= nil and self.chosen ~= nil then
            self.state:SetChecked(self.chosen, row.listId, not row.checked)
        end
    end)
    self.listRows[index] = row
    return row
end

-- A category heading with a checkbox: every list under it (its
-- subcategories' too) on or off in the chosen profile. Mixed turns them
-- all on.
function View:Heading(index)
    local heading = self.headings[index]
    if heading == nil then
        heading = self:CreateFrame("Button", self.list)
        heading:SetHeight(MissionProfiles.HEADING)
        heading.box = Theme.Checkbox(self:CreateFrame("Frame", heading))
        heading.box:SetPoint("LEFT", heading, "LEFT", 8, 0)
        heading.label = Theme.Text(heading, "", "semibold", 11, "label")
        heading.label:SetPoint("LEFT", heading, "LEFT", 34, 0)
        heading:SetScript("OnClick", function()
            if heading.categoryId ~= nil and self.chosen ~= nil then
                self.state:SetGroupChecked(self.chosen, heading.categoryId, heading.state ~= "on")
            end
        end)
        self.headings[index] = heading
    end
    return heading
end

local function drawCheckbox(row, on)
    row.checked = on
    row.box.fill:SetVertexColor(Theme.Color(on and "soft" or "input"))
    if on then
        row.box.check:Show()
    else
        row.box.check:Hide()
    end
    -- Unchecked lists are grayed out.
    row.name:SetTextColor(Theme.Color(on and "text" or "faint"))
    row.items:SetTextColor(Theme.Color(on and "label" or "faint"))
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

-- The chosen profile; when it's gone, the one picked on the Kit check, else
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

function View:Refresh()
    if self.page == nil then
        return
    end
    local chosen = self:ChosenProfile()
    self:RefreshProfiles()
    self:RefreshPlan(chosen)
end

function View:RefreshProfiles()
    local profiles = self:Profiles()
    local content = self.profileScroll.content
    local focusTop
    local y = 0
    local index
    for index = 1, #profiles do
        local profile = profiles[index]
        local row = self:ProfileRow(index)
        row.profileId = profile.id
        row.name:SetText(profile.name)
        if profile.id == self.chosen then
            row.fill:Show()
        else
            row.fill:Hide()
        end
        if profile.selected then
            row.picked:ClearAllPoints()
            row.picked:SetPoint("RIGHT", row, "RIGHT", -60, 0)
            row.picked:Show()
        else
            row.picked:Hide()
        end
        row.rename:Show()
        row.delete:Show()
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        row:Show()
        if self.renaming == profile.id or (self.renaming == nil and profile.id == self.chosen) then
            focusTop = y
        end
        if self.renaming == profile.id then
            row.name:Hide()
            self.renameBox:ClearAllPoints()
            self.renameBox:SetPoint("LEFT", row, "LEFT", 2, 0)
            self.renameBox:SetPoint("RIGHT", row, "RIGHT", -2, 0)
            self.renameBox:Show()
        else
            row.name:Show()
        end
        y = y + MissionProfiles.PROFILE_ROW + 2
    end
    for index = #profiles + 1, #self.profileRows do
        self.profileRows[index].profileId = nil
        self.profileRows[index]:Hide()
    end
    if self.renaming ~= nil and self.state:Character() ~= nil
        and addon.Profiles.Get(self.state:Character(), self.renaming) == nil
    then
        self.renaming = nil
        self.renameBox:Hide()
    end
    if self.renaming == nil then
        self.renameBox:Hide()
    end
    y = y + 8
    if self.adding then
        focusTop = y
        self.newButton:Hide()
        self.newBox:ClearAllPoints()
        self.newBox:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        self.newBox:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        self.newBox:Show()
        local text = self.newBox:GetText()
        if text == nil or text == "" then
            self.newBox.placeholder:Show()
        else
            self.newBox.placeholder:Hide()
        end
    else
        self.newBox:Hide()
        self.newButton:ClearAllPoints()
        self.newButton:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        self.newButton:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        self.newButton:Show()
    end
    y = y + 30
    -- Past PROFILE_MAX_HEIGHT the column scrolls, keeping the chosen row or
    -- the box being typed in in view.
    local view = Theme.FitScroll(self.profileScroll, y, MissionProfiles.PROFILE_MAX_HEIGHT)
    -- Only when the focus moves (another profile chosen, editing starts, the
    -- page opens): an unrelated refresh, such as a bag update, keeps the
    -- scroll where the player left it.
    local focus = tostring(self.adding and "new" or self.renaming and ("rename:" .. self.renaming)
        or ("chosen:" .. tostring(self.chosen)))
    if focusTop ~= nil and focus ~= self.revealed then
        Theme.ScrollIntoView(self.profileScroll, focusTop, focusTop + MissionProfiles.PROFILE_ROW)
    end
    self.revealed = focus
    self.problem:ClearAllPoints()
    self.problem:SetPoint("TOPLEFT", self.profiles, "TOPLEFT", 0, -view - 6)
end

function View:RefreshPlan(chosen)
    self.planTitle:SetText(chosen ~= nil and string.upper("Lists in " .. chosen.name) or "")
    local groups = self.state:Groups()
    local y, rowIndex, headingIndex = 0, 1, 1
    local groupIndex
    if chosen == nil then
        groups = {}
    end
    for groupIndex = 1, #groups do
        local group = groups[groupIndex]
        if y > 0 and (group.depth or 0) == 0 then
            y = y + MissionProfiles.GROUP_GAP
        end
        local heading = self:Heading(headingIndex)
        heading.categoryId = group.id
        heading.state = chosen ~= nil and self.state:GroupState(chosen.id, group.id) or "off"
        heading.label:SetText(string.upper(group.name))
        Theme.DrawCheckbox(heading.box, heading.state)
        heading:ClearAllPoints()
        -- A subcategory's heading sits a step in, under its category's.
        heading:SetPoint("TOPLEFT", self.list, "TOPLEFT", 12 * (group.depth or 0), -y)
        heading:SetPoint("RIGHT", self.list, "RIGHT", 0, 0)
        heading:Show()
        headingIndex = headingIndex + 1
        y = y + MissionProfiles.HEADING
        local index
        for index = 1, #group.lists do
            local entry = group.lists[index]
            local row = self:ListRow(rowIndex)
            row.listId = entry.id
            row.name:SetText(entry.list.name)
            local count = #entry.list.items
            row.items:SetText(count .. (count == 1 and " item" or " items"))
            drawCheckbox(row, chosen ~= nil and self.state:IsChecked(chosen.id, entry.id))
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -y)
            row:SetPoint("RIGHT", self.list, "RIGHT", 0, 0)
            row:Show()
            y = y + MissionProfiles.LIST_ROW
            rowIndex = rowIndex + 1
        end
    end
    local index
    for index = rowIndex, #self.listRows do
        self.listRows[index].listId = nil
        self.listRows[index]:Hide()
    end
    for index = headingIndex, #self.headings do
        self.headings[index].categoryId = nil
        self.headings[index]:Hide()
    end
    if rowIndex == 1 then
        self.empty:SetText(chosen == nil and MissionProfiles.NO_PROFILES or MissionProfiles.EMPTY)
        self.empty:Show()
    else
        self.empty:Hide()
    end
    self.list.contentHeight = y
    self.list:SetHeight(math.max(1, y))
    local height = type(self.scroll.GetHeight) == "function" and self.scroll:GetHeight() or nil
    Theme.ClampScroll(self.scroll, y, tonumber(height) or 0)
end

-- Shows profile `id`'s lists on the right (doesn't pick it on the Kit
-- check).
function View:Choose(id)
    self.chosen = id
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

-- Enter in the new box: makes the profile and shows it, ready to check
-- lists.
function View:SubmitNew()
    local id, reason = self.state:CreateProfile(self.newBox:GetText() or "")
    if id == nil then
        self:Problem(MissionProfiles.ProblemText(reason))
        return nil
    end
    self.chosen = id
    self:CancelNew()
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
