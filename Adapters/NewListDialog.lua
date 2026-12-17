local _, addon = ...

-- The New list dialog, drawn as in the canvas (board 1c): a name, a
-- category picked from the player's categories, a line saying where the
-- list goes, then Cancel and Create. Create makes the list in the library,
-- linked to this character, and hands its id to `onCreated`. Enter
-- creates; Escape cancels. Both "New list" (My lists) and "New list…" (the
-- Lists dropdown) open it.
local Theme = addon.Theme

local NewListDialog = {
    WIDTH = 328,
    PADDING = 18,
    CHIP_HEIGHT = 28,
    CHIP_GAP = 6,
    MAX_NAME = 40,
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
        chips = {},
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
    local chips = self:CreateFrame("Frame", frame)
    chips:SetPoint("TOPLEFT", categoryLabel, "BOTTOMLEFT", 0, -6)
    chips:SetPoint("RIGHT", frame, "RIGHT", -pad, 0)
    chips:SetHeight(NewListDialog.CHIP_HEIGHT)
    self.chipArea = chips

    -- "+ New category": a last chip that opens a box under the chips.
    local newChip = self:CreateFrame("Button", chips)
    newChip:SetHeight(NewListDialog.CHIP_HEIGHT)
    newChip.fill = Theme.Fill(newChip, "menu")
    newChip.edges = Theme.Border(newChip, "dash")
    newChip.label = Theme.Text(newChip, NewListDialog.NEW_CATEGORY, "regular", 12, "muted")
    newChip.label:SetPoint("CENTER", newChip, "CENTER", 0, 0)
    newChip:SetScript("OnClick", function()
        self:OpenNewCategory()
    end)
    self.newCategoryChip = newChip
    local categoryBox = self:CreateFrame("EditBox", frame)
    categoryBox:SetHeight(28)
    categoryBox:SetPoint("TOPLEFT", chips, "BOTTOMLEFT", 0, -6)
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
    self.note:SetPoint("TOPLEFT", chips, "BOTTOMLEFT", 0, -14)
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

-- One category chip, a radio button.
function Dialog:Chip(index)
    local chip = self.chips[index]
    if chip ~= nil then
        return chip
    end
    chip = self:CreateFrame("Button", self.chipArea)
    chip:SetHeight(NewListDialog.CHIP_HEIGHT)
    chip.fill = Theme.Fill(chip, "raised")
    chip.edges = Theme.Border(chip, "iconEdge")
    chip.label = Theme.Text(chip, "", "regular", 12, "soft")
    chip.label:SetPoint("CENTER", chip, "CENTER", 0, 0)
    chip:SetScript("OnClick", function()
        self:Select(chip.categoryId)
    end)
    self.chips[index] = chip
    return chip
end

local function chipWidth(chip, name)
    local width = chip.label:GetStringWidth()
    if type(width) ~= "number" or width <= 0 then
        width = 7 * string.len(name)
    end
    return math.floor(width + 24)
end

-- Lays the category chips out in rows that wrap at the dialog's width.
-- Subcategories follow their category, named "Professions › Blacksmithing".
function Dialog:LayoutChips()
    local categories = self.state:CategoryTree()
    local room = NewListDialog.WIDTH - 2 * NewListDialog.PADDING
    local x, y = 0, 0
    local index
    for index = 1, #categories do
        local chip = self:Chip(index)
        chip.categoryId = categories[index].id
        chip.label:SetText(categories[index].label)
        local width = chipWidth(chip, categories[index].label)
        if x > 0 and x + width > room then
            x = 0
            y = y + NewListDialog.CHIP_HEIGHT + NewListDialog.CHIP_GAP
        end
        chip:SetWidth(width)
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", self.chipArea, "TOPLEFT", x, -y)
        chip:Show()
        x = x + width + NewListDialog.CHIP_GAP
    end
    for index = #categories + 1, #self.chips do
        self.chips[index].categoryId = nil
        self.chips[index]:Hide()
    end
    local newChip = self.newCategoryChip
    local width = chipWidth(newChip, NewListDialog.NEW_CATEGORY)
    if x > 0 and x + width > room then
        x = 0
        y = y + NewListDialog.CHIP_HEIGHT + NewListDialog.CHIP_GAP
    end
    newChip:SetWidth(width)
    newChip:ClearAllPoints()
    newChip:SetPoint("TOPLEFT", self.chipArea, "TOPLEFT", x, -y)
    local height = y + NewListDialog.CHIP_HEIGHT
    self.chipArea:SetHeight(height)
    -- The new-category box, when open, sits between the chips and the note.
    local extra = self.categoryBox:IsShown() and NewListDialog.NEW_CATEGORY_HEIGHT or 0
    self.note:ClearAllPoints()
    self.note:SetPoint("TOPLEFT", self.chipArea, "BOTTOMLEFT", 0, -14 - extra)
    self.note:SetPoint("RIGHT", self.frame, "RIGHT", -NewListDialog.PADDING, 0)
    -- Title, name, category and note, then the buttons.
    self.frame:SetHeight(240 + height + extra)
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
    self:LayoutChips()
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
    self:LayoutChips()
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
    self:LayoutChips()
    self:Select(id)
    self.nameBox:SetFocus()
    return id
end

-- Picks a category by id (or nil): the chosen chip lights up.
function Dialog:Select(categoryId)
    self.categoryId = categoryId
    local index
    for index = 1, #self.chips do
        local chip = self.chips[index]
        local on = chip.categoryId ~= nil and chip.categoryId == categoryId
        chip.fill:SetVertexColor(Theme.Color(on and "border" or "menu"))
        local side
        for side = 1, #chip.edges do
            chip.edges[side]:SetVertexColor(Theme.Color(on and "label" or "iconEdge"))
        end
        Theme.Font(chip.label, on and "semibold" or "regular", 12, on and "text" or "soft")
    end
end

function Dialog:Problem(text)
    if self.problem ~= nil then
        self.problem:SetText(text or "")
    end
end

-- Opens the dialog, blank, over `anchor` (or the middle of the screen).
function Dialog:Show(anchor)
    local frame = self:Build()
    if frame == nil then
        return false
    end
    self.nameBox:SetText("")
    self:Problem("")
    self.categoryBox:Hide()
    self:CategoryProblem("")
    self:LayoutChips()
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
    self:Hide()
    self.onCreated(id)
    return id
end
