local _, addon = ...

-- The compact view, drawn as in the canvas: the header shows the Mission
-- Profile picker, and on Custom a Lists chip (a count badge, gray at 0 and
-- gold at 1+), then Still need and Leave behind, or Squared away. The
-- picker opens a dropdown of this character's profiles; picking one sets
-- which lists are on. The Lists chip opens a dropdown of this character's
-- lists under category headings, each with a checkbox that edits Custom,
-- ending with "New list…". Profiles are set up on the Mission profiles
-- page; renaming, deleting and stopping using a list happen on My lists. It
-- Right-clicking a Still need or Leave behind row offers "Ignore on this
-- character" on the list that decided it. While anything is ignored, a dim "Ignoring N items" line sits
-- under the items; clicking it shows the ignored items, each with an ×
-- that stops ignoring it. It
-- redraws when the carry state changes (edits, bag changes, a profile
-- picked, lists checked, an item's data arriving), and tells the window
-- its height so the window fits it.
local Theme = addon.Theme

local KitCheck = {
    CHIPS_HEIGHT = 38,
    ROW_HEIGHT = 44,
    ROW_GAP = 6,
    SQUARED_HEIGHT = 230,
    LISTS_CHIP_WIDTH = 84,
    PROFILE_WIDTH = 210,
    MENU_WIDTH = addon.ListsMenu.MENU_WIDTH,
    MENU_ROW = addon.ListsMenu.MENU_ROW,
    MENU_HEADING = addon.ListsMenu.MENU_HEADING,
    PLACE_HEADING = "DON'T OPEN HERE BY ITSELF",
    FOOTER_HEIGHT = 48,
    IGNORED_LINE = 26,
    IGNORED_ROW = 28,
    IGNORE = "Ignore on this character",
    EDIT = "Edit",
    SET_STORAGE = "Set storage amount",
    -- Long lists scroll past these heights (#79).
    PROFILE_MENU_MAX = 10,
    IGNORED_MAX = 6,
    -- Kit | Supply: the switch on a character who crafts for others.
    SUPPLY_TAB_WIDTH = 78,
    -- The Storage tab's lines.
    STORAGE_TAB_EMPTY = "Nothing on your storage list yet. Manage Storage adds items.",
    NO_SOURCE_TIP = "No source set. Choose where this comes from.",
    -- The switch's own row under the header.
    SUPPLY_SWITCH_ROW = 38,
    -- The errand strip's usable width: buttons wrap onto more rows past it.
    ERRAND_WIDTH = 348,
    -- Rows of errand buttons shown before the strip scrolls.
    ERRAND_MAX_LINES = 3,
    -- The errand strip under the header (bank, merchant, mailbox).
    ERRAND_HEIGHT = 42,
    ERRAND_BUTTON_HEIGHT = 30,
    ERRAND_GAP = 8,
    ROW_MENU_WIDTH = 230,
    UNIVERSAL_NOTE = "New: a Universal list that every character shares, always on. It's on the Base loadout page.",
    NOTE_HEIGHT = 52,
    MOVING_OUT = "Moving out",
}
addon.KitCheck = KitCheck

local View = {}
View.__index = View

local ListsMenu = addon.ListsMenu
local drawCheckbox = ListsMenu.DrawCheckbox

-- options: environment, state (CarryState), itemInfo (ItemInfo),
-- onNewList (function: open the New list dialog), exclusions (Exclusions
-- store) and zone (function -> zone, subzone) for the "Don't open here"
-- menu
function KitCheck.Create(options)
    local view = setmetatable({
        environment = options.environment,
        state = options.state,
        itemInfo = options.itemInfo,
        onNewList = options.onNewList or function() end,
        -- onEdit(profileId, listId): the row menu's Edit. On Custom it gets
        -- (nil, listId) and opens that list; otherwise (profileId, listId)
        -- and opens the profile in its editor.
        onEdit = options.onEdit,
        -- onSetStorage(itemID): the row menu's Set storage amount.
        onSetStorage = options.onSetStorage,
        exclusions = options.exclusions,
        zone = options.zone,
        -- bankHint(itemID, shortfall) -> "(8 in bank)" or nil, and the age
        -- text shown on hover ("Bank seen 3 h ago").
        bankHint = options.bankHint,
        -- onMovingOut(): the Moving out button (quote card, then gone).
        onMovingOut = options.onMovingOut,
        -- Errands (optional): the one-click buttons for the open town
        -- window.
        errands = options.errands,
        -- crafter (optional): CraftButton, the Craft button in the errand bar for
        -- rows while a profession window is open.
        crafter = options.crafter,
        -- now(): the time, for Supply ages (optional).
        now = options.now,
        tab = "kit",
        supplyRows = {},
        storageTabRows = {},
        errandButtons = {},
        errandHeight = 0,
        rows = {},
    }, View)
    if view.errands ~= nil then
        view.errands:OnChange(function()
            view:Refresh()
        end)
    end
    view.state:OnChange(function()
        view:Refresh()
    end)
    view.itemInfo:OnLoaded(function()
        view:Refresh()
    end)
    return view
end

function View:CreateFrame(frameType, parent)
    return self.environment.CreateFrame(frameType, nil, parent)
end

-- The profile picker front and center, then the Lists chip (Custom only).
function View:BuildChips(page)
    self:BuildProfilePicker(page)
    self:BuildListsChip(page)
    local divider = Theme.Texture(page, "BORDER", nil, "divider")
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -KitCheck.CHIPS_HEIGHT)
    divider:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -KitCheck.CHIPS_HEIGHT)
end

-- The selected profile's name and a chevron.
function View:BuildProfilePicker(page)
    local picker = self:CreateFrame("Button", page)
    picker:SetSize(KitCheck.PROFILE_WIDTH, 26)
    picker:SetPoint("TOPLEFT", page, "TOPLEFT", 16, 0)
    Theme.Fill(picker, "raised")
    Theme.Border(picker, "border")
    -- "Mission:" then the picked profile's name.
    picker.prefix = Theme.Text(picker, "Mission:", "regular", 12, "label")
    picker.prefix:SetPoint("LEFT", picker, "LEFT", 10, 0)
    picker.label = Theme.Text(picker, "", "semibold", 12, "text")
    picker.label:SetPoint("LEFT", picker.prefix, "RIGHT", 5, 0)
    picker.label:SetPoint("RIGHT", picker, "RIGHT", -24, 0)
    picker.label:SetJustifyH("LEFT")
    picker.label:SetWordWrap(false)
    local chevron = Theme.Texture(picker, "ARTWORK", Theme.TEXTURES.chevron, "label")
    chevron:SetSize(10, 10)
    chevron:SetPoint("RIGHT", picker, "RIGHT", -8, 0)
    picker:SetScript("OnClick", function()
        self:ToggleProfileMenu()
    end)
    self.profilePicker = picker
end

-- The profile dropdown: one row per profile, Custom always last. Only one
-- is picked at a time, so there are no checkboxes: the picked one is
-- filled; clicking a name picks it and closes the dropdown.
function View:BuildProfileMenu()
    local catcher = self:CreateFrame("Button", self.environment.UIParent)
    catcher:SetAllPoints(self.environment.UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    catcher:SetScript("OnClick", function()
        self:CloseProfileMenu()
    end)
    catcher:Hide()
    local menu = self:CreateFrame("Frame", catcher)
    menu:SetWidth(KitCheck.MENU_WIDTH)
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
    menu.items = {}
    menu.scroll = Theme.Scroller(function(kind, parent)
        return self:CreateFrame(kind, parent)
    end, menu, KitCheck.MENU_WIDTH - 12, KitCheck.MENU_ROW)
    menu.scroll:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -6)
    menu.scroll:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
    self.profileMenu, self.profileCatcher = menu, catcher
end

-- reveal: scroll the picked profile into view (on opening only, so a
-- refresh while browsing keeps the scroll).
function View:FillProfileMenu(reveal)
    local menu = self.profileMenu
    local profiles = {}
    local custom
    local all = self.state:Profiles()
    local position
    for position = 1, #all do
        if all[position].custom then
            custom = all[position]
        else
            table.insert(profiles, all[position])
        end
    end
    if custom ~= nil then
        table.insert(profiles, custom)
    end
    local content = menu.scroll.content
    local y = 0
    local pickedAt
    local index
    for index = 1, #profiles do
        local profile = profiles[index]
        local item = menu.items[index]
        if item == nil then
            item = self:MenuButton(content)
            item.box:Hide()
            item.label:ClearAllPoints()
            item.label:SetPoint("LEFT", item, "LEFT", 10, 0)
            item:SetScript("OnLeave", function()
                if not item.picked then
                    item.fill:Hide()
                end
            end)
            item:SetScript("OnClick", function()
                if item.profileId ~= nil then
                    self:CloseProfileMenu()
                    self.state:SelectProfile(item.profileId)
                end
            end)
            menu.items[index] = item
        end
        item.profileId = profile.id
        item.picked = profile.selected == true
        item.label:SetText(profile.name)
        item.items:SetText("")
        if item.picked then
            item.fill:Show()
            Theme.Font(item.label, "semibold", 12, "text")
        else
            item.fill:Hide()
            Theme.Font(item.label, "regular", 12, "soft")
        end
        if item.picked then
            pickedAt = y
        end
        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        item:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        item:Show()
        y = y + KitCheck.MENU_ROW
    end
    for index = #profiles + 1, #menu.items do
        menu.items[index].profileId = nil
        menu.items[index]:Hide()
    end
    -- Custom stays last; past PROFILE_MENU_MAX rows the list scrolls, with
    -- the chosen profile in view.
    local view = Theme.FitScroll(menu.scroll, y, KitCheck.PROFILE_MENU_MAX * KitCheck.MENU_ROW)
    if pickedAt ~= nil and reveal then
        Theme.ScrollIntoView(menu.scroll, pickedAt, pickedAt + KitCheck.MENU_ROW)
    end
    menu:SetHeight(view + 12)
end

function View:ToggleProfileMenu()
    if self.profileMenu ~= nil and self.profileCatcher:IsShown() then
        self:CloseProfileMenu()
        return
    end
    if self.profileMenu == nil then
        self:BuildProfileMenu()
    end
    self:FillProfileMenu(true)
    self.profileMenu:ClearAllPoints()
    self.profileMenu:SetPoint("TOPLEFT", self.profilePicker, "BOTTOMLEFT", 0, -4)
    self.profileCatcher:Show()
end

function View:CloseProfileMenu()
    if self.profileCatcher ~= nil then
        self.profileCatcher:Hide()
    end
end

-- "Lists", a count badge and a chevron: Custom's lists, picked one by one.
function View:BuildListsChip(page)
    local chip = self:CreateFrame("Button", page)
    chip:SetSize(KitCheck.LISTS_CHIP_WIDTH, 26)
    chip:SetPoint("LEFT", self.profilePicker, "RIGHT", 6, 0)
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
    if self.exclusions ~= nil then
        self:BuildPlaceButton(page)
    end
end

-- The picker's profile name; on Custom, the Lists chip and its badge for
-- the lists checked.
function View:RefreshChips()
    local profile = self.state:SelectedProfile()
    self.profilePicker.label:SetText(profile ~= nil and profile.name or addon.Profiles.CUSTOM_NAME)
    if self.profileMenu ~= nil and self.profileCatcher:IsShown() then
        self:FillProfileMenu()
    end
    if profile ~= nil and not self.state:IsCustomSelected() then
        self.listsChip:Hide()
        self:CloseListsMenu()
        return
    end
    self.listsChip:Show()
    local names = self.state:ActiveNames()
    local badge = self.listsChip.badge
    badge.count:SetText(tostring(#names))
    if #names > 0 then
        badge.fill:SetVertexColor(Theme.Color("badgeGold"))
        badge.count:SetTextColor(Theme.Color("badgeText"))
    else
        badge.fill:SetVertexColor(Theme.Color("raised"))
        badge.count:SetTextColor(Theme.Color("label"))
    end
    if self.menu ~= nil and self.menuCatcher:IsShown() then
        self:FillListsMenu()
    end
end

-- The Lists dropdown is the shared ListsMenu widget, built on first open;
-- self.menu and self.menuCatcher point at its frames once it exists.
function View:BuildListsMenu()
    self.listsMenu = ListsMenu.Create({
        environment = self.environment,
        groups = function()
            return self.state:Groups()
        end,
        onToggle = function(listId, active)
            self.state:SetChecked(addon.Profiles.CUSTOM_ID, listId, active)
        end,
        onNewList = self.onNewList,
    })
    self.listsMenu:Build()
    self.menu, self.menuCatcher = self.listsMenu.menu, self.listsMenu.catcher
end

-- A dropdown row: a checkbox, the name and the item count.
function View:MenuButton(menu)
    return ListsMenu.MenuButton(self.environment, menu)
end

-- ⋯ at the end of the chips row: "Don't open here by itself", for this
-- subzone or the whole zone.
function View:BuildPlaceButton(page)
    local button = self:CreateFrame("Button", page)
    button:SetSize(26, 26)
    button:SetPoint("TOPRIGHT", page, "TOPRIGHT", -12, 0)
    button.icon = Theme.Texture(button, "ARTWORK", Theme.TEXTURES.more, "muted")
    button.icon:SetSize(14, 14)
    button.icon:SetPoint("CENTER", button, "CENTER", 0, 0)
    button:SetScript("OnEnter", function()
        button.icon:SetVertexColor(Theme.Color("text"))
    end)
    button:SetScript("OnLeave", function()
        button.icon:SetVertexColor(Theme.Color("muted"))
    end)
    button:SetScript("OnClick", function()
        self:TogglePlaceMenu()
    end)
    self.placeButton = button
end

function View:BuildPlaceMenu()
    local catcher = self:CreateFrame("Button", self.environment.UIParent)
    catcher:SetAllPoints(self.environment.UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    catcher:SetScript("OnClick", function()
        self:ClosePlaceMenu()
    end)
    catcher:Hide()
    local menu = self:CreateFrame("Frame", catcher)
    menu:SetWidth(KitCheck.MENU_WIDTH)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    Theme.Fill(menu, "menu")
    Theme.Border(menu, "iconEdge")
    menu.heading = Theme.Text(menu, KitCheck.PLACE_HEADING, "semibold", 11, "label")
    menu.heading:SetPoint("TOPLEFT", menu, "TOPLEFT", 12, -10)
    menu.items = {}
    local index
    for index = 1, 2 do
        local item = self:MenuButton(menu)
        item:SetPoint("TOPLEFT", menu, "TOPLEFT", 0, -KitCheck.MENU_HEADING - (index - 1) * KitCheck.MENU_ROW)
        item:SetPoint("RIGHT", menu, "RIGHT", 0, 0)
        item:SetScript("OnClick", function()
            if item.zone == nil then
                return
            end
            if item.excluded then
                self.exclusions:Remove(item.zone, item.subzone)
            else
                self.exclusions:Add(item.zone, item.subzone)
            end
            self:FillPlaceMenu()
        end)
        menu.items[index] = item
    end
    self.placeMenu, self.placeCatcher = menu, catcher
end

-- "Exclude Trade District" (when there's a subzone), then "Exclude all of
-- Stormwind City", each checked while excluded.
function View:FillPlaceMenu()
    local zone, subzone = "", ""
    if self.zone ~= nil then
        zone, subzone = self.zone()
    end
    local choices = {}
    if subzone ~= nil and subzone ~= "" and subzone ~= zone then
        table.insert(choices, { label = "Exclude " .. subzone, zone = zone, subzone = subzone })
    end
    if zone ~= nil and zone ~= "" then
        table.insert(choices, { label = "Exclude all of " .. zone, zone = zone })
    end
    local menu = self.placeMenu
    local index
    for index = 1, #menu.items do
        local item, choice = menu.items[index], choices[index]
        if choice ~= nil then
            item.zone, item.subzone = choice.zone, choice.subzone
            item.excluded = self:IsExcludedEntry(choice.zone, choice.subzone)
            item.label:SetText(choice.label)
            drawCheckbox(item.box, item.excluded)
            item:Show()
        else
            item.zone = nil
            item:Hide()
        end
    end
    menu:SetHeight(KitCheck.MENU_HEADING + #choices * KitCheck.MENU_ROW + 6)
end

function View:IsExcludedEntry(zone, subzone)
    local entries = self.exclusions:All()
    local index
    for index = 1, #entries do
        if entries[index].zone == zone and entries[index].subzone == subzone then
            return true
        end
    end
    return false
end

function View:TogglePlaceMenu()
    if self.placeMenu ~= nil and self.placeCatcher:IsShown() then
        self:ClosePlaceMenu()
        return
    end
    if self.placeMenu == nil then
        self:BuildPlaceMenu()
    end
    self:FillPlaceMenu()
    self.placeMenu:ClearAllPoints()
    self.placeMenu:SetPoint("TOPRIGHT", self.placeButton, "BOTTOMRIGHT", 0, -4)
    self.placeCatcher:Show()
end

function View:ClosePlaceMenu()
    if self.placeCatcher ~= nil then
        self.placeCatcher:Hide()
    end
end


function View:FillListsMenu()
    self.listsMenu:Fill()
end

function View:ToggleListsMenu()
    if self.listsMenu == nil then
        self:BuildListsMenu()
    end
    self.listsMenu:Toggle(self.listsChip)
end

function View:CloseListsMenu()
    if self.listsMenu ~= nil then
        self.listsMenu:Close()
    end
end

function View:BuildSquaredAway(page)
    local squared = self:CreateFrame("Frame", page)
    squared:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -KitCheck.CHIPS_HEIGHT)
    squared:SetPoint("RIGHT", page, "RIGHT", 0, 0)
    squared:SetHeight(KitCheck.SQUARED_HEIGHT)
    local ring = Theme.Texture(squared, "ARTWORK", Theme.TEXTURES.ring, "gold")
    ring:SetSize(64, 64)
    ring:SetPoint("TOP", squared, "TOP", 0, -36)
    local check = Theme.Texture(squared, "OVERLAY", Theme.TEXTURES.check, "gold")
    check:SetSize(30, 30)
    check:SetPoint("CENTER", ring, "CENTER", 0, 0)
    local heading = Theme.Text(squared, "SQUARED AWAY", "semibold", 22, "text")
    heading:SetPoint("TOP", ring, "BOTTOM", 0, -14)
    local body = Theme.Text(squared, "", "regular", 12, "muted")
    body:SetPoint("TOP", heading, "BOTTOM", 0, -10)
    body:SetWidth(300)
    body:SetJustifyH("CENTER")
    squared.body = body
    self.squared = squared
end

-- Still need and Leave behind share one list, which scrolls once it's
-- taller than MAX_HEIGHT.
function View:BuildNeed(page)
    local need = self:CreateFrame("Frame", page)
    need:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -KitCheck.CHIPS_HEIGHT - 12)
    need:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 0)
    local scroll = self:CreateFrame("ScrollFrame", need)
    scroll:SetPoint("TOPLEFT", need, "TOPLEFT", 0, 0)
    scroll:SetPoint("RIGHT", need, "RIGHT", 0, 0)
    scroll:SetHeight(1)
    local list = self:CreateFrame("Frame", scroll)
    list:SetSize(348, 1)
    scroll:SetScrollChild(list)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local range = math.max(0, (list.contentHeight or 0) - (scroll.viewHeight or 0))
        local offset = math.max(0, math.min(range, (scroll.offset or 0) - delta * (KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP)))
        scroll.offset = offset
        scroll:SetVerticalScroll(offset)
    end)
    need.scroll, need.list = scroll, list
    need.needHeading = Theme.Text(list, "", "semibold", 12, "label")
    need.leaveHeading = Theme.Text(list, "", "semibold", 12, "label")
    need.storageHeading = Theme.Text(list, "", "semibold", 12, "label")
    need.groupHeadings = {}
    self.need = need
end

function View:Build(parent)
    local page = self:CreateFrame("Frame", parent)
    page:SetAllPoints(parent)
    self.page = page
    -- Hiding the page, or its window, lets go of an open row menu and its
    -- search box's keyboard focus.
    page:SetScript("OnHide", function()
        self:CloseRowMenu()
    end)
    self:BuildChips(page)
    self:BuildErrands(page)
    self:BuildSupplySwitch(page)
    self:BuildSquaredAway(page)
    self:BuildNeed(page)
    self:BuildSupply(page)
    self:BuildStorageTab(page)
    self:BuildIgnored(page)
    self:BuildNote(page)
    if self.onMovingOut ~= nil then
        self:BuildFooter(page)
    end
    self:Refresh()
    return page
end

KitCheck.TAB_LABELS = { kit = "Kit", storage = "Storage", supply = "Supply" }

-- Kit | Storage | Supply: a segmented switch at the right of the header, styled
-- like the Base loadout's, with a gray count badge on Supply (never red:
-- alt needs aren't this character's problem). Shown only when the Supply
-- plan isn't empty.
function View:BuildSupplySwitch(page)
    local switch = self:CreateFrame("Frame", page)
    switch:SetSize(KitCheck.SUPPLY_TAB_WIDTH * 3 + 4, 28)
    -- Its own row under the header, clear of the Mission picker and the
    -- Lists chip.
    switch:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -KitCheck.CHIPS_HEIGHT - 8)
    Theme.Fill(switch, "raised")
    Theme.Border(switch, "border")
    switch.buttons = {}
    local keys = { "kit", "storage", "supply" }
    local index
    for index = 1, #keys do
        local key = keys[index]
        local button = self:CreateFrame("Button", switch)
        button:SetSize(KitCheck.SUPPLY_TAB_WIDTH, 24)
        button:SetPoint("LEFT", switch, "LEFT", 2 + (index - 1) * KitCheck.SUPPLY_TAB_WIDTH, 0)
        button.fill = Theme.Fill(button, "primary")
        button.label = Theme.Text(button, KitCheck.TAB_LABELS[key], "semibold", 12, "label")
        button.label:SetPoint("LEFT", button, "LEFT", 10, 0)
        button.key = key
        button:SetScript("OnClick", function()
            self:SelectTab(key)
        end)
        switch.buttons[key] = button
    end
    local badge = self:CreateFrame("Frame", switch.buttons.supply)
    badge:SetSize(20, 18)
    badge:SetPoint("RIGHT", switch.buttons.supply, "RIGHT", -6, 0)
    badge.fill = Theme.Fill(badge, "surface")
    badge.count = Theme.Text(badge, "0", "semibold", 11, "label")
    badge.count:SetPoint("CENTER", badge, "CENTER", 0, 0)
    switch.badge = badge
    switch:Hide()
    self.supplySwitch = switch
end

-- Shows "kit" or "supply".
function View:SelectTab(tab)
    if self.tab == tab then
        return
    end
    self.tab = tab
    self:Refresh()
end

-- The Supply groups for the plan's rows: Mailbox sends are shared out from
-- the rows with the open letter's items credited, as the Attach plan does
-- (CarryState:CreditSupply), so after an Attach the leftovers go to the next alt.
function View:BuildSupplyGroups(rows)
    local reserved = self.state.MailPromised ~= nil and self.state:MailPromised() or nil
    local credited
    if self.state.CreditSupply ~= nil then
        credited = self.state:CreditSupply(rows)
    end
    local reagentsFor
    if self.state.SupplyReagents ~= nil then
        reagentsFor = function(itemID, count)
            return self.state:SupplyReagents(itemID, count)
        end
    end
    local storageNeeds = self.state.StorageNeeds ~= nil and self.state:StorageNeeds() or nil
    return addon.SupplyGroups.Build(rows, reserved, credited, reagentsFor, storageNeeds)
end

-- groups: what the Supply tab shows; the badge counts its items.
function View:RefreshSupplySwitch(groups)
    local switch = self.supplySwitch
    local count = addon.SupplyGroups.Count(groups)
    switch:Show()
    self.switchHeight = KitCheck.SUPPLY_SWITCH_ROW
    switch.badge.count:SetText(tostring(count))
    local key, button
    for key, button in pairs(switch.buttons) do
        if key == self.tab then
            button.fill:Show()
            button.label:SetTextColor(Theme.Color("onPrimary"))
        else
            button.fill:Hide()
            button.label:SetTextColor(Theme.Color("label"))
        end
    end
end

-- The Supply list: per item, what the alts need, what you have and what to
-- craft, then each alt's part.
function View:BuildSupply(page)
    local supply = self:CreateFrame("Frame", page)
    supply:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -KitCheck.CHIPS_HEIGHT - 12)
    supply:SetPoint("RIGHT", page, "RIGHT", -16, 0)
    supply:SetHeight(1)
    -- Past MAX_HEIGHT the rows scroll, like the Kit list.
    supply.scroll = Theme.Scroller(function(kind, parent)
        return self:CreateFrame(kind, parent)
    end, supply, 348, KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP)
    supply.scroll:SetPoint("TOPLEFT", supply, "TOPLEFT", 0, 0)
    supply.scroll:SetPoint("RIGHT", supply, "RIGHT", 0, 0)
    supply:Hide()
    self.supply = supply
end

-- A group heading in the Supply list ("Bank · 2"), from a pool.
function View:SupplyHeading(index)
    self.supplyHeadings = self.supplyHeadings or {}
    if self.supplyHeadings[index] == nil then
        self.supplyHeadings[index] = Theme.Text(self.supply.scroll.content, "", "semibold", 11, "muted")
    end
    return self.supplyHeadings[index]
end

-- One Supply row, styled like a Kit row: icon tile, name, who it is for (and
-- the reagents), and the count.
function View:SupplyRow(index)
    local row = self.supplyRows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Frame", self.supply.scroll.content)
    row:SetHeight(KitCheck.ROW_HEIGHT)
    Theme.Fill(row, "surface")
    Theme.Border(row, "divider")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    -- Pinned to the top (where a 44-pixel card centers it), so a card that
    -- grows for a long detail keeps its name and icon in place.
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -7)
    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -1)
    row.name:SetPoint("RIGHT", row, "RIGHT", -70, 0)
    row.name:SetJustifyH("LEFT")
    row.detail = Theme.Text(row, "", "regular", 11, "muted")
    row.detail:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.detail:SetPoint("RIGHT", row, "RIGHT", -70, 0)
    row.detail:SetJustifyH("LEFT")
    row.count = Theme.Text(row, "", "regular", 13, "label")
    row.count:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    self.supplyRows[index] = row
    return row
end

-- "for Druid, Paladin", then " · 8 Raw Fish, 8 Mild Spices" for a craft.
function KitCheck.SupplyDetail(entry, nameOf, now)
    local text = entry.forWhom ~= "" and ("for " .. entry.forWhom) or ""
    -- A request made long ago keeps its age and is dimmed; a part for the
    -- alt's bank says so.
    if #(entry.whom or {}) > 0 and now ~= nil then
        local names = {}
        local whomIndex
        for whomIndex = 1, #entry.whom do
            local alt = entry.whom[whomIndex]
            local name = alt.name
            if (alt.storage or 0) > 0 then
                name = name .. " (for their bank)"
            end
            if alt.stale and alt.seenAt ~= nil then
                name = Theme.ColorCode("faint") .. name .. " (Asked "
                    .. addon.BankSnapshot.Ago(alt.seenAt, now) .. ")|r"
            end
            table.insert(names, name)
        end
        text = "for " .. table.concat(names, ", ")
    end
    if entry.line ~= nil then
        return text .. (text ~= "" and " · " or "") .. entry.line
    end
    local parts = {}
    local index
    for index = 1, #(entry.reagents or {}) do
        local reagent = entry.reagents[index]
        table.insert(parts, reagent.count .. " " .. tostring(nameOf ~= nil and nameOf(reagent.itemID) or reagent.itemID))
    end
    if #parts > 0 then
        text = text .. (text ~= "" and " · " or "") .. table.concat(parts, ", ")
    elseif entry.statusText ~= nil then
        text = text .. (text ~= "" and " · " or "") .. entry.statusText
    end
    return text
end

-- A Supply card's height: ROW_HEIGHT, or taller when the name and the
-- wrapped detail (many recipients or reagents) need more, so the whole
-- detail shows and the next card starts below it.
function KitCheck.SupplyRowHeight(row)
    return KitCheck.CardHeight(row, row.detail)
end

-- A card's height for its name and a second text (the detail, or Source and
-- Disposition on lines of their own). Measured when the client can; else
-- estimated from the text's lines.
function KitCheck.CardHeight(row, text)
    local nameHeight = type(row.name.GetStringHeight) == "function" and row.name:GetStringHeight() or nil
    local textHeight = type(text.GetStringHeight) == "function" and text:GetStringHeight() or nil
    if type(nameHeight) ~= "number" or type(textHeight) ~= "number" then
        local _, newlines = tostring(text.text or ""):gsub("\n", "")
        return math.max(KitCheck.ROW_HEIGHT, 8 + 14 + 3 + 13 * (newlines + 1) + 8 - 2)
    end
    -- The name starts 8 from the top, the text 3 below it, and 8 more pad
    -- the bottom.
    return math.max(KitCheck.ROW_HEIGHT, math.ceil(8 + nameHeight + 3 + textHeight + 8))
end

-- Draws the Supply list, grouped Bank / Mail to <name> / Craft / Waiting; returns its
-- height.
function View:RefreshSupply(groups)
    local top = self:HeaderHeight() + 12
    self.supply:ClearAllPoints()
    self.supply:SetPoint("TOPLEFT", self.page, "TOPLEFT", 16, -top)
    self.supply:SetPoint("RIGHT", self.page, "RIGHT", -16, 0)
    local content = self.supply.scroll.content
    self.supplyGroups = groups
    local now = self.now ~= nil and self.now() or nil
    local y, rowIndex, headingIndex = 0, 1, 1
    -- A line of its own when there is nothing to show, or the bank has never
    -- been counted.
    local message
    if self.state.StorageUnseen ~= nil and self.state:StorageUnseen() then
        message = KitCheck.OPEN_BANK_TEXT
    elseif #groups == 0 then
        message = KitCheck.SUPPLY_EMPTY_TEXT
    end
    if message ~= nil then
        local heading = self:SupplyHeading(headingIndex)
        heading:SetText(message)
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
        heading:Show()
        headingIndex = headingIndex + 1
        y = y + KitCheck.GROUP_HEADING
    end
    local groupNumber
    for groupNumber = 1, #groups do
        local group = groups[groupNumber]
        local heading = self:SupplyHeading(headingIndex)
        heading:SetText(group.label .. " · " .. #group.rows)
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
        heading:Show()
        headingIndex = headingIndex + 1
        y = y + KitCheck.GROUP_HEADING
        local index
        for index = 1, #group.rows do
            local entry = group.rows[index]
            local row = self:SupplyRow(rowIndex)
            local name, icon = self.itemInfo:Get(entry.itemID)
            row.icon:SetTexture(icon)
            row.name:SetText(name or entry.name)
            row.detail:SetText(KitCheck.SupplyDetail(entry, self.state.nameOf, now))
            row.count:SetText(tostring(entry.count))
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
            local height = KitCheck.SupplyRowHeight(row)
            row:SetHeight(height)
            row.itemID = entry.itemID
            row.group = group.kind
            row:Show()
            y = y + height + KitCheck.ROW_GAP
            rowIndex = rowIndex + 1
        end
    end
    local index
    for index = rowIndex, #self.supplyRows do
        self.supplyRows[index].itemID = nil
        self.supplyRows[index]:Hide()
    end
    for index = headingIndex, #(self.supplyHeadings or {}) do
        self.supplyHeadings[index]:Hide()
    end
    -- Only the viewport counts toward the window's height.
    local view = Theme.FitScroll(self.supply.scroll, y, KitCheck.MAX_HEIGHT)
    self.supply:SetHeight(math.max(1, view))
    return view
end

-- The Storage tab: every stored item with its amount, the bank count as
-- last seen, its state and its source. Like the Supply list, it scrolls
-- past MAX_HEIGHT.
function View:BuildStorageTab(page)
    local tab = self:CreateFrame("Frame", page)
    tab:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -KitCheck.CHIPS_HEIGHT - 12)
    tab:SetPoint("RIGHT", page, "RIGHT", -16, 0)
    tab:SetHeight(1)
    tab.scroll = Theme.Scroller(function(kind, parent)
        return self:CreateFrame(kind, parent)
    end, tab, 348, KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP)
    tab.scroll:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, 0)
    tab.scroll:SetPoint("RIGHT", tab, "RIGHT", 0, 0)
    tab:Hide()
    self.storageTab = tab
end

function View:StorageTabHeading()
    if self.storageTabHeading == nil then
        self.storageTabHeading = Theme.Text(self.storageTab.scroll.content, "", "semibold", 11, "muted")
    end
    return self.storageTabHeading
end

-- One Storage tab row: icon tile, name with the no-source warning, the
-- source line, and the bank / amount count (colored by state).
function View:StorageTabRow(index)
    local row = self.storageTabRows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Button", self.storageTab.scroll.content)
    row:SetHeight(KitCheck.ROW_HEIGHT)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            self:OpenRowMenu(row)
        end
    end)
    Theme.Fill(row, "surface")
    Theme.Border(row, "divider")
    row.storageTab = true
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -1)
    row.name:SetPoint("RIGHT", row, "RIGHT", -96, 0)
    row.name:SetJustifyH("LEFT")
    if row.name.SetWordWrap ~= nil then
        row.name:SetWordWrap(false)
    end
    row.source = Theme.Text(row, "", "regular", 11, "label")
    row.source:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.source:SetPoint("RIGHT", row, "RIGHT", -96, 0)
    row.source:SetJustifyH("LEFT")
    row.count = Theme.Text(row, "", "regular", 13, "label")
    row.count:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    row.warning = self:IconButton(row, KitCheck.WARNING_ICON)
    row:SetScript("OnEnter", function()
        addon.ItemTooltip.Show(self.environment, row, row.itemID)
    end)
    row:SetScript("OnLeave", function()
        addon.ItemTooltip.Hide(self.environment)
    end)
    self.storageTabRows[index] = row
    return row
end

-- "8 / 10" in the state's color: short (gold), full (muted), over (red).
function KitCheck.StorageCountText(row)
    if row.bank == nil then
        return Theme.ColorCode("label") .. "? / " .. tostring(row.keep) .. "|r"
    end
    local color = row.state == "short" and "gold" or (row.state == "over" and "over" or "label")
    return Theme.ColorCode(color) .. tostring(row.bank) .. "|r" .. Theme.ColorCode("label") .. " / "
        .. tostring(row.keep) .. "|r"
end

-- Draws the Storage tab; returns its height.
function View:RefreshStorageTab()
    local top = self:HeaderHeight() + 12
    local tab = self.storageTab
    tab:ClearAllPoints()
    tab:SetPoint("TOPLEFT", self.page, "TOPLEFT", 16, -top)
    tab:SetPoint("RIGHT", self.page, "RIGHT", -16, 0)
    local content = tab.scroll.content
    local rows = self.state.StorageTab ~= nil and self.state:StorageTab() or {}
    self.storageTabModel = rows
    local y = 0
    local message
    if #rows == 0 then
        message = KitCheck.STORAGE_TAB_EMPTY
    elseif self.state.StorageUnseen ~= nil and self.state:StorageUnseen() then
        message = KitCheck.OPEN_BANK_TEXT
    end
    local heading = self:StorageTabHeading()
    if message ~= nil then
        heading:SetText(message)
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
        heading:Show()
        y = y + KitCheck.GROUP_HEADING
    else
        heading:Hide()
    end
    local index
    for index = 1, #rows do
        local entry = rows[index]
        local row = self:StorageTabRow(index)
        local name, icon = self.itemInfo:Get(entry.itemID)
        row.icon:SetTexture(icon)
        row.name:SetText(name or entry.name)
        row.source:SetText(entry.line or "")
        row.count:SetText(KitCheck.StorageCountText(entry))
        row.itemID = entry.itemID
        View.PlaceIcon(row, row.warning, entry.noSource and { KitCheck.NO_SOURCE_TIP } or {}, name or entry.name, 0)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        local height = KitCheck.CardHeight(row, row.source)
        row:SetHeight(height)
        row:Show()
        y = y + height + KitCheck.ROW_GAP
    end
    for index = #rows + 1, #self.storageTabRows do
        local row = self.storageTabRows[index]
        row.itemID = nil
        row.warning.lines = nil
        row.warning:Hide()
        row:Hide()
    end
    local view = Theme.FitScroll(tab.scroll, y, KitCheck.MAX_HEIGHT)
    tab:SetHeight(math.max(1, view))
    return view
end

-- The errand strip: one button per job at the open town window ("Stash
-- 6", "Take 12"), the first in the accent color.
function View:BuildErrands(page)
    local strip = self:CreateFrame("Frame", page)
    strip:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -KitCheck.CHIPS_HEIGHT - 10)
    strip:SetPoint("RIGHT", page, "RIGHT", -16, 0)
    strip:SetHeight(KitCheck.ERRAND_BUTTON_HEIGHT)
    -- Past ERRAND_MAX_LINES rows (one Attach button per character can be
    -- many) the buttons scroll.
    strip.scroll = Theme.Scroller(function(kind, parent)
        return self:CreateFrame(kind, parent)
    end, strip, KitCheck.ERRAND_WIDTH, KitCheck.ERRAND_BUTTON_HEIGHT + KitCheck.ERRAND_GAP)
    strip.scroll:SetPoint("TOPLEFT", strip, "TOPLEFT", 0, 0)
    strip.scroll:SetPoint("RIGHT", strip, "RIGHT", 0, 0)
    strip:Hide()
    self.errandStrip = strip
end

function View:ErrandButton(index)
    local button = self.errandButtons[index]
    if button ~= nil then
        return button
    end
    button = self:CreateFrame("Button", self.errandStrip.scroll.content)
    button:SetHeight(KitCheck.ERRAND_BUTTON_HEIGHT)
    button.fill = Theme.Fill(button, "raised")
    button.edges = Theme.Border(button, "border")
    button.label = Theme.Text(button, "", "semibold", 12, "text")
    button.label:SetPoint("CENTER", button, "CENTER", 0, 0)
    local function paint(hover)
        if button.primary then
            button.fill:SetVertexColor(Theme.Color(hover and "primaryHover" or "primary"))
            button.label:SetTextColor(Theme.Color("onPrimary"))
        else
            button.fill:SetVertexColor(Theme.Color(hover and "selected" or "raised"))
            button.label:SetTextColor(Theme.Color("text"))
        end
    end
    button.paint = paint
    button:SetScript("OnEnter", function()
        paint(true)
    end)
    button:SetScript("OnLeave", function()
        paint(false)
    end)
    button:SetScript("OnClick", function()
        if button.onClick ~= nil then
            button.onClick()
        end
    end)
    self.errandButtons[index] = button
    return button
end

-- The header, the Kit | Supply row and the errand strip: where the items
-- start.
function View:HeaderHeight()
    return KitCheck.CHIPS_HEIGHT + (self.switchHeight or 0) + (self.errandHeight or 0)
end

-- The one Craft button for the errand bar, or nil: the next craftable item in
-- the open profession, own Kit work first (intermediate crafts before the
-- items that use them, deepest first, including an own intermediate with no
-- Still need row) and then Supply-only work: intermediates only the alts'
-- crafts need (deepest first), then Supply crafts for others this character
-- crafts for (craftsForAlts), in list order. Supply-only work never uses the
-- bag stock the credited plan already sends to an alt (SupplyPlan.BagsHeld). The game needs one hardware click per batch, so a click
-- crafts this item's capped batch; when that finishes (or the reagents run
-- out) the next item takes its place on the refresh. Same on either tab.
-- Returns { job, label, primary, onClick, itemID, count, wanted }.
function View:CraftSpec()
    if self.crafter == nil or self.summary == nil then
        return nil
    end
    local seen = {}
    -- recipeID (optional): the saved Craft into recipe, crafted as chosen.
    local function spec(itemID, offer, wanted, fallback, recipeID)
        local name = self.itemInfo:Get(itemID) or fallback or tostring(itemID)
        return {
            job = "craft",
            label = "Craft " .. offer.count .. " " .. name,
            primary = true,
            itemID = itemID,
            count = offer.count,
            wanted = wanted,
            recipeID = recipeID,
            onClick = function()
                self:CraftClick(itemID, offer.count)
            end,
        }
    end
    -- Own work first, then Supply-only work; inside each, intermediate
    -- crafts come before the items that use them (deepest first), then list
    -- order.
    local candidates, listed = {}, {}
    local index
    for index = 1, #(self.summary.stillNeed or {}) do
        local item = self.summary.stillNeed[index]
        local covered = false
        if self.bankHint ~= nil and item.need ~= nil then
            local _, _, isCovered = self.bankHint(item.itemID, item.need - (item.have or 0))
            covered = isCovered
        end
        listed[item.itemID] = true
        if not covered and item.craft ~= nil and item.craft.status == "known" then
            seen[item.itemID] = true
            table.insert(candidates, { item = item, order = index, depth = item.craft.depth or 0,
                own = item.supplyOnly ~= true })
        end
    end
    -- Intermediates the derivation crafts that have no Still need row, by
    -- item ID after the listed ones.
    local extra = {}
    local itemID, craft
    for itemID, craft in pairs(self.summary.crafts or {}) do
        if not listed[itemID] and (craft.depth or 0) > 0 and craft.status == "known" and (craft.crafts or 0) > 0 then
            table.insert(extra, itemID)
        end
    end
    table.sort(extra)
    for index = 1, #extra do
        seen[extra[index]] = true
        local craft = self.summary.crafts[extra[index]]
        table.insert(candidates, { item = { itemID = extra[index], craft = craft },
            order = #candidates + index, depth = craft.depth, own = (craft.ownCrafts or 0) > 0 })
    end
    table.sort(candidates, function(a, b)
        if a.own ~= b.own then
            return a.own
        end
        if a.depth ~= b.depth then
            return a.depth > b.depth
        end
        return a.order < b.order
    end)
    -- The bag stock the credited plan sends to the alts: Supply-only crafts
    -- leave it (own work comes first and may use it).
    local plan = self.supplyPlan or {}
    local held = addon.SupplyPlan.BagsHeld(self.state.CreditSupply ~= nil and self.state:CreditSupply(plan) or plan)
    for index = 1, #candidates do
        local item = candidates[index].item
        -- An intermediate's whole count goes into the crafts that use it,
        -- the alts' share included.
        local wanted = candidates[index].depth > 0 and item.craft.crafts
            or item.craft.ownCrafts or item.craft.crafts or 0
        local offer = wanted > 0 and self.crafter:Offer(item.itemID, wanted, not candidates[index].own and held or nil)
            or nil
        if offer ~= nil then
            return spec(item.itemID, offer, wanted, item.name)
        end
    end
    -- A Craft disposition's Leave behind row: the craft the surplus rounds
    -- up to, capped by what the client says is craftable.
    local leaveReserved
    for index = 1, #(self.summary.leaveBehind or {}) do
        local row = self.summary.leaveBehind[index]
        local routes = self.state:Routes(row.itemID)
        if routes.action == "craft" and not routes.undecided and self.state.CraftOffer ~= nil then
            local planned = self.state:CraftPlanFor(self.summary, row.itemID, row.extra)
            local craft = planned ~= nil and planned.plan.covered and planned.plan.count > 0 and planned.offer or nil
            if craft ~= nil then
                craft = { itemID = craft.itemID, count = planned.plan.count, recipeID = craft.recipeID }
                if leaveReserved == nil then
                    leaveReserved = {}
                    local itemID, requirement
                    for itemID, requirement in pairs(self.state:Requirements()) do
                        if (requirement.min or 0) > 0 then
                            leaveReserved[itemID] = requirement.min
                        end
                    end
                end
                -- What the Kit needs stays in the bags, the recipe's other
                -- reagents included: the craft uses only what is left over
                -- (CraftPlan takes its share out of the bank on top).
                local offer = self.crafter:Offer(craft.itemID, craft.count, leaveReserved, craft.recipeID)
                if offer ~= nil then
                    return spec(craft.itemID, offer, craft.count, row.name, craft.recipeID)
                end
            end
        end
    end
    local groups = self:BuildSupplyGroups(plan)
    local groupNumber
    for groupNumber = 1, #groups do
        if groups[groupNumber].kind == "craft" then
            for index = 1, #groups[groupNumber].rows do
                local entry = groups[groupNumber].rows[index]
                -- Only what this character's own source lets it craft for
                -- the alts (not Vendor, AH or From).
                if not seen[entry.itemID] and entry.eligible then
                    local offer, wanted = self.crafter:OfferForItems(entry.itemID, entry.count, held)
                    if offer ~= nil then
                        return spec(entry.itemID, offer, wanted, entry.name)
                    end
                end
            end
        end
    end
    return nil
end

-- The "Craft N <item> for storage" button, or nil: the first storage
-- shortfall sourced Craft (self) whose recipe is known and craftable now.
-- Not a primary (red) button: it can be skipped. Returns { job, label,
-- primary, section, onClick, itemID, count, wanted }.
function View:StorageCraftSpec()
    if self.crafter == nil or self.state.StorageNeeds == nil then
        return nil
    end
    local needs = self.state:StorageNeeds()
    -- The craft leaves in the bags what the Kit carries, its own crafts'
    -- reagents included.
    local reserved
    local index
    for index = 1, #needs do
        local need = needs[index]
        -- What is already in the mail to the bank is not crafted again.
        local uncovered = need.need - (need.inMail ~= nil and need.inMail.count or 0)
        if uncovered > 0 and self.state:Routes(need.itemID).source == "craft" then
            if reserved == nil then
                reserved = {}
                local itemID, requirement
                for itemID, requirement in pairs(self.state:Requirements()) do
                    if (requirement.min or 0) > 0 then
                        reserved[itemID] = requirement.min
                    end
                end
            end
            local offer, wanted = self.crafter:OfferForItems(need.itemID, uncovered, reserved)
            if offer ~= nil then
                local itemID = need.itemID
                local name = self.itemInfo:Get(itemID) or need.name or tostring(itemID)
                return {
                    job = "craftStorage",
                    label = "Craft " .. offer.count .. " " .. name .. " for storage",
                    primary = false,
                    section = "storage",
                    itemID = itemID,
                    count = offer.count,
                    wanted = wanted,
                    onClick = function()
                        local current = self:StorageCraftSpec()
                        if current == nil or current.itemID ~= itemID then
                            self:Refresh()
                            return
                        end
                        self.crafter:Craft(itemID, current.wanted, math.min(offer.count, current.count))
                    end,
                }
            end
        end
    end
    return nil
end

-- A Craft button click: plans again from the current state and crafts only
-- when the same item is still next, never more than the button showed
-- (`shown`) nor than the new plan wants and the reagents allow.
function View:CraftClick(itemID, shown)
    self.summary = self.state:Summary()
    self.supplyPlan = self.state.Supply ~= nil and self.state:Supply(self.now ~= nil and self.now() or nil) or {}
    local current = self:CraftSpec()
    if current == nil or current.itemID ~= itemID then
        self:Refresh()
        return
    end
    self.crafter:Craft(itemID, current.wanted, math.min(shown, current.count), current.recipeID)
end

-- Draws the errand buttons; sets errandHeight (0 with none).
function View:RefreshErrands()
    local buttons = self.errands ~= nil and self.errands:Buttons() or {}
    local craft = self:CraftSpec()
    if craft ~= nil then
        table.insert(buttons, craft)
    end
    -- The storage buttons come last, apart from the need buttons.
    local storageCraft = self:StorageCraftSpec()
    if storageCraft ~= nil then
        table.insert(buttons, storageCraft)
    end
    local x, line = 0, 0
    local index
    for index = 1, #buttons do
        local spec = buttons[index]
        local button = self:ErrandButton(index)
        button.job, button.onClick, button.primary = spec.job, spec.onClick, spec.primary == true
        button.label:SetText(spec.label)
        local width = button.label:GetStringWidth()
        width = math.max(96, (type(width) == "number" and width or #spec.label * 7) + 28)
        width = math.min(width, KitCheck.ERRAND_WIDTH)
        -- Past the strip's width the buttons wrap onto another row (one
        -- Attach button per character can be many).
        if x > 0 and x + width > KitCheck.ERRAND_WIDTH then
            x, line = 0, line + 1
        end
        button:SetWidth(width)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", self.errandStrip.scroll.content, "TOPLEFT", x,
            -line * (KitCheck.ERRAND_BUTTON_HEIGHT + KitCheck.ERRAND_GAP))
        button.line = line
        button.paint(false)
        button:Show()
        x = x + width + KitCheck.ERRAND_GAP
    end
    for index = #buttons + 1, #self.errandButtons do
        self.errandButtons[index].onClick = nil
        self.errandButtons[index]:Hide()
    end
    self.errandStrip:ClearAllPoints()
    self.errandStrip:SetPoint("TOPLEFT", self.page, "TOPLEFT", 16,
        -KitCheck.CHIPS_HEIGHT - (self.switchHeight or 0) - 10)
    self.errandStrip:SetPoint("RIGHT", self.page, "RIGHT", -16, 0)
    if #buttons > 0 then
        local rowStep = KitCheck.ERRAND_BUTTON_HEIGHT + KitCheck.ERRAND_GAP
        -- Only the viewport counts toward the header.
        local view = Theme.FitScroll(self.errandStrip.scroll, KitCheck.ERRAND_BUTTON_HEIGHT + line * rowStep,
            KitCheck.ERRAND_BUTTON_HEIGHT + (KitCheck.ERRAND_MAX_LINES - 1) * rowStep)
        self.errandStrip:SetHeight(view)
        self.errandStrip:Show()
        self.errandHeight = KitCheck.ERRAND_HEIGHT + view - KitCheck.ERRAND_BUTTON_HEIGHT
    else
        self.errandStrip:Hide()
        self.errandHeight = 0
    end
    -- Everything under the header moves down to make room.
    local top = self:HeaderHeight()
    self.squared:ClearAllPoints()
    self.squared:SetPoint("TOPLEFT", self.page, "TOPLEFT", 0, -top)
    self.squared:SetPoint("RIGHT", self.page, "RIGHT", 0, 0)
    self.need:ClearAllPoints()
    self.need:SetPoint("TOPLEFT", self.page, "TOPLEFT", 16, -top - 12)
    self.need:SetPoint("BOTTOMRIGHT", self.page, "BOTTOMRIGHT", -16, 0)
end

-- Moving out: the one accent button, at the bottom right.
function View:BuildFooter(page)
    local button = self:CreateFrame("Button", page)
    button:SetSize(116, 30)
    button:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 12)
    local label = Theme.Text(button, KitCheck.MOVING_OUT, "semibold", 12, "text")
    label:SetPoint("CENTER", button, "CENTER", 0, 0)
    Theme.Primary(button, label)
    button:SetScript("OnClick", function()
        self.onMovingOut()
    end)
    button.label = label
    self.movingOut = button
end

function View:FooterHeight()
    return self.onMovingOut ~= nil and KitCheck.FOOTER_HEIGHT or 0
end

-- One row: icon tile, name, the list that set it, and the numbers.
function View:Row(index)
    local row = self.rows[index]
    if row ~= nil then
        return row
    end
    local list = self.need.list
    row = self:CreateFrame("Button", list)
    row:SetHeight(KitCheck.ROW_HEIGHT)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            self:OpenRowMenu(row)
        end
    end)
    Theme.Fill(row, "surface")
    Theme.Border(row, "divider")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.name = Theme.Text(row, "", "semibold", 12, "text")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -1)
    row.name:SetPoint("RIGHT", row, "RIGHT", -96, 0)
    row.name:SetJustifyH("LEFT")
    if row.name.SetWordWrap ~= nil then
        row.name:SetWordWrap(false)
    end
    row.source = Theme.Text(row, "", "regular", 11, "label")
    row.source:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.count = Theme.Text(row, "", "regular", 13, "label")
    row.count:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    -- Under the count, quietly: where to get it (Still need) or what to do
    -- with the extra (Leave behind).
    row.route = Theme.Text(row, "", "regular", 11, "label")
    row.route:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -10, 7)
    row.route:SetJustifyH("RIGHT")
    row.route:Hide()
    -- "(8 in bank)" after the source; hovering it shows the bank's age.
    local bank = self:CreateFrame("Button", row)
    bank:SetHeight(14)
    bank:SetPoint("LEFT", row.source, "RIGHT", 6, 0)
    bank.text = Theme.Text(bank, "", "regular", 11, "muted")
    bank.text:SetPoint("LEFT", bank, "LEFT", 0, 0)
    bank.text:SetPoint("RIGHT", bank, "RIGHT", 0, 0)
    bank.text:SetJustifyH("LEFT")
    if bank.text.SetWordWrap ~= nil then
        bank.text:SetWordWrap(false)
    end
    bank:SetScript("OnEnter", function()
        local tooltip = self.environment.GameTooltip
        if type(tooltip) == "table" and bank.age ~= nil then
            tooltip:SetOwner(bank, "ANCHOR_TOP")
            tooltip:SetText(bank.age, 1, 1, 1)
            tooltip:Show()
        end
    end)
    bank:SetScript("OnLeave", function()
        addon.ItemTooltip.Hide(self.environment)
    end)
    bank:Hide()
    row.bank = bank
    -- A yellow warning beside the name on an unscanned Craft (self) row, and a
    -- blue info icon on a From / Crafted on row; each one's tooltip carries
    -- the text that used to sit inline.
    row.warning = self:IconButton(row, KitCheck.WARNING_ICON)
    row.info = self:IconButton(row, KitCheck.INFO_ICON)
    row:SetScript("OnEnter", function()
        addon.ItemTooltip.Show(self.environment, row, row.itemID)
        local tooltip = self.environment.GameTooltip
        if type(tooltip) == "table" and type(tooltip.AddLine) == "function" then
            local lines = {}
            if row.sourceAge ~= nil then
                table.insert(lines, row.sourceAge)
            end
            local index
            for index = 1, #(row.tooltipLines or {}) do
                table.insert(lines, row.tooltipLines[index])
            end
            for index = 1, #lines do
                pcall(tooltip.AddLine, tooltip, lines[index], 1, 1, 1)
            end
            if #lines > 0 then
                pcall(tooltip.Show, tooltip)
            end
        end
    end)
    row:SetScript("OnLeave", function()
        addon.ItemTooltip.Hide(self.environment)
    end)
    self.rows[index] = row
    return row
end

-- A small mouse-enabled icon button on a row (hidden until a row shows it),
-- whose tooltip is its `lines`: a title, then any further lines.
function View:IconButton(row, path)
    local button = self:CreateFrame("Button", row)
    button:SetSize(14, 14)
    if row.name ~= nil then
        button:SetPoint("LEFT", row.name, "LEFT", 0, 0)
    end
    button.texture = button:CreateTexture(nil, "OVERLAY")
    button.texture:SetAllPoints(button)
    button.texture:SetTexture(path)
    button:SetScript("OnEnter", function()
        local tooltip = self.environment.GameTooltip
        local lines = button.lines or {}
        if type(tooltip) == "table" and #lines > 0 then
            tooltip:SetOwner(button, "ANCHOR_TOP")
            tooltip:SetText(lines[1], 1, 1, 1)
            local index
            for index = 2, #lines do
                pcall(tooltip.AddLine, tooltip, lines[index], 1, 1, 1)
            end
            tooltip:Show()
        end
    end)
    button:SetScript("OnLeave", function()
        addon.ItemTooltip.Hide(self.environment)
    end)
    button:Hide()
    return button
end

-- Puts an icon button beside the item name, `offset` pixels past the name's
-- end (so a second icon sits clear of the first), or hides it when it has no
-- lines. Returns the offset for the next icon.
function View.PlaceIcon(row, button, lines, name, offset)
    if offset == 0 then
        -- The first icon call of a row's pass: nothing reserved yet.
        View.ReserveName(row, 0)
    end
    if lines == nil or #lines == 0 then
        button.lines = nil
        button:Hide()
        return offset
    end
    button.lines = lines
    button:ClearAllPoints()
    -- The icons take room off the name's right end, so the name truncates
    -- before them and they sit after the visible text.
    local reserve = offset + 18 + 4
    View.ReserveName(row, reserve)
    local width = tonumber((row.name:GetStringWidth())) or (#tostring(name) * 6)
    local rowWidth = type(row.GetWidth) == "function" and tonumber((row:GetWidth())) or nil
    if rowWidth ~= nil and rowWidth > 0 then
        width = math.min(width, math.max(0, rowWidth - KitCheck.NAME_LEFT - KitCheck.NAME_RIGHT - reserve))
    else
        width = math.min(width, 150)
    end
    button:SetPoint("LEFT", row.name, "LEFT", width + 4 + offset, 0)
    button:Show()
    return offset + 18
end

-- Name's left start (icon tile + gaps) and right margin (the count) in a Kit row.
KitCheck.NAME_LEFT = 48
KitCheck.NAME_RIGHT = 96

-- Pulls the name's right edge in by `reserve` pixels (icons sit there).
function View.ReserveName(row, reserve)
    if row.nameReserve == reserve then
        return
    end
    row.nameReserve = reserve
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -1)
    row.name:SetPoint("RIGHT", row, "RIGHT", -(KitCheck.NAME_RIGHT + reserve), 0)
end

KitCheck.PlaceIcon = View.PlaceIcon
-- The same icon button, for pages that put one beside a heading.
KitCheck.IconButton = View.IconButton

-- "12 / 20": the count carried in the short color, the need muted.
function KitCheck.CountText(have, need)
    return Theme.ColorCode("short") .. tostring(have) .. "|r" .. Theme.ColorCode("label") .. " / "
        .. tostring(need) .. "|r"
end

-- "8 (carry 20)" or "12 (limit 0)": how many to leave behind in the over
-- color, then the rule it's over, muted.
function KitCheck.LeaveText(extra, mode, max)
    return Theme.ColorCode("over") .. tostring(extra) .. "|r" .. Theme.ColorCode("label") .. " ("
        .. (mode == "limit" and "limit " or "carry ") .. tostring(max) .. ")|r"
end

-- The Leave behind rows with what tops up the bank (summary.storing) on
-- them as `stash`. An item the bank wants all of still has a row, with
-- extra 0. By name, then item ID.
function KitCheck.LeaveRows(summary)
    local rows, byItem = {}, {}
    local function copy(item)
        local row = {}
        local key, value
        for key, value in pairs(item) do
            row[key] = value
        end
        return row
    end
    local index
    for index = 1, #summary.leaveBehind do
        local row = copy(summary.leaveBehind[index])
        row.stash = 0
        byItem[row.itemID] = row
        table.insert(rows, row)
    end
    for index = 1, #(summary.storing or {}) do
        local item = summary.storing[index]
        local row = byItem[item.itemID]
        if row == nil then
            row = copy(item)
            row.extra, row.stash = 0, 0
            byItem[row.itemID] = row
            table.insert(rows, row)
        end
        row.stash = row.stash + item.extra
    end
    table.sort(rows, function(a, b)
        local nameA, nameB = string.lower(a.name or ""), string.lower(b.name or "")
        if nameA ~= nameB then
            return nameA < nameB
        end
        return a.itemID < b.itemID
    end)
    return rows
end

-- A Leave behind row's count when part of it tops up the bank: "Stash 5 ·
-- Sell 25", or "Stash 30" when it all goes to the bank (a Bank disposition
-- stashes the rest too).
function KitCheck.StashText(stash, extra, routes, label)
    local text
    if (extra or 0) <= 0 then
        text = "Stash " .. tostring(stash)
    elseif not routes.undecided and (routes.action == nil or routes.action == "bank") then
        text = "Stash " .. tostring(stash + extra)
    else
        text = "Stash " .. tostring(stash) .. " · " .. (label or addon.RowRoutes.ActionLabel(routes)) .. " " .. tostring(extra)
    end
    return Theme.ColorCode("over") .. text .. "|r"
end

-- Stock alert icon, present on WoW Forever and Retail.
KitCheck.WARNING_ICON = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"
-- Stock blue "i" icon (unverified on both clients; not used elsewhere here).
KitCheck.INFO_ICON = "Interface\\FriendsFrame\\InformationIcon"

-- The warning icon's tooltip on an unscanned Craft (self) row: what to do,
-- then the professions not read yet. Empty when there's no warning.
function View.WarningLines(item, routes, uncovered)
    if uncovered and (item.extra or 0) > 0 then
        return { addon.RowRoutes.CRAFT_UNCOVERED }
    end
    if routes ~= nil and routes.undecided and (item.extra or 0) > 0 then
        return { addon.RowRoutes.UNDECIDED_TIP }
    end
    if item.craft == nil or item.craft.status ~= "unscanned" then
        return {}
    end
    local lines = { addon.DerivedNeeds.STATUS_TEXT.unscanned }
    if #(item.craft.professionNames or {}) > 0 then
        table.insert(lines, "Not read yet: " .. table.concat(item.craft.professionNames, ", "))
    end
    return lines
end

KitCheck.SECTION_HEADING = 20
KitCheck.SECTION_GAP = 14
KitCheck.GROUP_HEADING = 18
KitCheck.OPEN_BANK_TEXT = "Open your bank once so EDC can count it."
KitCheck.SUPPLY_EMPTY_TEXT = "Nothing to supply right now."
KitCheck.MAX_HEIGHT = 8 * (KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP)

-- The line under a row's name: the list that set it, and for a derived
-- reagent what it's for ("Base · for Cooked Fish", or just "for Cooked Fish"
-- when only a recipe wants it).
function View.SourceText(item, nameOf)
    local forText = item.derived ~= nil and addon.DerivedNeeds.ForText(item.derived, nameOf) or nil
    if forText == nil then
        return item.source or ""
    end
    if item.sourceDerived or item.source == nil then
        return forText
    end
    return tostring(item.source) .. " · " .. forText
end

-- Extra lines for a row's tooltip: each recipe a derived reagent is for,
-- and on an unscanned Craft (self) row, the professions not read yet.
function View.TooltipLines(item, nameOf)
    local lines = {}
    if item.derived ~= nil then
        lines = addon.DerivedNeeds.DetailLines(item.derived, nameOf)
    end
    if item.craft ~= nil and item.craft.status == "unscanned" and #(item.craft.professionNames or {}) > 0 then
        table.insert(lines, "Not read yet: " .. table.concat(item.craft.professionNames, ", "))
    end
    return lines
end

KitCheck.WarningLines = View.WarningLines

-- A Leave behind row's action label: "Craft N x <output>" when the Craft
-- disposition has a known recipe, else ActionLabel.
function View:LeaveLabel(item, routes)
    if routes.action == "craft" and routes.actionRecipe ~= nil and not routes.undecided then
        local planned = self.state:CraftPlanFor(self.summary, item.itemID, item.extra)
        if planned ~= nil and not planned.plan.covered and (item.extra or 0) > 0 then
            return addon.RowRoutes.CRAFT_UNCOVERED
        end
        local offer = planned ~= nil and planned.offer or nil
        if planned ~= nil and planned.plan.count == 0 and planned.plan.stash > 0 then
            -- Under the storage amount: nothing to craft, it all tops up the bank.
            return addon.RowRoutes.ActionLabel({ action = "bank" })
        end
        if offer ~= nil and planned.plan.count > 0 then
            local name = self.state.nameOf ~= nil and self.state.nameOf(offer.itemID) or nil
            local label = addon.RowRoutes.CraftLabel(planned.plan.count, name or ("item " .. tostring(offer.itemID)))
            if planned.plan.stash > 0 then
                label = label .. " · Stash " .. tostring(planned.plan.stash)
            end
            return label
        end
    end
    return addon.RowRoutes.ActionLabel(routes)
end

-- "Need 2 more Heavy Silk Thread to craft" for a Craft into Leave behind row
-- whose other reagents the bags and bank can't cover, else nil.
function View:CraftShortText(item)
    local routes = self.state:Routes(item.itemID)
    if routes.action ~= "craft" or routes.undecided or (item.extra or 0) <= 0 then
        return nil
    end
    local planned = self.state:CraftPlanFor(self.summary, item.itemID, item.extra)
    if planned == nil then
        return nil
    end
    return addon.RecipeBook.MissingText(planned.plan.missing, self.state.nameOf)
end

-- The tools a craft is missing and the places it stands at (CraftTools),
-- for the craft row: a Craft source need's own row, or a Craft into Leave
-- behind row (the crafted item's). Nil for any other row.
function View:CraftNote(section, item)
    local notes = self.summary ~= nil and self.summary.craftNotes or nil
    if notes == nil then
        return nil
    end
    local routes = self.state:Routes(item.itemID)
    if section == "leave" then
        if routes.action == "craft" and not routes.undecided and self.state.CraftOffer ~= nil then
            local offer = self.state:CraftOffer(item.itemID, item.extra)
            return offer ~= nil and notes[offer.itemID] or nil
        end
        return nil
    end
    if routes.source == "craft" and item.craft ~= nil then
        return notes[item.itemID]
    end
    return nil
end

-- The quiet label under a row's count: the source on Still need ("Vendor",
-- "Craft", "Thrall · 2 in bank, 10 on hand"), unless this character's own
-- bank covers it; the action on Leave behind ("Bank", "Mail to Thrall").
-- A forgotten character keeps its name, dimmed, and the row acts as no
-- source or Bank. Returns the label and true when it names a forgotten
-- character.
function View:RouteLabel(section, item, covered)
    local RowRoutes = addon.RowRoutes
    local routes = self.state:Routes(item.itemID)
    if section == "leave" then
        if routes.actionForgotten then
            return "Bank · " .. tostring(routes.actionName) .. " " .. RowRoutes.FORGOTTEN, true
        end
        return self:LeaveLabel(item, routes), false
    end
    if covered then
        return nil, false
    end
    if routes.sourceForgotten then
        return tostring(routes.sourceName) .. " " .. RowRoutes.FORGOTTEN, true
    end
    if routes.source == "craftedOn" or routes.source == "from" then
        -- Carried by the blue info icon beside the name, not inline.
        return nil, false
    end
    -- Craft (self): "Craft 5", or why EDC can't work it out.
    if routes.source == "craft" and item.craft ~= nil and item.craft.status ~= "unscanned" then
        local text = addon.DerivedNeeds.CraftText(item.craft)
        if text ~= nil then
            return text, false
        end
    end
    return RowRoutes.SourceLabel(routes), false
end

-- The info icon's tooltip lines on a From / Crafted on Still need row: the
-- source's stock ("Thrall · 2 in bank, 10 on hand"), then how old that is.
-- Empty otherwise.
function View:InfoLines(section, item, covered)
    if section ~= "need" or covered then
        return {}
    end
    local routes = self.state:Routes(item.itemID)
    if routes.sourceForgotten or (routes.source ~= "craftedOn" and routes.source ~= "from") then
        return {}
    end
    local inBank, onHand = self.state:Stock(routes.sourceCharacter, item.itemID)
    local lines = { addon.CharacterSnapshot.SourceText(routes.sourceName, inBank, onHand) }
    if routes.source == "from" then
        local age = self.state:SourceAge(routes.sourceCharacter, self.now ~= nil and self.now() or nil)
        if age ~= nil then
            table.insert(lines, age)
        end
    end
    return lines
end

-- "20 in the mail from Alfred · check your mail" for an item with letters on
-- their way (item.inMail = { count, from = { names } }): the pill's tooltip.
function KitCheck.MailText(inMail)
    return inMail.count .. " in the mail from " .. table.concat(inMail.from, ", ") .. " · check your mail"
end

-- The short pill beside the source: "20 in mail" (MailText on hover).
function KitCheck.MailPill(inMail)
    return inMail.count .. " in mail"
end

-- The widest a row's hint pill grows, so it never reaches the count and
-- route column; longer text is cut short.
KitCheck.HINT_MAX_WIDTH = 120
-- Width a For Storage card leaves its Source / Disposition text: the list
-- (348) less the icon and name inset (48) and the count (96).
KitCheck.STORAGE_SOURCE_ROOM = 204

-- Shows `hint` in a row's pill after its source (hovering shows `tip`), or
-- hides the pill when hint is nil.
function View.ShowHint(row, hint, tip)
    if hint == nil then
        row.bank.age = nil
        row.bank:Hide()
        return
    end
    row.bank.text:SetText(hint)
    row.bank.age = tip
    local measured = row.bank.text:GetStringWidth()
    local width = tonumber(measured) or (#hint * 6)
    row.bank:SetWidth(math.min(KitCheck.HINT_MAX_WIDTH, math.max(20, width)))
    row.bank:Show()
end

-- A place group's heading inside a section ("Vendor · 3"), from the pool.
function View:PlaceHeading(index)
    local headings = self.need.groupHeadings
    if headings[index] == nil then
        headings[index] = Theme.Text(self.need.list, "", "semibold", 11, "muted")
    end
    return headings[index]
end

-- Lays out one section from y (going down), its rows grouped by place
-- (RowRoutes.NeedGroup / LeaveGroup) under small headings. A row's quiet
-- route label steps aside when its group heading already says it. Returns
-- the next y, row index and group heading index.
function View:Section(heading, title, items, countText, y, rowIndex, groupIndex)
    local list = self.need.list
    local RowRoutes = addon.RowRoutes
    if #items == 0 then
        heading:Hide()
        return y, rowIndex, groupIndex
    end
    if y > 0 then
        y = y + KitCheck.SECTION_GAP
    end
    heading:SetText(title .. " · " .. #items)
    heading:ClearAllPoints()
    heading:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
    heading:Show()
    y = y + KitCheck.SECTION_HEADING
    local section = items[1].need ~= nil and "need" or "leave"
    local prepared = {}
    local index
    for index = 1, #items do
        local item = items[index]
        local entry = { item = item }
        if self.bankHint ~= nil and item.need ~= nil then
            local banked
            entry.hint, entry.age, entry.covered, banked = self.bankHint(item.itemID, item.need - (item.have or 0))
            banked = banked or 0
            if not entry.covered and banked > 0 then
                -- Bank first: the bank's part sits under Bank (what Take
                -- fetches), the remainder under the item's source, counted
                -- as it will stand once the bank part is in the bags.
                local have = item.have or 0
                entry.covered = true
                entry.countHave, entry.countNeed = have, have + banked
                table.insert(prepared, entry)
                entry = { item = item, remainder = true, countHave = have + banked, countNeed = item.need }
            end
        end
        -- What is in the mail: the hint says so; a row it covers whole sits
        -- under "In the mail" (it is not carried yet, so the Kit stays short).
        if entry.hint == nil and item.inMail ~= nil then
            entry.hint, entry.age = KitCheck.MailPill(item.inMail), KitCheck.MailText(item.inMail)
            -- A remainder row counts the bank part as in the bags already.
            entry.mailed = (entry.countHave or item.have or 0) + item.inMail.count >= (item.need or 0)
        end
        table.insert(prepared, entry)
    end
    local groups = RowRoutes.Groups(prepared, function(entry)
        local routes = self.state:Routes(entry.item.itemID)
        if section == "need" then
            if entry.mailed and not entry.covered then
                return RowRoutes.MAIL_GROUP, RowRoutes.MAIL_LABEL, RowRoutes.MAIL_RANK
            end
            return RowRoutes.NeedGroup(routes, entry.covered)
        end
        if (entry.item.extra or 0) <= 0 then
            -- All of it tops up the bank.
            return RowRoutes.LeaveGroup({ action = "bank" })
        end
        return RowRoutes.LeaveGroup(routes)
    end)
    local groupNumber
    for groupNumber = 1, #groups do
        local group = groups[groupNumber]
        local label = self:PlaceHeading(groupIndex)
        label:SetText(group.label .. " · " .. #group.items)
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", list, "TOPLEFT", 2, -y)
        label:Show()
        groupIndex = groupIndex + 1
        y = y + KitCheck.GROUP_HEADING
        for index = 1, #group.items do
            local entry = group.items[index]
            local item = entry.item
            local row = self:Row(rowIndex)
            local name, icon = self.itemInfo:Get(item.itemID)
            row.itemID = item.itemID
            -- A stored item on no carry list: its menu still sets the
            -- disposition, as on the For Storage rows.
            row.storage = item.storageOnly == true or nil
            row.sourceId = item.sourceId
            row.icon:SetTexture(icon)
            row.name:SetText(name)
            row.source:SetText(View.SourceText(item, self.state.nameOf))
            -- Rows are pooled: undo a For Storage card's width and height.
            row.source:SetWidth(0)
            -- ...and the clip a Craft shortfall line put on it.
            if row.source.SetWordWrap ~= nil then
                row.source:SetWordWrap(true)
            end
            row:SetHeight(KitCheck.ROW_HEIGHT)
            if entry.countNeed ~= nil then
                row.count:SetText(KitCheck.CountText(entry.countHave, entry.countNeed))
            else
                row.count:SetText(countText(item))
            end
            local hint, age, covered = entry.hint, entry.age, entry.covered
            row.section = section
            row.entry = item.entry
            row.derived = item.derived
            row.listName = item.source
            row.group = group.label
            -- Own bank first: when it covers the shortfall, the bank hint says
            -- so and the source steps aside.
            local route, forgotten = self:RouteLabel(row.section, item, covered)
            if route == group.label or (section == "leave" and (item.extra or 0) <= 0) then
                route = nil
            end
            row.routeForgotten = forgotten
            row.sourceAge = nil
            row.tooltipLines = View.TooltipLines(item, self.state.nameOf)
            local note = not covered and self:CraftNote(section, item) or nil
            local placeText = addon.CraftTools ~= nil and addon.CraftTools.PlaceText(note) or nil
            if placeText ~= nil and route ~= addon.RowRoutes.CRAFT_UNCOVERED then
                route = route ~= nil and (route .. " · " .. placeText) or placeText
            end
            local warnings = covered and {} or View.WarningLines(item, section == "leave" and self.state:Routes(item.itemID) or nil, section == "leave" and route == addon.RowRoutes.CRAFT_UNCOVERED)
            local missingText = addon.CraftTools ~= nil and addon.CraftTools.MissingText(note) or nil
            if missingText ~= nil then
                table.insert(warnings, 1, missingText)
            end
            -- A Craft into the bags and bank can't supply the recipe's other
            -- reagents for: nothing is crafted, and the red line says why.
            local short = section == "leave" and not covered and self:CraftShortText(item) or nil
            if short ~= nil then
                table.insert(warnings, 1, short)
                row.source:SetText(row.source:GetText() .. (row.source:GetText() ~= "" and " · " or "")
                    .. Theme.ColorCode("over") .. short .. "|r")
                -- Bounded to one clipped line so it cannot run under the
                -- count and route; the warning tooltip keeps the full text.
                if row.source.SetWordWrap ~= nil then
                    row.source:SetWordWrap(false)
                end
                local shown = row.source:GetStringWidth()
                row.source:SetWidth(math.min(type(shown) == "number" and shown + 2 or KitCheck.STORAGE_SOURCE_ROOM,
                    KitCheck.STORAGE_SOURCE_ROOM))
            end
            local offset = View.PlaceIcon(row, row.warning, warnings, name, 0)
            View.PlaceIcon(row, row.info, self:InfoLines(row.section, item, covered), name, offset)
            if not covered and section == "need" then
                local routes = self.state:Routes(item.itemID)
                if routes.source == "from" then
                    row.sourceAge = self.state:SourceAge(routes.sourceCharacter, self.now ~= nil and self.now() or nil)
                end
            end
            row.count:ClearAllPoints()
            if route ~= nil then
                row.route:SetText(route)
                row.route:SetTextColor(Theme.Color(route == addon.RowRoutes.CRAFT_UNCOVERED and "over"
                    or (row.routeForgotten and "faint" or "label")))
                row.route:Show()
                row.count:SetPoint("TOPRIGHT", row, "TOPRIGHT", -10, -7)
            else
                row.route:SetText("")
                row.route:Hide()
                row.count:SetPoint("RIGHT", row, "RIGHT", -10, 0)
            end
            View.ShowHint(row, hint, age)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
            row:SetPoint("RIGHT", list, "RIGHT", 0, 0)
            row:Show()
            y = y + KitCheck.ROW_HEIGHT + KitCheck.ROW_GAP
            rowIndex = rowIndex + 1
        end
    end
    return y, rowIndex, groupIndex
end

-- The For Storage section from y: one row per storage shortfall (what the
-- bank is short of, sourced like a need) and per overage to take out of the
-- bank (what a disposition sends elsewhere), or the open-the-bank line when
-- the bank has never been seen. Returns the next y and row index.
function View:StorageSection(rows, unseen, y, rowIndex)
    local list = self.need.list
    local heading = self.need.storageHeading
    if #rows == 0 and not unseen then
        heading:Hide()
        return y, rowIndex
    end
    if y > 0 then
        y = y + KitCheck.SECTION_GAP
    end
    heading:SetText("FOR STORAGE" .. (#rows > 0 and (" · " .. #rows) or ""))
    heading:ClearAllPoints()
    heading:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
    heading:Show()
    y = y + KitCheck.SECTION_HEADING
    if #rows == 0 then
        local label = self:PlaceHeading(self.storageLabel)
        label:SetText(KitCheck.OPEN_BANK_TEXT)
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", list, "TOPLEFT", 2, -y)
        label:Show()
        self.storageLabel = self.storageLabel + 1
        return y + KitCheck.GROUP_HEADING, rowIndex
    end
    local index
    for index = 1, #rows do
        local entry = rows[index]
        local row = self:Row(rowIndex)
        local name, icon = self.itemInfo:Get(entry.itemID)
        row.itemID = entry.itemID
        row.sourceId, row.entry, row.derived = nil, nil, nil
        row.storage = true
        row.section = entry.kind == "need" and "need" or "leave"
        row.icon:SetTexture(icon)
        row.name:SetText(name)
        row.source:SetText("")
        row.source:SetWidth(0)
        -- A pooled row may still carry a Craft shortfall line's clip.
        if row.source.SetWordWrap ~= nil then
            row.source:SetWordWrap(true)
        end
        row.tooltipLines, row.sourceAge, row.listName, row.group = nil, nil, nil, nil
        View.PlaceIcon(row, row.warning, {}, name, 0)
        View.PlaceIcon(row, row.info, {}, name, 0)
        -- What is in the mail on its way to the bank: a pill, as on a need row.
        if entry.kind == "need" and entry.inMail ~= nil then
            View.ShowHint(row, KitCheck.MailPill(entry.inMail), KitCheck.MailText(entry.inMail))
        else
            View.ShowHint(row, nil)
        end
        local route
        if entry.kind == "need" then
            row.count:SetText(KitCheck.CountText(entry.bank + entry.spare, entry.keep))
            -- Source, then Disposition on the line below, under the name.
            route = nil
            row.source:SetText(entry.line or "")
            local width = row.source:GetStringWidth()
            local measured = type(width) == "number" and width or 0
            local room = KitCheck.STORAGE_SOURCE_ROOM
                - (entry.inMail ~= nil and (KitCheck.HINT_MAX_WIDTH + 6) or 0)
            if measured > 0 then
                row.source:SetWidth(math.min(measured + 2, room))
            end
        else
            row.count:SetText("+" .. entry.extra)
            route = "Take " .. entry.extra .. " from bank · over storage"
        end
        row.routeForgotten = false
        row.route:SetText(route or "")
        row.route:SetTextColor(Theme.Color("label"))
        if route ~= nil then
            row.route:Show()
        else
            row.route:Hide()
        end
        row.count:ClearAllPoints()
        if route ~= nil then
            row.count:SetPoint("TOPRIGHT", row, "TOPRIGHT", -10, -7)
        else
            row.count:SetPoint("RIGHT", row, "RIGHT", -10, 0)
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", list, "RIGHT", 0, 0)
        local height = KitCheck.CardHeight(row, row.source)
        row:SetHeight(height)
        row:Show()
        y = y + height + KitCheck.ROW_GAP
        rowIndex = rowIndex + 1
    end
    return y, rowIndex
end

function View:Refresh()
    if self.page == nil then
        return
    end
    local summary = self.state:Summary()
    self.summary = summary
    self:RefreshChips()
    local supplyRows = self.state.Supply ~= nil and self.state:Supply(self.now ~= nil and self.now() or nil) or {}
    self.supplyPlan = supplyRows
    local supplyGroups = self:BuildSupplyGroups(supplyRows)
    self:RefreshSupplySwitch(supplyGroups)
    self:RefreshErrands()
    local need = self.need
    -- For Storage shows whenever there is a shortfall (or the bank is
    -- unseen), whether or not the Kit is short.
    local storageRows = self.state.ForStorage ~= nil and self.state:ForStorage() or {}
    local storageUnseen = self.state.StorageUnseen ~= nil and self.state:StorageUnseen() or false
    self.squaredAway = summary.allSet and #storageRows == 0 and not storageUnseen
    if self.tab == "supply" then
        need:Hide()
        self.squared:Hide()
        self.storageTab:Hide()
        self.supply:Show()
        self.contentHeight = self:RefreshSupply(supplyGroups)
    elseif self.tab == "storage" then
        need:Hide()
        self.squared:Hide()
        self.supply:Hide()
        self.storageTab:Show()
        self.contentHeight = self:RefreshStorageTab()
    elseif self.squaredAway then
        self.supply:Hide()
        self.storageTab:Hide()
        need:Hide()
        self.squared:Show()
        if #summary.activeLists > 0 then
            self.squared.body:SetText("Every item on your active lists is on target.")
        elseif self.state:BaseKitEmpty() then
            self.squared.body:SetText("Your Base loadout is empty.\n✎ opens the editor to add what you always carry.")
        else
            self.squared.body:SetText("Every item on your Base loadout is on target.")
        end
        self.contentHeight = 0
    else
        self.supply:Hide()
        self.storageTab:Hide()
        self.squared:Hide()
        need:Show()
        local y, rowIndex, groupIndex = self:Section(need.needHeading, "STILL NEED", summary.stillNeed,
            function(item)
                return KitCheck.CountText(item.have, item.need)
            end, 0, 1, 1)
        y, rowIndex, groupIndex = self:Section(need.leaveHeading, "LEAVE BEHIND", KitCheck.LeaveRows(summary),
            function(item)
                if (item.stash or 0) > 0 then
                    local routes = self.state:Routes(item.itemID)
                    return KitCheck.StashText(item.stash, item.extra, routes, self:LeaveLabel(item, routes))
                end
                return KitCheck.LeaveText(item.extra, item.mode, item.max)
            end, y, rowIndex, groupIndex)
        self.storageLabel = groupIndex
        y, rowIndex = self:StorageSection(storageRows, storageUnseen, y, rowIndex)
        groupIndex = self.storageLabel
        local index
        for index = groupIndex, #need.groupHeadings do
            need.groupHeadings[index]:Hide()
        end
        for index = rowIndex, #self.rows do
            self.rows[index].itemID = nil
            self.rows[index].sourceId = nil
            self.rows[index].storage = nil
            self.rows[index].entry = nil
            self.rows[index].derived = nil
            self.rows[index].warning.lines = nil
            self.rows[index].warning:Hide()
            self.rows[index].info.lines = nil
            self.rows[index].info:Hide()
            self.rows[index]:Hide()
        end
        local view = math.min(y, KitCheck.MAX_HEIGHT)
        need.list.contentHeight = y
        need.list:SetHeight(math.max(1, y))
        need.scroll.viewHeight = view
        need.scroll:SetHeight(math.max(1, view))
        Theme.ClampScroll(need.scroll, y, view)
        self.contentHeight = view
    end
    self:RefreshIgnored()
    self:RefreshNote()
    if self.onLayout ~= nil then
        self.onLayout()
    end
end

-- The view's height under the window header.
function View:Height()
    if self.summary == nil then
        self:Refresh()
    end
    return self:ItemsHeight() + (self.ignoredHeight or 0) + (self.noteHeight or 0) + self:FooterHeight()
end

-- The one-time note about Universal, under the items: dismissed with ×.
function View:BuildNote(page)
    local note = self:CreateFrame("Frame", page)
    note:SetHeight(KitCheck.NOTE_HEIGHT - 8)
    Theme.Fill(note, "raised")
    Theme.Border(note, "border")
    note.text = Theme.Text(note, KitCheck.UNIVERSAL_NOTE, "regular", 11, "muted")
    note.text:SetPoint("LEFT", note, "LEFT", 12, 0)
    note.text:SetPoint("RIGHT", note, "RIGHT", -36, 0)
    note.text:SetJustifyH("LEFT")
    local close = self:CreateFrame("Button", note)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", note, "RIGHT", -8, 0)
    close.icon = Theme.Texture(close, "ARTWORK", Theme.TEXTURES.close, "faint")
    close.icon:SetSize(10, 10)
    close.icon:SetPoint("CENTER", close, "CENTER", 0, 0)
    close:SetScript("OnEnter", function()
        close.icon:SetVertexColor(Theme.Color("text"))
    end)
    close:SetScript("OnLeave", function()
        close.icon:SetVertexColor(Theme.Color("faint"))
    end)
    close:SetScript("OnClick", function()
        self.state:DismissUniversalNote()
    end)
    note.close = close
    note:Hide()
    self.note = note
end

function View:RefreshNote()
    if not self.state:UniversalNote() then
        self.noteHeight = 0
        self.note:Hide()
        return
    end
    self.note:ClearAllPoints()
    self.note:SetPoint("TOPLEFT", self.page, "TOPLEFT", 16, -(self:ItemsHeight() + (self.ignoredHeight or 0)))
    self.note:SetPoint("RIGHT", self.page, "RIGHT", -16, 0)
    self.note:Show()
    self.noteHeight = KitCheck.NOTE_HEIGHT
end

-- The header and the items (or Squared away), above the ignored line.
function View:ItemsHeight()
    if self.summary == nil or (self.squaredAway and self.tab ~= "supply" and self.tab ~= "storage") then
        return self:HeaderHeight() + KitCheck.SQUARED_HEIGHT
    end
    return self:HeaderHeight() + 12 + self.contentHeight + 6
end

-- The row menu, on the row's deciding list: "Set Source Location ›"
-- (Still need) or "Set Disposition ›" (Leave behind), then "Ignore on this
-- character". The submenus are the editor's; changes apply at once, to this
-- character's source or disposition for the item.
function View:RowMenuActions(row)
    local actions = {}
    local listId, itemID = row.sourceId, row.itemID
    -- The Storage tab: the source and disposition menus, and the amount;
    -- full editing stays in Manage Storage.
    if row.storageTab == true then
        if self.state:Character() ~= nil then
            local _, _, characters = self.state:RouteCharacters()
            table.insert(actions, { addon.RowRoutes.SOURCE_MENU .. " ›", nil, submenu = function()
                return addon.RouteMenus.Source(self.state:SourceChoice(itemID), characters,
                    function(kind, key, name)
                        self.state:SetSource(itemID, kind, key, name)
                    end)
            end })
            table.insert(actions, { addon.RowRoutes.DISPOSITION_MENU .. " ›", nil, submenu = function()
                return addon.RouteMenus.Action(self.state:ActionChoice(itemID), characters,
                    function(kind, key, name, recipeID)
                        self.state:SetAction(itemID, kind, key, name, recipeID)
                    end, self.state:CraftMenuRecipes(itemID))
            end })
        end
        if self.onSetStorage ~= nil and itemID ~= nil then
            table.insert(actions, { KitCheck.SET_STORAGE, function()
                self.onSetStorage(itemID)
            end })
        end
        return actions
    end
    local editor = self.state:EditorFor(listId)
    if (editor ~= nil and row.entry ~= nil) or ((row.derived ~= nil or row.storage == true) and self.state:Character() ~= nil) then
        local _, _, characters = self.state:RouteCharacters()
        if row.section == "need" then
            table.insert(actions, { addon.RowRoutes.SOURCE_MENU .. " ›", nil, submenu = function()
                return addon.RouteMenus.Source(self.state:SourceChoice(itemID), characters,
                    function(kind, key, name)
                        self.state:SetSource(itemID, kind, key, name)
                    end)
            end })
        else
            table.insert(actions, { addon.RowRoutes.DISPOSITION_MENU .. " ›", nil, submenu = function()
                return addon.RouteMenus.Action(self.state:ActionChoice(itemID), characters,
                    function(kind, key, name, recipeID)
                        self.state:SetAction(itemID, kind, key, name, recipeID)
                    end, self.state:CraftMenuRecipes(itemID))
            end })
        end
    end
    if self.onEdit ~= nil and listId ~= nil and row.derived == nil then
        local profile = self.state:SelectedProfile()
        if profile ~= nil and profile.id ~= addon.Profiles.CUSTOM_ID then
            table.insert(actions, { KitCheck.EDIT, function()
                self.onEdit(profile.id, listId)
            end })
        elseif profile ~= nil then
            table.insert(actions, { KitCheck.EDIT, function()
                self.onEdit(nil, listId)
            end })
        end
    end
    if self.onSetStorage ~= nil and itemID ~= nil then
        table.insert(actions, { KitCheck.SET_STORAGE, function()
            self.onSetStorage(itemID)
        end })
    end
    -- A derived reagent is ignored on `recipes`: that removes it from every
    -- derived need on this character (a list's own Carry stays).
    if row.derived ~= nil and row.section == "need" then
        listId = addon.Ignores.RECIPES
    end
    if listId ~= nil and self.state:CanIgnore(listId) then
        table.insert(actions, { KitCheck.IGNORE, function()
            self.state:Ignore(listId, itemID)
        end, ignore = true })
    end
    return actions
end

function View:BuildRowMenu()
    local catcher = self:CreateFrame("Button", self.environment.UIParent)
    catcher:SetAllPoints(self.environment.UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    catcher:SetScript("OnClick", function()
        self:CloseRowMenu()
    end)
    catcher:Hide()
    local menu = self:CreateFrame("Frame", catcher)
    menu:SetSize(KitCheck.ROW_MENU_WIDTH, KitCheck.MENU_ROW + 8)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    menu:EnableKeyboard(true)
    menu:SetScript("OnKeyDown", function(_, key)
        if key == "ESCAPE" then
            self:CloseRowMenu()
        end
    end)
    Theme.Fill(menu, "menu")
    Theme.Border(menu, "iconEdge")
    menu.items = {}
    self.rowMenu, self.rowCatcher = menu, catcher
end

-- The row menu's rows and Craft search are the editors' (BaseEditor.FillMenu):
-- this stands in for the editor view they expect, over the row menu's frame.
function View:RowMenuHost()
    if self.rowMenuHost == nil then
        local owner = self
        self.rowMenuHost = {
            menu = self.rowMenu,
            environment = self.environment,
            CreateFrame = function(_, frameType, parent)
                return owner:CreateFrame(frameType, parent)
            end,
            MenuItem = function(_, index)
                return owner:RowMenuItem(index)
            end,
            -- A submenu opens in the same panel, where it is.
            ShowMenu = function(_, actions)
                owner:FillRowMenu(actions)
            end,
            CloseMenu = function()
                owner:CloseRowMenu()
            end,
        }
    end
    return self.rowMenuHost
end

function View:RowMenuItem(index)
    local menu = self.rowMenu
    local item = menu.items[index]
    if item == nil then
        item = addon.BaseEditor.NewMenuItem(self:RowMenuHost(), menu)
        menu.items[index] = item
    end
    return item
end

function View:FillRowMenu(actions)
    local menu = self.rowMenu
    menu.ignore = nil
    addon.BaseEditor.FillMenu(self:RowMenuHost(), actions)
    local index
    for index = 1, #actions do
        if actions[index].ignore then
            menu.ignore = menu.items[index]
        end
    end
end

function View:OpenRowMenu(row)
    if row.itemID == nil then
        return false
    end
    local actions = self:RowMenuActions(row)
    if #actions == 0 then
        return false
    end
    if self.rowMenu == nil then
        self:BuildRowMenu()
    end
    self:FillRowMenu(actions)
    self.rowMenu:ClearAllPoints()
    self.rowMenu:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", 0, -2)
    self.rowCatcher:Show()
    return true
end

function View:CloseRowMenu()
    if self.rowMenu ~= nil then
        addon.BaseEditor.ReleaseMenuSearch(self:RowMenuHost())
    end
    if self.rowCatcher ~= nil then
        self.rowCatcher:Hide()
    end
end

-- "Ignoring N items" under the items, and the ignored items it opens.
function View:BuildIgnored(page)
    local block = self:CreateFrame("Frame", page)
    block:SetPoint("LEFT", page, "LEFT", 16, 0)
    block:SetPoint("RIGHT", page, "RIGHT", -16, 0)
    block:SetHeight(1)
    local toggle = self:CreateFrame("Button", block)
    toggle:SetHeight(KitCheck.IGNORED_LINE - 6)
    toggle:SetPoint("TOPLEFT", block, "TOPLEFT", 0, 0)
    toggle.label = Theme.Text(toggle, "", "regular", 11, "faint")
    toggle.label:SetPoint("LEFT", toggle, "LEFT", 0, 0)
    toggle.chevron = Theme.Texture(toggle, "ARTWORK", Theme.TEXTURES.chevron, "faint")
    toggle.chevron:SetSize(9, 9)
    toggle.chevron:SetPoint("LEFT", toggle.label, "RIGHT", 6, 0)
    toggle:SetWidth(160)
    toggle:SetScript("OnEnter", function()
        toggle.label:SetTextColor(Theme.Color("muted"))
    end)
    toggle:SetScript("OnLeave", function()
        toggle.label:SetTextColor(Theme.Color("faint"))
    end)
    toggle:SetScript("OnClick", function()
        self.ignoredOpen = not self.ignoredOpen
        self:Refresh()
    end)
    block.toggle = toggle
    block.rows = {}
    block.scroll = Theme.Scroller(function(kind, parent)
        return self:CreateFrame(kind, parent)
    end, block, 348, KitCheck.IGNORED_ROW)
    block.scroll:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -KitCheck.IGNORED_LINE)
    block.scroll:SetPoint("RIGHT", block, "RIGHT", 0, 0)
    block:Hide()
    self.ignored = block
end

function View:IgnoredRow(index)
    local block = self.ignored
    local row = block.rows[index]
    if row ~= nil then
        return row
    end
    row = self:CreateFrame("Frame", block.scroll.content)
    row:SetHeight(KitCheck.IGNORED_ROW)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20)
    row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
    row:SetAlpha(0.7)
    row.name = Theme.Text(row, "", "regular", 12, "muted")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.list = Theme.Text(row, "", "regular", 11, "faint")
    row.list:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
    local stop = self:CreateFrame("Button", row)
    stop:SetSize(22, 22)
    stop:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    stop.icon = Theme.Texture(stop, "ARTWORK", Theme.TEXTURES.close, "faint")
    stop.icon:SetSize(10, 10)
    stop.icon:SetPoint("CENTER", stop, "CENTER", 0, 0)
    stop:SetScript("OnEnter", function()
        stop.icon:SetVertexColor(Theme.Color("text"))
        local tooltip = self.environment.GameTooltip
        if type(tooltip) == "table" and type(tooltip.SetOwner) == "function" then
            tooltip:SetOwner(stop, "ANCHOR_TOP")
            tooltip:SetText("Stop ignoring", 1, 1, 1)
            tooltip:Show()
        end
    end)
    stop:SetScript("OnLeave", function()
        stop.icon:SetVertexColor(Theme.Color("faint"))
        addon.ItemTooltip.Hide(self.environment)
    end)
    stop:SetScript("OnClick", function()
        if row.listId ~= nil then
            self.state:Unignore(row.listId, row.itemID)
        end
    end)
    row.stop = stop
    block.rows[index] = row
    return row
end

-- Lays the ignored line (and, open, its items) out under the items, and
-- notes its height.
function View:RefreshIgnored()
    local block = self.ignored
    local ignored = self.state:Ignored()
    if #ignored == 0 then
        self.ignoredOpen = false
        self.ignoredHeight = 0
        block:Hide()
        return
    end
    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", self.page, "TOPLEFT", 16, -self:ItemsHeight())
    block:SetPoint("RIGHT", self.page, "RIGHT", -16, 0)
    block.toggle.label:SetText("Ignoring " .. #ignored .. (#ignored == 1 and " item" or " items"))
    local y = 0
    local content = block.scroll.content
    local index
    for index = 1, #ignored do
        local row = self:IgnoredRow(index)
        if self.ignoredOpen then
            local ignore = ignored[index]
            local name, icon = self.itemInfo:Get(ignore.itemID)
            row.listId, row.itemID = ignore.listId, ignore.itemID
            row.icon:SetTexture(icon)
            row.name:SetText(name)
            row.list:SetText("· " .. ignore.listName)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
            row:Show()
            y = y + KitCheck.IGNORED_ROW
        else
            row.listId = nil
            row:Hide()
        end
    end
    for index = #ignored + 1, #block.rows do
        block.rows[index].listId = nil
        block.rows[index]:Hide()
    end
    -- Past IGNORED_MAX rows the items scroll; only what shows counts
    -- toward the window's height.
    local view = 0
    if self.ignoredOpen then
        block.scroll:Show()
        view = Theme.FitScroll(block.scroll, y, KitCheck.IGNORED_MAX * KitCheck.IGNORED_ROW)
    else
        block.scroll:Hide()
    end
    block:SetHeight(KitCheck.IGNORED_LINE + view)
    block:Show()
    self.ignoredHeight = KitCheck.IGNORED_LINE + view + 4
end
