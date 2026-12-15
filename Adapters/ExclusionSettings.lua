local _, addon = ...

-- The Excluded locations card on the Settings page: every place where the
-- Kit check won't open by itself, each with a remove button. Places are
-- added from the Kit check's "Don't open here" menu. Shared by every
-- character on the client.
local Theme = addon.Theme
local Exclusions = addon.Exclusions

local ExclusionSettings = {
    LABEL = "Excluded locations",
    HINT = "The Kit check won't open by itself here. Add places from the Kit check's ⋯ menu.",
    EMPTY = "None yet.",
    ROW_HEIGHT = 28,
    TOP = 56,
}
addon.ExclusionSettings = ExclusionSettings

local View = {}
View.__index = View

-- options: environment, exclusions (Exclusions store)
function ExclusionSettings.Create(options)
    local view = setmetatable({
        environment = options.environment,
        exclusions = options.exclusions,
        rows = {},
    }, View)
    view.exclusions:OnChange(function()
        view:Refresh()
    end)
    return view
end

function View:CreateFrame(frameType, parent)
    return self.environment.CreateFrame(frameType, nil, parent)
end

function View:Build(parent, width)
    local card = self:CreateFrame("Frame", parent)
    card:SetWidth(width)
    Theme.Fill(card, "surface")
    Theme.Border(card, "divider")
    card.heading = Theme.Text(card, string.upper(ExclusionSettings.LABEL), "semibold", 12, "label")
    card.heading:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -14)
    card.hint = Theme.Text(card, ExclusionSettings.HINT, "regular", 11, "label")
    card.hint:SetPoint("TOPLEFT", card.heading, "BOTTOMLEFT", 0, -6)
    card.hint:SetPoint("RIGHT", card, "RIGHT", -16, 0)
    card.hint:SetJustifyH("LEFT")
    card.empty = Theme.Text(card, ExclusionSettings.EMPTY, "regular", 12, "muted")
    card.empty:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -ExclusionSettings.TOP - 6)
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
    row:SetHeight(ExclusionSettings.ROW_HEIGHT)
    row.name = Theme.Text(row, "", "regular", 12, "text")
    row.name:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -28, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    local remove = self:CreateFrame("Button", row)
    remove:SetSize(22, 22)
    remove:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    remove.icon = Theme.Texture(remove, "ARTWORK", Theme.TEXTURES.close, "faint")
    remove.icon:SetSize(10, 10)
    remove.icon:SetPoint("CENTER", remove, "CENTER", 0, 0)
    remove:SetScript("OnEnter", function()
        remove.icon:SetVertexColor(Theme.Color("text"))
    end)
    remove:SetScript("OnLeave", function()
        remove.icon:SetVertexColor(Theme.Color("faint"))
    end)
    remove:SetScript("OnClick", function()
        if row.entry ~= nil then
            self.exclusions:Remove(row.entry.zone, row.entry.subzone)
        end
    end)
    row.remove = remove
    self.rows[index] = row
    return row
end

function View:Refresh()
    if self.card == nil then
        return
    end
    local entries = self.exclusions:All()
    local y = ExclusionSettings.TOP
    local index
    for index = 1, #entries do
        local row = self:Row(index)
        row.entry = entries[index]
        row.name:SetText(Exclusions.Label(entries[index]))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.card, "TOPLEFT", 16, -y)
        row:SetPoint("RIGHT", self.card, "RIGHT", -16, 0)
        row:Show()
        y = y + ExclusionSettings.ROW_HEIGHT
    end
    for index = #entries + 1, #self.rows do
        self.rows[index].entry = nil
        self.rows[index]:Hide()
    end
    if #entries == 0 then
        self.card.empty:Show()
        y = y + 24
    else
        self.card.empty:Hide()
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
