local _, addon = ...

-- Outlines on the default bag item buttons: blue ready (on target and
-- kept), gold not enough, red for the excess stacks (OutlineAllocation decides), with "+" (need
-- more), "−" (too many) and ">" (move from the bank) corner markers. Covers Forever's ContainerFrame1-13 and Retail's
-- separate and combined bags, the reagent bag included.
--
-- Best guesses (checked with /edc probe bagframes):
--   frames   ContainerFrameCombinedBags (Retail) and ContainerFrame1..13
--   buttons  frame:EnumerateValidItems(), else frame.Items, else the named
--            <frame>Item1..N globals
--   slot     button:GetBagID() (Retail), else the frame's GetID(); the slot
--            is button:GetID()
-- Refreshes when a bag frame shows or updates, on rescans, list edits,
-- toggles and the two settings, coalesced to once a frame. Drawn only while
-- the launcher button or the window is on screen (not outside rested areas
-- or in excluded places with the window closed).
--
-- The bank: stacks of anything you still need more of get the gold
-- outline (something to change: move it to your bags), so they're easy to
-- grab. Best guesses for its buttons:
--   Forever  BankFrame with BankFrameItem1..28 (bag BANK_CONTAINER, -1),
--            ReagentBankFrame (REAGENTBANK_CONTAINER), and bank bags in
--            ContainerFrameN (their GetID is the bag)
--   Retail   BankPanel:EnumerateValidItems(), with each button's
--            GetBankTabID() and GetContainerSlotID()
-- Any bag that isn't a carried bag counts as the bank.
local Theme = addon.Theme
local OutlineAllocation = addon.OutlineAllocation

local BagOverlay = {
    -- While the bank, a merchant, the mailbox or the Auction House is open,
    -- the red extra stacks it handles pulse (PlaceJobs), and at the bank so
    -- do the bank's stacks of short items: one breath every PULSE_SECONDS,
    -- the launcher's pace, never fully faded.
    PULSE_SECONDS = 2.4,
    PULSE_MIN = 0.25,
    PULSE_MAX = 1,
    FRAMES = 13,
    EDGE = 2,
    COLORS = { gold = "outlineGold", blue = "outlineBlue", red = "outlineRed", bank = "outlineGold" },
    BANK_BUTTONS = 28,
    BANK_EVENTS = { "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "PLAYERBANKBAGSLOTS_CHANGED",
        "PLAYERREAGENTBANKSLOTS_CHANGED", "BAG_UPDATE_DELAYED" },
}
addon.BagOverlay = BagOverlay

local View = {}
View.__index = View

-- options: environment, settings, state (CarryState), scanner (BagScanner),
-- active (function -> whether to draw: only while the launcher button or the
-- window is on screen; default always), places (PlaceWatcher, optional: the
-- open town window, for the pulse)
function BagOverlay.Create(options)
    local view = setmetatable({
        places = options.places,
        pulsing = {},
        elapsed = 0,
        active = options.active or function()
            return true
        end,
        environment = options.environment,
        settings = options.settings,
        state = options.state,
        scanner = options.scanner,
        bankContainers = options.bankContainers,
        hooked = {},
        decorated = {},
    }, View)
    view.state:OnChange(function()
        view:Schedule()
    end)
    view.scanner:OnChange(function()
        view:Schedule()
    end)
    view.settings:OnChange(function(key)
        if key == "bagOutlines" or key == "cornerMarkers" then
            view:Schedule()
        end
    end)
    if view.places ~= nil then
        view.places:OnChange(function()
            view:Schedule()
        end)
    end
    return view
end

local function method(object, name, ...)
    if type(object) ~= "table" or type(object[name]) ~= "function" then
        return nil
    end
    local ok, value = pcall(object[name], object, ...)
    return ok and value or nil
end

-- Every bag frame there is (shown or not).
function View:Frames()
    local environment = self.environment
    local frames = {}
    if type(environment.ContainerFrameCombinedBags) == "table" then
        table.insert(frames, environment.ContainerFrameCombinedBags)
    end
    local index
    for index = 1, BagOverlay.FRAMES do
        local frame = environment["ContainerFrame" .. index]
        if type(frame) == "table" then
            table.insert(frames, frame)
        end
    end
    return frames
end

-- The bank's own windows (not the bank bags, which are ContainerFrames).
function View:BankFrames()
    local environment = self.environment
    local frames = {}
    local name
    for _, name in ipairs({ "BankPanel", "BankFrame", "ReagentBankFrame" }) do
        if type(environment[name]) == "table" then
            table.insert(frames, environment[name])
        end
    end
    return frames
end

-- Hooks each bag frame's OnShow and its update, so outlines follow.
function View:Start()
    local events = self.environment.CreateFrame("Frame")
    local eventIndex
    for eventIndex = 1, #BagOverlay.BANK_EVENTS do
        pcall(events.RegisterEvent, events, BagOverlay.BANK_EVENTS[eventIndex])
    end
    events:SetScript("OnEvent", function()
        self:Schedule()
    end)
    self.eventFrame = events
    local hooksecurefunc = self.environment.hooksecurefunc
    local frames = self:Frames()
    local bankFrames = self:BankFrames()
    local index
    for index = 1, #bankFrames do
        table.insert(frames, bankFrames[index])
    end
    for index = 1, #frames do
        local frame = frames[index]
        if not self.hooked[frame] then
            self.hooked[frame] = true
            if type(frame.HookScript) == "function" then
                pcall(frame.HookScript, frame, "OnShow", function()
                    self:Schedule()
                end)
            end
            if type(hooksecurefunc) == "function" and type(frame.UpdateItems) == "function" then
                pcall(hooksecurefunc, frame, "UpdateItems", function()
                    self:Schedule()
                end)
            end
        end
    end
    if type(hooksecurefunc) == "function" and type(self.environment.ContainerFrame_Update) == "function" then
        pcall(hooksecurefunc, "ContainerFrame_Update", function()
            self:Schedule()
        end)
    end
    self:Refresh()
end

-- Refreshes once, on the next frame.
function View:Schedule()
    if self.scheduled then
        return
    end
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        self.scheduled = true
        timer.After(0, function()
            self.scheduled = false
            self:Refresh()
        end)
    else
        self:Refresh()
    end
end

-- A frame's item buttons, whichever way the client exposes them.
function View:Buttons(frame)
    local buttons = {}
    if type(frame.EnumerateValidItems) == "function" then
        local ok, iterator, state, start = pcall(frame.EnumerateValidItems, frame)
        if ok and type(iterator) == "function" then
            -- Bag frames give (index, button); Retail's bank panel, a pool,
            -- gives (button, true). Keep whichever is the button.
            for first, second in iterator, state, start do
                local button = type(second) == "table" and second or first
                if type(button) == "table" then
                    table.insert(buttons, button)
                end
            end
            return buttons, "EnumerateValidItems"
        end
    end
    if type(frame.Items) == "table" then
        local index
        for index = 1, #frame.Items do
            table.insert(buttons, frame.Items[index])
        end
        return buttons, "Items"
    end
    local name = method(frame, "GetName")
    if frame == self.environment.BankFrame then
        local index
        for index = 1, BagOverlay.BANK_BUTTONS do
            local button = self.environment["BankFrameItem" .. index]
            if type(button) == "table" then
                table.insert(buttons, button)
            end
        end
        return buttons, "BankFrameItemN"
    end
    if type(name) == "string" then
        local index = 1
        while type(self.environment[name .. "Item" .. index]) == "table" do
            table.insert(buttons, self.environment[name .. "Item" .. index])
            index = index + 1
        end
        return buttons, "named"
    end
    return buttons, "none"
end

function View:Slot(frame, button)
    local environment = self.environment
    local tab = method(button, "GetBankTabID")
    if tab ~= nil then
        return tab, method(button, "GetContainerSlotID") or method(button, "GetID")
    end
    local bag = method(button, "GetBagID")
    if bag == nil and frame == environment.BankFrame then
        bag = environment.BANK_CONTAINER or -1
    elseif bag == nil and frame == environment.ReagentBankFrame then
        bag = environment.REAGENTBANK_CONTAINER or -3
    end
    if bag == nil then
        bag = method(frame, "GetID")
    end
    return bag, method(button, "GetID")
end

-- Items you have fewer of than a Carry count asks for.
function View:Needed()
    local needed = {}
    local counts = self.state.counts or {}
    local itemID, requirement
    for itemID, requirement in pairs(self.state:Requirements()) do
        if requirement.min > 0 and (counts[itemID] or 0) < requirement.min then
            needed[itemID] = true
        end
    end
    return needed
end

-- Whether `bag` is one of the carried bags (anything else is the bank).
function View:Carried(bag)
    if self.carriedBags == nil then
        self.carriedBags = {}
        local bags = type(self.scanner.Bags) == "function" and self.scanner:Bags() or { 0, 1, 2, 3, 4, 5 }
        local index
        for index = 1, #bags do
            self.carriedBags[bags[index]] = true
        end
    end
    return self.carriedBags[bag] == true
end

-- The item in a bank slot, read the way the scanner reads bags.
function View:BankItem(bag, slot)
    if self.readSlot == nil and type(self.scanner.Api) == "function" then
        local _, readSlot = self.scanner:Api()
        self.readSlot = readSlot or false
    end
    if not self.readSlot then
        return nil
    end
    return self.readSlot(bag, slot)
end

-- The overlay on one button: four edges and a corner marker.
function View:Overlay(button)
    if button.edcOverlay ~= nil then
        return button.edcOverlay
    end
    local overlay = self.environment.CreateFrame("Frame", nil, button)
    overlay:SetAllPoints(button)
    if type(button.GetFrameLevel) == "function" then
        pcall(overlay.SetFrameLevel, overlay, (button:GetFrameLevel() or 0) + 2)
    end
    local edge = BagOverlay.EDGE
    local function side(a, b, width, height)
        local texture = overlay:CreateTexture(nil, "OVERLAY")
        texture:SetTexture(Theme.TEXTURES.white)
        texture:SetPoint(a, overlay, a, 0, 0)
        texture:SetPoint(b, overlay, b, 0, 0)
        if width ~= nil then
            texture:SetWidth(width)
        else
            texture:SetHeight(height)
        end
        return texture
    end
    overlay.edges = {
        side("TOPLEFT", "TOPRIGHT", nil, edge),
        side("BOTTOMLEFT", "BOTTOMRIGHT", nil, edge),
        side("TOPLEFT", "BOTTOMLEFT", edge, nil),
        side("TOPRIGHT", "BOTTOMRIGHT", edge, nil),
    }
    -- Top-left, clear of the stack count in the bottom-right.
    overlay.marker = overlay:CreateFontString(nil, "OVERLAY")
    local ok = pcall(overlay.marker.SetFont, overlay.marker, Theme.FONTS.semibold, 14, "OUTLINE")
    if not ok then
        pcall(overlay.marker.SetFontObject, overlay.marker, "NumberFontNormal")
    end
    overlay.marker:SetPoint("TOPLEFT", overlay, "TOPLEFT", 3, -1)
    overlay:Hide()
    button.edcOverlay = overlay
    return overlay
end

-- Outlines `button` in `color` (nil hides it); `pulse` makes it breathe.
function View:Decorate(button, color, pulse)
    if type(button) ~= "table" then
        return
    end
    if color == nil then
        if button.edcOverlay ~= nil then
            button.edcOverlay:Hide()
            self.pulsing[button.edcOverlay] = nil
        end
        return
    end
    local overlay = self:Overlay(button)
    if pulse then
        self.pulsing[overlay] = true
    else
        self.pulsing[overlay] = nil
        overlay:SetAlpha(1)
    end
    local index
    for index = 1, #overlay.edges do
        overlay.edges[index]:SetVertexColor(Theme.Color(BagOverlay.COLORS[color]))
    end
    local marker = self.settings:Get("cornerMarkers") and OutlineAllocation.Marker(color) or nil
    if marker ~= nil then
        overlay.marker:SetText(marker)
        overlay.marker:SetTextColor(Theme.Color(BagOverlay.COLORS[color]))
        overlay.marker:Show()
    else
        overlay.marker:SetText("")
        overlay.marker:Hide()
    end
    overlay:Show()
end

-- The shown bank stacks of stored items outlined by their keep amount
-- (OutlineAllocation.AllocateBank): key ("bag:slot") -> color.
function View:StorageOutlines(bankFrames)
    local storage = self.state.Storage ~= nil and self.state:Storage() or {}
    if next(storage) == nil then
        return {}
    end
    local slots = {}
    local containers = type(self.bankContainers) == "function" and self.bankContainers() or nil
    local numSlots
    if containers ~= nil and type(self.scanner.Api) == "function" then
        numSlots = self.scanner:Api()
    end
    if numSlots ~= nil then
        -- Every bank container, shown or not, so gold and red go by the
        -- item's whole bank count whichever tab is open.
        local index
        for index = 1, #containers do
            local bag = containers[index]
            local ok, total = pcall(numSlots, bag)
            if ok and type(total) == "number" and not self:Carried(bag) then
                local slot
                for slot = 1, total do
                    local itemID, count = self:BankItem(bag, slot)
                    if itemID ~= nil and storage[itemID] ~= nil then
                        table.insert(slots, { bag = bag, slot = slot, itemID = itemID, count = count or 1 })
                    end
                end
            end
        end
        return OutlineAllocation.AllocateBank(storage, self.state:Summary().bankDraws, slots, self.state:Summary().bankMinimum)
    end
    local index
    for index = 1, #bankFrames do
        local frame = bankFrames[index]
        if method(frame, "IsShown") then
            local buttons = self:Buttons(frame)
            local buttonIndex
            for buttonIndex = 1, #buttons do
                local bag, slot = self:Slot(frame, buttons[buttonIndex])
                if bag ~= nil and slot ~= nil and not self:Carried(bag) then
                    local itemID, count = self:BankItem(bag, slot)
                    if itemID ~= nil and storage[itemID] ~= nil then
                        table.insert(slots, { bag = bag, slot = slot, itemID = itemID, count = count or 1 })
                    end
                end
            end
        end
    end
    return OutlineAllocation.AllocateBank(storage, self.state:Summary().bankDraws, slots, self.state:Summary().bankMinimum)
end

-- Draws every shown bag frame's outlines.
function View:Refresh()
    local outlines = {}
    local drawing = self.settings:Get("bagOutlines") and self.active()
    if drawing then
        outlines = OutlineAllocation.Allocate(self.state:Requirements(), self.scanner.slots or {})
    end
    self.outlines = outlines
    local needed = drawing and self:Needed() or {}
    self.bankOutlined = 0
    -- The open town window's extras pulse; at the bank, so do its stacks of
    -- short items.
    local place = self.places ~= nil and self.places:Place() or nil
    local pulseItems = drawing and place ~= nil and self.state:PulseItems(place) or {}
    -- Supply's withdrawals glow in the bank like short items.
    local supplyItems = drawing and place == "bank" and self.state:SupplyPulseItems(place) or {}
    local slotItems = {}
    local slotIndex
    for slotIndex = 1, #(self.scanner.slots or {}) do
        local entry = self.scanner.slots[slotIndex]
        slotItems[OutlineAllocation.Key(entry.bag, entry.slot)] = entry.itemID
    end
    self.pulseCount = 0
    self.pulsing = {}
    local frames = self:Frames()
    local bankFrames = self:BankFrames()
    local index
    for index = 1, #bankFrames do
        table.insert(frames, bankFrames[index])
    end
    local storageColors = drawing and self:StorageOutlines(bankFrames) or {}
    for index = 1, #frames do
        local frame = frames[index]
        if method(frame, "IsShown") then
            local buttons = self:Buttons(frame)
            local buttonIndex
            for buttonIndex = 1, #buttons do
                local button = buttons[buttonIndex]
                local bag, slot = self:Slot(frame, button)
                local color, pulse
                if bag ~= nil and slot ~= nil then
                    if self:Carried(bag) then
                        local key = OutlineAllocation.Key(bag, slot)
                        color = outlines[key]
                        local pulsing = pulseItems[slotItems[key]]
                        if pulsing == "stored" then
                            -- On its way to the bank (or a stored item on no
                            -- list): every stack of it may go.
                            color = color or "red"
                            pulse = true
                        else
                            pulse = color == "red" and pulsing == true
                        end
                    else
                        local itemID = self:BankItem(bag, slot)
                        if itemID ~= nil and (needed[itemID] or supplyItems[itemID]) then
                            color = OutlineAllocation.BANK
                            pulse = place == "bank"
                            self.bankOutlined = self.bankOutlined + 1
                        else
                            -- A stored item: gold when the bank is low, red on overage.
                            color = storageColors[OutlineAllocation.Key(bag, slot)]
                        end
                    end
                end
                if pulse then
                    self.pulseCount = self.pulseCount + 1
                end
                self:Decorate(button, color, pulse)
            end
        end
    end
    self:UpdatePulse()
end

-- Drives the pulse while anything pulses: a slow sine on each pulsing
-- outline's alpha, drawn by hand each frame.
function View:UpdatePulse()
    if next(self.pulsing) == nil then
        if self.pulseFrame ~= nil then
            self.pulseFrame:SetScript("OnUpdate", nil)
        end
        return
    end
    if self.pulseFrame == nil then
        self.pulseFrame = self.environment.CreateFrame("Frame")
    end
    self.pulseFrame:SetScript("OnUpdate", function(_, elapsed)
        self:Pulse(elapsed)
    end)
end

function View:Pulse(elapsed)
    self.elapsed = (self.elapsed + (elapsed or 0)) % BagOverlay.PULSE_SECONDS
    local wave = (1 + math.cos(self.elapsed / BagOverlay.PULSE_SECONDS * 2 * math.pi)) / 2
    local alpha = BagOverlay.PULSE_MIN + (BagOverlay.PULSE_MAX - BagOverlay.PULSE_MIN) * wave
    local overlay
    for overlay in pairs(self.pulsing) do
        overlay:SetAlpha(alpha)
    end
end

-- `/edc probe bagframes`: what EDC hooked and drew.
function View:ProbeLines()
    local hooked = 0
    for _ in pairs(self.hooked) do
        hooked = hooked + 1
    end
    local outlined = 0
    for _ in pairs(self.outlines or {}) do
        outlined = outlined + 1
    end
    return {
        "EDC outlines: setting " .. tostring(self.settings:Get("bagOutlines")) .. ", markers "
            .. tostring(self.settings:Get("cornerMarkers")) .. ", frames hooked " .. hooked
            .. ", stacks outlined " .. outlined .. ", bank stacks outlined " .. tostring(self.bankOutlined or 0)
            .. ", place " .. tostring(self.places ~= nil and self.places:Place() or "none")
            .. ", pulsing " .. tostring(self.pulseCount or 0),
    }
end
