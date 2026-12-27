local _, addon = ...

-- The New list dialog, drawn as in the canvas (board 1c): a name, a
-- category picked from a drop-down, a line saying where the list goes, then
-- Cancel and Create. The drop-down lists the top-level categories; a
-- chevron on one reveals its subcategories, a step in. "+ New category"
-- at the bottom opens a box under the drop-down. Create makes the list in the library,
-- linked to this character, and hands its id to `onCreated`. Enter
-- creates; Escape cancels. Both "New list" (My lists) and "New list…" (the
-- Lists dropdown) open it.
local Theme = addon.Theme

local NewListDialog = {
    WIDTH = 328,
    PADDING = 18,
    PICKER_HEIGHT = 34,
    MENU_ROW = 26,
    -- The category menu scrolls past this many rows (#79).
    MENU_MAX_ROWS = 9,
    SUB_INDENT = 16,
    MAX_NAME = 40,
    CHOOSE = "Choose a category",
    NEW_CATEGORY = "+ New category",
    NEW_CATEGORY_HEIGHT = 50,
}
addon.NewListDialog = NewListDialog

local Dialog = {}
Dialog.__index = Dialog

-- options: environment, state (CarryState), characterName (function),
-- onCreated (function(id))
function NewListDialog.Create(options)
    return setmetatable({
        environment = options.environment,
        state = options.state,
        characterName = options.characterName or function()
            return ""
        end,
        onCreated = options.onCreated or function() end,
        menuItems = {},
        -- Categories opened in the drop-down, by id.
        expanded = {},
    }, Dialog)
end

function Dialog:CreateFrame(frameType, parent)
    return self.environment.CreateFrame(frameType, nil, parent)
end

local function button(self, parent, label, fill, edge, width)
    local b = self:CreateFrame("Button", parent)
    b:SetSize(width, 34)
    if fill ~= nil then
        Theme.Fill(b, fill)
    end
    if edge ~= nil then
        Theme.Border(b, edge)
    end
    b.label = Theme.Text(b, label, "semibold", 12, "text")
    b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
    return b
end

function Dialog:Build()
    if self.frame ~= nil then
        return self.frame
    end
    local environment = self.environment
    local pad = NewListDialog.PADDING
    local frame = self:CreateFrame("Frame", environment.UIParent)
    frame:SetWidth(NewListDialog.WIDTH)
    frame:SetFrameStrata("DIALOG")
    frame:EnableMouse(true)
    Theme.Fill(frame, "menu")
    Theme.Border(frame, "iconEdge")
    frame:Hide()

    local title = Theme.Text(frame, "New list", "semibold", 15, "text")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", pad, -pad)

    local nameLabel = Theme.Text(frame, "Name", "regular", 11, "muted")
    nameLabel:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -14)
    local box = self:CreateFrame("EditBox", frame)
    box:SetHeight(34)
    box:SetPoint("TOPLEFT", nameLabel, "BOTTOMLEFT", 0, -6)
    box:SetPoint("RIGHT", frame, "RIGHT", -pad, 0)
    box:SetAutoFocus(false)
    box:SetMaxLetters(NewListDialog.MAX_NAME)
    box:SetTextInsets(10, 10, 0, 0)
    Theme.Font(box, "regular", 12, "text")
    Theme.Fill(box, "input")
    Theme.Border(box, "highlight")
    box:SetScript("OnEnterPressed", function()
        self:Submit()
    end)
    box:SetScript("OnEscapePressed", function()
        self:Hide()
    end)
    box:SetScript("OnTextChanged", function()
        self:Problem("")
    end)
    self.nameBox = box

    self.problem = Theme.Text(frame, "", "regular", 11, "over")
    self.problem:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -4)

    local categoryLabel = Theme.Text(frame, "Category", "regular", 11, "muted")
    categoryLabel:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -22)
    -- The drop-down: the picked category, with a chevron.
    local picker = self:CreateFrame("Button", frame)
    picker:SetHeight(NewListDialog.PICKER_HEIGHT)
    picker:SetPoint("TOPLEFT", categoryLabel, "BOTTOMLEFT", 0, -6)
    picker:SetPoint("RIGHT", frame, "RIGHT", -pad, 0)
    Theme.Fill(picker, "input")
    picker.edges = Theme.Border(picker, "iconEdge")
    picker.label = Theme.Text(picker, "", "regular", 12, "text")
    picker.label:SetPoint("LEFT", picker, "LEFT", 10, 0)
    picker.label:SetPoint("RIGHT", picker, "RIGHT", -28, 0)
    picker.label:SetJustifyH("LEFT")
    picker.label:SetWordWrap(false)
    picker.chevron = Theme.Texture(picker, "ARTWORK", Theme.TEXTURES.chevron, "label")
    picker.chevron:SetSize(12, 12)
    picker.chevron:SetPoint("RIGHT", picker, "RIGHT", -10, 0)
    picker:SetScript("OnClick", function()
        if self:IsCategoryMenuOpen() then
            self:CloseCategoryMenu()
        else
            self:OpenCategoryMenu()
        end
    end)
    self.picker = picker

    -- The drop-down's menu, over a catcher on the dialog that closes it.
    local catcher = self:CreateFrame("Button", frame)
    catcher:SetAllPoints(frame)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetScript("OnClick", function()
        self:CloseCategoryMenu()
    end)
    catcher:Hide()
    local menu = self:CreateFrame("Frame", catcher)
    menu:SetPoint("TOPLEFT", picker, "BOTTOMLEFT", 0, -2)
    menu:SetPoint("RIGHT", picker, "RIGHT", 0, 0)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    Theme.Fill(menu, "menu")
    Theme.Border(menu, "iconEdge")
    menu.scroll = Theme.Scroller(function(kind, parent)
        return self:CreateFrame(kind, parent)
    end, menu, NewListDialog.WIDTH - NewListDialog.PADDING * 2, NewListDialog.MENU_ROW)
    menu.scroll:SetPoint("TOPLEFT", menu, "TOPLEFT", 0, -4)
    menu.scroll:SetPoint("RIGHT", menu, "RIGHT", 0, 0)
    self.categoryMenu, self.menuCatcher = menu, catcher

    local categoryBox = self:CreateFrame("EditBox", frame)
    categoryBox:SetHeight(28)
    categoryBox:SetPoint("TOPLEFT", picker, "BOTTOMLEFT", 0, -6)
    categoryBox:SetPoint("RIGHT", frame, "RIGHT", -pad, 0)
    categoryBox:SetAutoFocus(false)
    categoryBox:SetMaxLetters(addon.Library.MAX_CATEGORY)
    categoryBox:SetTextInsets(10, 10, 0, 0)
    Theme.Font(categoryBox, "regular", 12, "text")
    Theme.Fill(categoryBox, "input")
    Theme.Border(categoryBox, "highlight")
    categoryBox:SetScript("OnEnterPressed", function()
        self:SubmitNewCategory()
    end)
    categoryBox:SetScript("OnEscapePressed", function()
        self:CloseNewCategory()
    end)
    categoryBox:SetScript("OnTextChanged", function()
        self:CategoryProblem("")
    end)
    categoryBox:Hide()
    self.categoryBox = categoryBox
    self.categoryProblem = Theme.Text(frame, "", "regular", 11, "over")
    self.categoryProblem:SetPoint("TOPLEFT", categoryBox, "BOTTOMLEFT", 0, -4)

    self.note = Theme.Text(frame, "", "regular", 11, "label")
    self.note:SetPoint("TOPLEFT", picker, "BOTTOMLEFT", 0, -14)
    self.note:SetPoint("RIGHT", frame, "RIGHT", -pad, 0)
    self.note:SetJustifyH("LEFT")

    self.createButton = button(self, frame, "Create", nil, nil, 80)
    Theme.Primary(self.createButton, self.createButton.label)
    self.createButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -pad, pad)
    self.createButton:SetScript("OnClick", function()
        self:Submit()
    end)
    self.cancelButton = button(self, frame, "Cancel", "menu", "iconEdge", 80)
    self.cancelButton:SetPoint("RIGHT", self.createButton, "LEFT", -8, 0)
    self.cancelButton:SetScript("OnClick", function()
        self:Hide()
    end)

    self.frame = frame
    return frame
end

-- One row of the category menu: a check, its name, and (for a category
-- with subcategories) a chevron that opens them.
function Dialog:MenuItem(index)
    local item = self.menuItems[index]
    if item ~= nil then
        return item
    end
    item = self:CreateFrame("Button", self.categoryMenu.scroll.content)
    item:SetHeight(NewListDialog.MENU_ROW)
    item.fill = Theme.Fill(item, "selected")
    item.fill:Hide()
    item.check = Theme.Texture(item, "ARTWORK", Theme.TEXTURES.check, "gold")
    item.check:SetSize(12, 12)
    item.label = Theme.Text(item, "", "regular", 12, "text")
    item.label:SetJustifyH("LEFT")
    item.label:SetWordWrap(false)
    item:SetScript("OnEnter", function()
        item.fill:Show()
    end)
    item:SetScript("OnLeave", function()
        item.fill:Hide()
    end)
    item:SetScript("OnClick", function()
        if item.kind == "new" then
            self:CloseCategoryMenu()
            self:OpenNewCategory()
        else
            self:CloseCategoryMenu()
            self:Select(item.categoryId)
        end
    end)
    local toggle = self:CreateFrame("Button", item)
    toggle:SetSize(26, NewListDialog.MENU_ROW)
    toggle:SetPoint("RIGHT", item, "RIGHT", -2, 0)
    toggle.icon = Theme.Texture(toggle, "ARTWORK", Theme.TEXTURES.chevronRight, "label")
    toggle.icon:SetSize(11, 11)
    toggle.icon:SetPoint("CENTER", toggle, "CENTER", 0, 0)
    toggle:SetScript("OnClick", function()
        if item.categoryId ~= nil then
            self.expanded[item.categoryId] = not self.expanded[item.categoryId] or nil
            self:FillCategoryMenu(false, item.categoryId)
        end
    end)
    item.toggle = toggle
    self.menuItems[index] = item
    return item
end

-- The rows the menu shows now: top-level categories, the subcategories of
-- opened ones after them, then "+ New category".
function Dialog:MenuEntries()
    local tree = self.state:CategoryTree()
    local hasSubs = {}
    local index
    for index = 1, #tree do
        if tree[index].parentId ~= nil then
            hasSubs[tree[index].parentId] = true
        end
    end
    local entries = {}
    for index = 1, #tree do
        local category = tree[index]
        if category.parentId == nil then
            table.insert(entries, { kind = "category", id = category.id, text = category.name, depth = 0,
                hasSubs = hasSubs[category.id] == true, open = self.expanded[category.id] == true })
        elseif self.expanded[category.parentId] then
            table.insert(entries, { kind = "category", id = category.id, text = category.name, depth = 1 })
        end
    end
    table.insert(entries, { kind = "new", text = NewListDialog.NEW_CATEGORY, depth = 0 })
    return entries
end

-- reveal: scroll the picked category into view (on opening). toggled: the
-- category just opened or closed, kept in view.
function Dialog:FillCategoryMenu(reveal, toggled)
    local entries = self:MenuEntries()
    local toggledAt
    local menu = self.categoryMenu
    local content = menu.scroll.content
    local y = 0
    local pickedAt
    local index
    for index = 1, #entries do
        local entry = entries[index]
        local item = self:MenuItem(index)
        item.kind = entry.kind
        item.categoryId = entry.id
        local x = 8 + entry.depth * NewListDialog.SUB_INDENT
        item.check:ClearAllPoints()
        item.check:SetPoint("LEFT", item, "LEFT", x, 0)
        if toggled ~= nil and entry.id == toggled then
            toggledAt = y
        end
        if entry.kind == "category" and entry.id == self.categoryId then
            pickedAt = y
            item.check:Show()
        else
            item.check:Hide()
        end
        item.label:ClearAllPoints()
        item.label:SetPoint("LEFT", item, "LEFT", x + 18, 0)
        item.label:SetPoint("RIGHT", item, "RIGHT", -30, 0)
        item.label:SetText(entry.text)
        Theme.Font(item.label, "regular", 12, entry.kind == "new" and "muted" or "text")
        if entry.hasSubs then
            item.toggle.icon:SetTexture(entry.open and Theme.TEXTURES.chevron or Theme.TEXTURES.chevronRight)
            item.toggle:Show()
        else
            item.toggle:Hide()
        end
        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        item:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        item:Show()
        y = y + NewListDialog.MENU_ROW
    end
    for index = #entries + 1, #self.menuItems do
        self.menuItems[index].categoryId = nil
        self.menuItems[index]:Hide()
    end
    -- Past MENU_MAX_ROWS the menu scrolls, with the picked category in view.
    local view = Theme.FitScroll(menu.scroll, y, NewListDialog.MENU_MAX_ROWS * NewListDialog.MENU_ROW)
    -- On opening only: expanding or collapsing a category keeps the scroll,
    -- with the toggled category still in view.
    if reveal and pickedAt ~= nil then
        Theme.ScrollIntoView(menu.scroll, pickedAt, pickedAt + NewListDialog.MENU_ROW)
    elseif toggledAt ~= nil then
        Theme.ScrollIntoView(menu.scroll, toggledAt, toggledAt + NewListDialog.MENU_ROW)
    end
    menu:SetHeight(view + 8)
end

-- Opens the drop-down, with the picked subcategory's category open.
function Dialog:OpenCategoryMenu()
    local tree = self.state:CategoryTree()
    local index
    for index = 1, #tree do
        if tree[index].id == self.categoryId and tree[index].parentId ~= nil then
            self.expanded[tree[index].parentId] = true
        end
    end
    self:FillCategoryMenu(true)
    self.menuCatcher:Show()
end

function Dialog:CloseCategoryMenu()
    if self.menuCatcher ~= nil then
        self.menuCatcher:Hide()
    end
end

function Dialog:IsCategoryMenuOpen()
    return self.menuCatcher ~= nil and self.menuCatcher:IsShown() == true
end

-- Places the new-category box and the note under the drop-down, and sizes
-- the dialog.
function Dialog:Layout()
    -- The new-category box, when open, sits between the drop-down and the note.
    local extra = self.categoryBox:IsShown() and NewListDialog.NEW_CATEGORY_HEIGHT or 0
    self.note:ClearAllPoints()
    self.note:SetPoint("TOPLEFT", self.picker, "BOTTOMLEFT", 0, -14 - extra)
    self.note:SetPoint("RIGHT", self.frame, "RIGHT", -NewListDialog.PADDING, 0)
    -- Title, name, category and note, then the buttons.
    self.frame:SetHeight(240 + NewListDialog.PICKER_HEIGHT + extra)
end

function Dialog:CategoryProblem(text)
    if self.categoryProblem ~= nil then
        self.categoryProblem:SetText(text or "")
    end
end

function Dialog:OpenNewCategory()
    self.categoryBox:SetText("")
    self:CategoryProblem("")
    self.categoryBox:Show()
    self:Layout()
    self:Select(self.categoryId)
    self.categoryBox:SetFocus()
end

function Dialog:CloseNewCategory()
    if self.categoryBox == nil then
        return
    end
    self.categoryBox:ClearFocus()
    self.categoryBox:Hide()
    self:CategoryProblem("")
    self:Layout()
    self:Select(self.categoryId)
end

-- Makes the typed category (at the end, for every character) and picks it.
function Dialog:SubmitNewCategory()
    local id, reason = self.state:AddCategory(self.categoryBox:GetText() or "")
    if id == nil then
        self:CategoryProblem(addon.CategorySettings ~= nil and addon.CategorySettings.ProblemText(reason)
            or "That category can't be made.")
        return nil
    end
    self.categoryBox:ClearFocus()
    self.categoryBox:Hide()
    self:CategoryProblem("")
    self:Layout()
    self:Select(id)
    self.nameBox:SetFocus()
    return id
end

-- Picks a category by id (or nil): the drop-down shows its name
-- ("Professions › Blacksmithing" for a subcategory).
function Dialog:Select(categoryId)
    self.categoryId = categoryId
    local label
    local tree = self.state:CategoryTree()
    local index
    for index = 1, #tree do
        if tree[index].id == categoryId then
            label = tree[index].label
        end
    end
    self.picker.label:SetText(label or NewListDialog.CHOOSE)
    Theme.Font(self.picker.label, "regular", 12, label ~= nil and "text" or "muted")
end

function Dialog:Problem(text)
    if self.problem ~= nil then
        self.problem:SetText(text or "")
    end
end

-- Opens the dialog, blank, over `anchor` (or the middle of the screen).
-- `onCreated`, when given, takes the new list's id this once instead of the
-- dialog's own.
function Dialog:Show(anchor, onCreated)
    self.pendingCreated = onCreated
    local frame = self:Build()
    if frame == nil then
        return false
    end
    self.nameBox:SetText("")
    self:Problem("")
    self.categoryBox:Hide()
    self:CategoryProblem("")
    self:CloseCategoryMenu()
    self.expanded = {}
    self:Layout()
    local first = self.state:Categories()[1]
    self:Select(first and first.id)
    local name = self.characterName()
    self.note:SetText("Linked to " .. ((name ~= nil and name ~= "") and name or "this character")
        .. " and saved in your library.")
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", anchor or self.environment.UIParent, "CENTER", 0, 0)
    frame:Show()
    self.nameBox:SetFocus()
    return true
end

function Dialog:Hide()
    if self.frame ~= nil then
        self:CloseCategoryMenu()
        self.nameBox:ClearFocus()
        self.frame:Hide()
    end
end

function Dialog:IsShown()
    return self.frame ~= nil and self.frame:IsShown() == true
end

-- The new-category box's text, trimmed, when it's open and filled in.
function Dialog:PendingCategory()
    if self.categoryBox == nil or not self.categoryBox:IsShown() then
        return nil
    end
    local text = string.match(self.categoryBox:GetText() or "", "^%s*(.-)%s*$")
    if text == "" then
        return nil
    end
    return text
end

-- Create: makes the list, or says what's missing. A category typed into
-- the new-category box (Enter not pressed) is made first and used.
function Dialog:Submit()
    local name = string.match(self.nameBox:GetText() or "", "^%s*(.-)%s*$")
    if name == "" then
        self:Problem("Give the list a name.")
        return nil
    end
    if self:PendingCategory() ~= nil and self:SubmitNewCategory() == nil then
        return nil
    end
    local id, reason = self.state:CreateList(self.nameBox:GetText(), self.categoryId)
    if id == nil then
        self:Problem(reason == "empty name" and "Give the list a name." or "The list couldn't be made.")
        return nil
    end
    local handler = self.pendingCreated or self.onCreated
    self.pendingCreated = nil
    self:Hide()
    handler(id)
    return id
end
