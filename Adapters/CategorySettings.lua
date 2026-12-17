local _, addon = ...

-- The List categories card on the Settings page: every category in order,
-- each followed by its subcategories (a step in), with its list count, a
-- pencil to rename it and a bin to delete it, and a box to add one at the
-- end. A category's + opens a box under it to add a subcategory (one level
-- deep). Categories are shared by every character. Deleting one that holds
-- lists (or subcategories) asks first: a subcategory's lists move up to its
-- category, and a category's lists, its subcategories' included, move to
-- Uncategorized, which isn't listed here (it can't be renamed or deleted).
local Theme = addon.Theme

local CategorySettings = {
    LABEL = "List categories",
    HINT = "Shared by every character. + adds a subcategory under a category.",
    ROW_HEIGHT = 30,
    TOP = 56,
    INDENT = 18,
    PROBLEMS = {
        ["empty name"] = "Give the category a name.",
        ["too long"] = "Keep it to 24 letters.",
        taken = "There's already a category called that.",
        ["too deep"] = "Subcategories can't have their own.",
    },
}
addon.CategorySettings = CategorySettings

local View = {}
View.__index = View

-- options: environment, state (CarryState)
function CategorySettings.Create(options)
    local view = setmetatable({
        environment = options.environment,
        state = options.state,
        rows = {},
    }, View)
    view.state:OnChange(function()
        view:Refresh()
    end)
    return view
end

-- The words for a problem from the library.
function CategorySettings.ProblemText(reason)
    return CategorySettings.PROBLEMS[reason] or "That didn't work."
end

function View:CreateFrame(frameType, parent)
    return self.environment.CreateFrame(frameType, nil, parent)
end

local function nameBox(view, parent)
    local box = view:CreateFrame("EditBox", parent)
    box:SetHeight(24)
    box:SetAutoFocus(false)
    box:SetMaxLetters(addon.Library.MAX_CATEGORY)
    box:SetTextInsets(8, 8, 0, 0)
    Theme.Font(box, "regular", 12, "text")
    Theme.Fill(box, "input")
    Theme.Border(box, "highlight")
    return box
end

local function iconButton(view, parent, texture)
    local button = view:CreateFrame("Button", parent)
    button:SetSize(22, 22)
    button.icon = Theme.Texture(button, "ARTWORK", texture, "faint")
    button.icon:SetSize(12, 12)
    button.icon:SetPoint("CENTER", button, "CENTER", 0, 0)
    button:SetScript("OnEnter", function()
        button.icon:SetVertexColor(Theme.Color("text"))
    end)
    button:SetScript("OnLeave", function()
        button.icon:SetVertexColor(Theme.Color("faint"))
    end)
    return button
end

-- Builds the card (width `width`) on `parent`; dialogs go over `overlay`.
function View:Build(parent, width, overlay)
    self.page = overlay or parent
    local card = self:CreateFrame("Frame", parent)
    card:SetWidth(width)
    Theme.Fill(card, "surface")
    Theme.Border(card, "divider")
    card.heading = Theme.Text(card, string.upper(CategorySettings.LABEL), "semibold", 12, "label")
    card.heading:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -14)
    card.hint = Theme.Text(card, CategorySettings.HINT, "regular", 11, "label")
    card.hint:SetPoint("TOPLEFT", card.heading, "BOTTOMLEFT", 0, -6)
    card.hint:SetPoint("RIGHT", card, "RIGHT", -16, 0)
    card.hint:SetJustifyH("LEFT")
    self.card = card

    -- The rename box, moved over the row being renamed.
    local rename = nameBox(self, card)
    rename:SetScript("OnEnterPressed", function()
        self:SubmitRename()
    end)
    rename:SetScript("OnEscapePressed", function()
        self:CancelRename()
    end)
    rename:Hide()
    self.renameBox = rename

    -- The new-subcategory box, moved under the category it's for.
    local sub = nameBox(self, card)
    sub:SetScript("OnEnterPressed", function()
        self:SubmitSubcategory()
    end)
    sub:SetScript("OnEscapePressed", function()
        self:CancelSubcategory()
    end)
    sub:SetScript("OnTextChanged", function()
        self:Problem("")
    end)
    sub.placeholder = Theme.Text(sub, "New subcategory", "regular", 12, "faint")
    sub.placeholder:SetPoint("LEFT", sub, "LEFT", 8, 0)
    sub:Hide()
    self.subBox = sub

    -- Add: a box and a button at the bottom.
    local add = nameBox(self, card)
    add:SetScript("OnEnterPressed", function()
        self:SubmitAdd()
    end)
    add:SetScript("OnEscapePressed", function()
        add:SetText("")
        add:ClearFocus()
    end)
    add:SetScript("OnTextChanged", function()
        self:Problem("")
    end)
    self.addBox = add
    add.placeholder = Theme.Text(add, "New category", "regular", 12, "faint")
    add.placeholder:SetPoint("LEFT", add, "LEFT", 8, 0)
    local addButton = self:CreateFrame("Button", card)
    addButton:SetSize(56, 24)
    addButton.fill = Theme.Fill(addButton, "raised")
    Theme.Border(addButton, "dash")
    addButton.label = Theme.Text(addButton, "Add", "semibold", 12, "text")
    addButton.label:SetPoint("CENTER", addButton, "CENTER", 0, 0)
    addButton:SetScript("OnClick", function()
        self:SubmitAdd()
    end)
    self.addButton = addButton
    self.problem = Theme.Text(card, "", "regular", 11, "over")

    self:Refresh()
    return card
end

function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Frame", self.card)
    row:SetHeight(CategorySettings.ROW_HEIGHT)
    row.name = Theme.Text(row, "", "regular", 12, "text")
    row.name:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.delete = iconButton(self, row, Theme.TEXTURES.trash)
    row.delete:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.delete:SetScript("OnClick", function()
        if row.categoryId ~= nil then
            self:Delete(row.categoryId)
        end
    end)
    row.rename = iconButton(self, row, Theme.TEXTURES.pencil)
    row.rename:SetPoint("RIGHT", row.delete, "LEFT", -2, 0)
    row.rename:SetScript("OnClick", function()
        if row.categoryId ~= nil then
            self:StartRename(row.categoryId)
        end
    end)
    -- + Add a subcategory (top-level categories only).
    row.addSub = iconButton(self, row, Theme.TEXTURES.plus)
    row.addSub:SetPoint("RIGHT", row.rename, "LEFT", -2, 0)
    row.addSub:SetScript("OnClick", function()
        if row.categoryId ~= nil then
            self:StartSubcategory(row.categoryId)
        end
    end)
    row.count = Theme.Text(row, "", "regular", 11, "label")
    row.count:SetPoint("RIGHT", row.addSub, "LEFT", -8, 0)
    self.rows[index] = row
    return row
end

local function listsText(count)
    return count .. (count == 1 and " list" or " lists")
end

function View:Refresh()
    if self.card == nil then
        return
    end
    local categories = self.state:CategoryTree()
    if self.addingUnder ~= nil and self.state.library:Category(self.addingUnder) == nil then
        self:CancelSubcategory()
        return
    end
    local y = CategorySettings.TOP
    local index
    for index = 1, #categories do
        local category = categories[index]
        local row = self:Row(index)
        row.categoryId = category.id
        row.name:SetText(category.name)
        row.count:SetText(listsText(self.state:CategoryCount(category.id)))
        if category.depth == 0 then
            row.addSub:Show()
        else
            row.addSub:Hide()
        end
        local indent = CategorySettings.INDENT * category.depth
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.card, "TOPLEFT", 16 + indent, -y)
        row:SetPoint("RIGHT", self.card, "RIGHT", -16, 0)
        row:Show()
        if self.renaming == category.id then
            row.name:Hide()
            self.renameBox:ClearAllPoints()
            self.renameBox:SetPoint("LEFT", row, "LEFT", -8, 0)
            self.renameBox:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
            self.renameBox:Show()
        else
            row.name:Show()
        end
        y = y + CategorySettings.ROW_HEIGHT
        -- The new-subcategory box goes after the category's last
        -- subcategory.
        local nextCategory = categories[index + 1]
        local parentId = category.parentId or category.id
        if self.addingUnder == parentId and (nextCategory == nil or nextCategory.parentId ~= parentId) then
            self.subBox:ClearAllPoints()
            self.subBox:SetPoint("TOPLEFT", self.card, "TOPLEFT", 16 + CategorySettings.INDENT - 8, -y - 3)
            self.subBox:SetPoint("RIGHT", self.card, "RIGHT", -16, 0)
            self.subBox:Show()
            y = y + CategorySettings.ROW_HEIGHT
        end
    end
    for index = #categories + 1, #self.rows do
        self.rows[index].categoryId = nil
        self.rows[index]:Hide()
    end
    if self.renaming ~= nil and self.state.library:Category(self.renaming) == nil then
        self:CancelRename()
    end
    y = y + 6
    self.addButton:ClearAllPoints()
    self.addButton:SetPoint("TOPRIGHT", self.card, "TOPRIGHT", -16, -y)
    self.addBox:ClearAllPoints()
    self.addBox:SetPoint("TOPLEFT", self.card, "TOPLEFT", 16, -y)
    self.addBox:SetPoint("RIGHT", self.addButton, "LEFT", -6, 0)
    self:ShowPlaceholder()
    y = y + 24
    self.problem:ClearAllPoints()
    self.problem:SetPoint("TOPLEFT", self.card, "TOPLEFT", 16, -y - 4)
    y = y + 20
    local height = y + 6
    if height ~= self.card.height then
        self.card.height = height
        self.card:SetHeight(height)
        if self.onLayout ~= nil then
            self.onLayout()
        end
    end
end

function View:ShowPlaceholder()
    local boxes = { self.addBox, self.subBox }
    local index
    for index = 1, #boxes do
        local text = boxes[index]:GetText()
        if text == nil or text == "" then
            boxes[index].placeholder:Show()
        else
            boxes[index].placeholder:Hide()
        end
    end
end

-- + on a category: a box under it for a subcategory's name.
function View:StartSubcategory(parentId)
    if self.state.library:Category(parentId) == nil then
        return
    end
    self:CancelRename()
    self.addingUnder = parentId
    self.subBox:SetText("")
    self:Problem("")
    self:Refresh()
    self.subBox:SetFocus()
end

function View:SubmitSubcategory()
    if self.addingUnder == nil then
        return nil
    end
    local id, reason = self.state:AddSubcategory(self.addingUnder, self.subBox:GetText() or "")
    if id == nil then
        self:Problem(CategorySettings.ProblemText(reason))
        return nil
    end
    self:CancelSubcategory()
    return id
end

function View:CancelSubcategory()
    self.addingUnder = nil
    if self.subBox ~= nil then
        self.subBox:SetText("")
        self.subBox:ClearFocus()
        self.subBox:Hide()
    end
    self:Problem("")
    self:Refresh()
end

function View:Problem(text)
    if self.problem ~= nil then
        self.problem:SetText(text or "")
    end
    if self.addBox ~= nil then
        self:ShowPlaceholder()
    end
end

-- Add: the box's name at the end, or the problem with it.
function View:SubmitAdd()
    local id, reason = self.state:AddCategory(self.addBox:GetText() or "")
    if id == nil then
        self:Problem(CategorySettings.ProblemText(reason))
        return nil
    end
    self.addBox:SetText("")
    self.addBox:ClearFocus()
    self:Problem("")
    return id
end

function View:StartRename(id)
    local category = self.state.library:Category(id)
    if category == nil then
        return
    end
    if self.addingUnder ~= nil then
        self.addingUnder = nil
        self.subBox:ClearFocus()
        self.subBox:Hide()
    end
    self.renaming = id
    self.renameBox:SetText(category.name)
    self:Problem("")
    self:Refresh()
    self.renameBox:SetFocus()
end

function View:SubmitRename()
    if self.renaming == nil then
        return false
    end
    local ok, reason = self.state:RenameCategory(self.renaming, self.renameBox:GetText() or "")
    if not ok then
        self:Problem(CategorySettings.ProblemText(reason))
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

-- Delete: at once when empty; otherwise asks, saying where the lists go
-- (a subcategory's up to its category, a category's to Uncategorized) and
-- that a category's subcategories go too.
function View:Delete(id)
    local library = self.state.library
    local category = library:Category(id)
    if category == nil then
        return
    end
    local count = self.state:CategoryCount(id)
    local subs = category.parentId == nil and #library:Subcategories(id) or 0
    if count == 0 and subs == 0 then
        self.state:DeleteCategory(id)
        return
    end
    if self.confirm == nil then
        self:BuildConfirm()
    end
    self.confirm.categoryId = id
    self.confirm.title:SetText("Delete " .. category.name .. "?")
    local body
    if category.parentId ~= nil then
        local parent = library:Category(category.parentId)
        body = (count == 1 and "Its list moves" or ("Its " .. count .. " lists move"))
            .. " up to " .. (parent and parent.name or "its category") .. ", on every character."
    else
        body = subs == 1 and "Its subcategory goes too." or (subs > 1 and ("Its " .. subs .. " subcategories go too.") or "")
        if count > 0 then
            body = (count == 1 and "Its list moves" or ("Its " .. count .. " lists move"))
                .. " to Uncategorized, on every character." .. (body ~= "" and (" " .. body) or "")
        end
    end
    self.confirm.body:SetText(body)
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
        if confirm.categoryId ~= nil then
            self.state:DeleteCategory(confirm.categoryId)
        end
        confirm.categoryId = nil
    end)
    confirm.cancel:SetScript("OnClick", function()
        confirm.categoryId = nil
        confirm:Hide()
    end)
    confirm:Hide()
    self.confirm = confirm
end
