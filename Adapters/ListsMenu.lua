local _, addon = ...

-- The Lists dropdown, shared by the Kit check (which ticks lists on Custom)
-- and the Mission Profile editor (which ticks them on the viewed profile).
-- Lists sit under category headings, each with a checkbox and an item
-- count, ending with "New list…". Past MENU_MAX_HEIGHT the lists scroll
-- (the mouse wheel); "New list…" stays in view below them. Ticking a list keeps the menu open; a
-- click elsewhere or Escape closes it. It is built the first time it opens.
--
-- options: environment (the WoW API table), groups (function -> the
-- category groups, as CarryState:Groups gives them), onToggle (function
-- listId, wantActive), onNewList (function: open the New list dialog).
local Theme = addon.Theme

local ListsMenu = {
    MENU_WIDTH = 260,
    MENU_ROW = 32,
    MENU_HEADING = 24,
    -- Past this height the lists scroll; New list… stays below them.
    MENU_MAX_HEIGHT = 12 * 32,
}
addon.ListsMenu = ListsMenu

local Menu = {}
Menu.__index = Menu

function ListsMenu.DrawCheckbox(box, on)
    box.fill:SetVertexColor(Theme.Color(on and "soft" or "input"))
    if on then
        box.check:Show()
    else
        box.check:Hide()
    end
end

-- A dropdown row: a checkbox, the name and the item count.
function ListsMenu.MenuButton(environment, menu)
    local item = environment.CreateFrame("Button", nil, menu)
    item:SetHeight(ListsMenu.MENU_ROW)
    item.fill = Theme.Fill(item, "selected")
    item.fill:Hide()
    item:SetScript("OnEnter", function()
        item.fill:Show()
    end)
    item:SetScript("OnLeave", function()
        item.fill:Hide()
    end)
    local box = environment.CreateFrame("Frame", nil, item)
    box:SetSize(16, 16)
    box:SetPoint("LEFT", item, "LEFT", 8, 0)
    box.fill = Theme.Fill(box, "input")
    box.edges = Theme.Border(box, "highlight")
    box.check = Theme.Texture(box, "ARTWORK", Theme.TEXTURES.check, "background")
    box.check:SetSize(12, 12)
    box.check:SetPoint("CENTER", box, "CENTER", 0, 0)
    item.box = box
    item.label = Theme.Text(item, "", "regular", 12, "text")
    item.label:SetPoint("LEFT", item, "LEFT", 34, 0)
    item.items = Theme.Text(item, "", "regular", 11, "label")
    item.items:SetPoint("RIGHT", item, "RIGHT", -8, 0)
    return item
end

function ListsMenu.Create(options)
    return setmetatable({
        environment = options.environment,
        groups = options.groups,
        onToggle = options.onToggle,
        onNewList = options.onNewList or function() end,
    }, Menu)
end

function Menu:Build()
    local environment = self.environment
    local catcher = environment.CreateFrame("Button", nil, environment.UIParent)
    catcher:SetAllPoints(environment.UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    catcher:SetScript("OnClick", function()
        self:Close()
    end)
    catcher:Hide()
    local menu = environment.CreateFrame("Frame", nil, catcher)
    menu:SetWidth(ListsMenu.MENU_WIDTH)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    menu:EnableKeyboard(true)
    menu:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then
            self:Close()
        end
    end)
    Theme.Fill(menu, "menu")
    Theme.Border(menu, "iconEdge")
    menu.headings, menu.items = {}, {}
    menu.scroll = Theme.Scroller(function(kind, parent)
        return environment.CreateFrame(kind, nil, parent)
    end, menu, ListsMenu.MENU_WIDTH - 12, ListsMenu.MENU_ROW)
    menu.scroll:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -6)
    menu.scroll:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
    menu.separator = Theme.Texture(menu, "ARTWORK", nil, "border")
    menu.separator:SetHeight(1)
    menu.newList = ListsMenu.MenuButton(environment, menu)
    menu.newList.label:SetText("New list…")
    menu.newList.box:Hide()
    menu.newList.plus = Theme.Texture(menu.newList, "ARTWORK", Theme.TEXTURES.plus, "soft")
    menu.newList.plus:SetSize(14, 14)
    menu.newList.plus:SetPoint("LEFT", menu.newList, "LEFT", 8, 0)
    menu.newList:SetScript("OnClick", function()
        self:Close()
        self.onNewList()
    end)
    self.menu, self.catcher = menu, catcher
end

-- A category or subcategory heading: just its name.
function Menu:GroupHeading(parent)
    local heading = self.environment.CreateFrame("Frame", nil, parent)
    heading:SetHeight(ListsMenu.MENU_HEADING)
    heading.label = Theme.Text(heading, "", "semibold", 11, "label")
    heading.label:SetPoint("LEFT", heading, "LEFT", 8, 0)
    return heading
end

-- Lays the dropdown out: a heading per category, a row per list.
function Menu:Fill()
    local menu = self.menu
    local content = menu.scroll.content
    local groups = self.groups()
    local y = 0
    local headingIndex, itemIndex = 1, 1
    local groupIndex
    for groupIndex = 1, #groups do
        local group = groups[groupIndex]
        local heading = menu.headings[headingIndex]
        if heading == nil then
            heading = self:GroupHeading(content)
            menu.headings[headingIndex] = heading
        end
        heading.label:SetText(string.upper(group.name))
        heading:ClearAllPoints()
        -- A subcategory's heading sits a step in, under its category's.
        heading:SetPoint("TOPLEFT", content, "TOPLEFT", 12 * (group.depth or 0), -y)
        heading:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        heading:Show()
        headingIndex = headingIndex + 1
        y = y + ListsMenu.MENU_HEADING
        local index
        for index = 1, #group.lists do
            local entry = group.lists[index]
            local item = menu.items[itemIndex]
            if item == nil then
                item = ListsMenu.MenuButton(self.environment, content)
                item:SetScript("OnClick", function()
                    if item.listId ~= nil then
                        self.onToggle(item.listId, not item.active)
                    end
                end)
                menu.items[itemIndex] = item
            end
            item.listId, item.active = entry.id, entry.active
            item.label:SetText(entry.list.name)
            local count = #entry.list.items
            item.items:SetText(count .. (count == 1 and " item" or " items"))
            ListsMenu.DrawCheckbox(item.box, entry.active)
            item:ClearAllPoints()
            -- A step in from its heading: under a subcategory, two.
            item:SetPoint("TOPLEFT", content, "TOPLEFT", 12 * ((group.depth or 0) + 1), -y)
            item:SetPoint("RIGHT", content, "RIGHT", 0, 0)
            item:Show()
            y = y + ListsMenu.MENU_ROW
            itemIndex = itemIndex + 1
        end
    end
    local index
    for index = headingIndex, #menu.headings do
        menu.headings[index]:Hide()
    end
    for index = itemIndex, #menu.items do
        menu.items[index].listId = nil
        menu.items[index]:Hide()
    end
    y = 6 + Theme.FitScroll(menu.scroll, y, ListsMenu.MENU_MAX_HEIGHT)
    if #groups > 0 then
        menu.separator:ClearAllPoints()
        menu.separator:SetPoint("TOPLEFT", menu, "TOPLEFT", 8, -y - 6)
        menu.separator:SetPoint("RIGHT", menu, "RIGHT", -8, 0)
        menu.separator:Show()
        y = y + 12
    else
        menu.separator:Hide()
    end
    menu.newList:ClearAllPoints()
    menu.newList:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -y)
    menu.newList:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
    menu.newList.label:ClearAllPoints()
    menu.newList.label:SetPoint("LEFT", menu.newList.plus, "RIGHT", 10, 0)
    y = y + ListsMenu.MENU_ROW + 6
    menu:SetHeight(y)
end

function Menu:IsShown()
    return self.catcher ~= nil and self.catcher:IsShown()
end

-- Opens it under the anchor frame, or closes it when it is already open.
function Menu:Toggle(anchor)
    if self:IsShown() then
        self:Close()
        return
    end
    if self.menu == nil then
        self:Build()
    end
    self:Fill()
    self.menu:ClearAllPoints()
    self.menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    self.catcher:Show()
end

-- Redraws it while it is open (the lists or their ticks changed).
function Menu:Refresh()
    if self:IsShown() then
        self:Fill()
    end
end

function Menu:Close()
    if self.catcher ~= nil then
        self.catcher:Hide()
    end
end
