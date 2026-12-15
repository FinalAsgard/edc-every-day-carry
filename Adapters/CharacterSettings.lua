local _, addon = ...

-- The Characters card at the end of the Settings page: every saved
-- character, with Forget for the ones you no longer play. Forgetting asks
-- first, then removes that character's saved data and its place on every
-- list; its lists stay in the library. The character playing now shows
-- "Playing now" instead.
local Theme = addon.Theme

local CharacterSettings = {
    LABEL = "Characters",
    HINT = "Forget a character you no longer play. Its saved data goes and it leaves every list; the lists stay.",
    PLAYING = "Playing now",
    ROW_HEIGHT = 30,
    TOP = 56,
}
addon.CharacterSettings = CharacterSettings

local View = {}
View.__index = View

-- options: environment, state (CarryState)
function CharacterSettings.Create(options)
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

function View:CreateFrame(frameType, parent)
    return self.environment.CreateFrame(frameType, nil, parent)
end

-- Builds the card (width `width`) on `parent`, the Settings page's scrolled
-- content; dialogs go over `overlay` (the page). The page places the card.
function View:Build(parent, width, overlay)
    self.page = overlay or parent
    local card = self:CreateFrame("Frame", parent)
    card:SetWidth(width)
    Theme.Fill(card, "surface")
    Theme.Border(card, "divider")
    card.heading = Theme.Text(card, string.upper(CharacterSettings.LABEL), "semibold", 12, "label")
    card.heading:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -14)
    card.hint = Theme.Text(card, CharacterSettings.HINT, "regular", 11, "label")
    card.hint:SetPoint("TOPLEFT", card.heading, "BOTTOMLEFT", 0, -6)
    card.hint:SetPoint("RIGHT", card, "RIGHT", -16, 0)
    card.hint:SetJustifyH("LEFT")
    self.card = card
    self:Refresh()
    return card
end

function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Frame", self.card)
    row:SetHeight(CharacterSettings.ROW_HEIGHT)
    row.name = Theme.Text(row, "", "regular", 12, "text")
    row.name:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.playing = Theme.Text(row, CharacterSettings.PLAYING, "regular", 11, "label")
    row.playing:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    local forget = self:CreateFrame("Button", row)
    forget:SetSize(70, 24)
    forget:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    forget.fill = Theme.Fill(forget, "raised")
    Theme.Border(forget, "dash")
    forget.label = Theme.Text(forget, "Forget", "semibold", 12, "text")
    forget.label:SetPoint("CENTER", forget, "CENTER", 0, 0)
    forget:SetScript("OnEnter", function()
        forget.fill:SetVertexColor(Theme.Color("border"))
    end)
    forget:SetScript("OnLeave", function()
        forget.fill:SetVertexColor(Theme.Color("raised"))
    end)
    forget:SetScript("OnClick", function()
        if row.characterKey ~= nil then
            self:ConfirmForget(row.characterKey, row.characterName)
        end
    end)
    row.forget = forget
    self.rows[index] = row
    return row
end

function View:Refresh()
    if self.card == nil then
        return
    end
    local characters = self.state:Characters()
    local y = CharacterSettings.TOP
    local index
    for index = 1, #characters do
        local character = characters[index]
        local row = self:Row(index)
        row.characterKey, row.characterName = character.key, character.name
        row.name:SetText(character.name)
        if character.current then
            row.forget:Hide()
            row.playing:Show()
        else
            row.playing:Hide()
            row.forget:Show()
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.card, "TOPLEFT", 16, -y)
        row:SetPoint("RIGHT", self.card, "RIGHT", -16, 0)
        row:Show()
        y = y + CharacterSettings.ROW_HEIGHT
    end
    for index = #characters + 1, #self.rows do
        self.rows[index].characterKey = nil
        self.rows[index]:Hide()
    end
    local height = y + 10
    if height ~= self.card.height then
        self.card.height = height
        self.card:SetHeight(height)
        if self.onLayout ~= nil then
            self.onLayout()
        end
    end
end

-- "Forget Brin?", asked over the Settings page.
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
    confirm.body = Theme.Text(confirm,
        "Its saved data goes, and it leaves every list's users. Lists stay in the library.", "regular", 12, "muted")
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
    confirm.ok = button("Forget", -14)
    Theme.Primary(confirm.ok, confirm.ok.label)
    confirm.cancel = button("Cancel", -104)
    Theme.Fill(confirm.cancel, "raised")
    confirm.ok:SetScript("OnClick", function()
        confirm:Hide()
        if confirm.characterKey ~= nil then
            self.state:ForgetCharacter(confirm.characterKey)
        end
        confirm.characterKey = nil
    end)
    confirm.cancel:SetScript("OnClick", function()
        confirm.characterKey = nil
        confirm:Hide()
    end)
    confirm:Hide()
    self.confirm = confirm
end

function View:ConfirmForget(key, name)
    if self.confirm == nil then
        self:BuildConfirm()
    end
    self.confirm.characterKey = key
    self.confirm.title:SetText("Forget " .. (name or key) .. "?")
    self.confirm:Show()
end
