local _, addon = ...

-- Tracks which town window is open: the bank, a merchant, the mailbox or
-- the Auction House (one at a time; the last one opened wins). Feeds the
-- bag glow and the Kit check opening by itself.
--
-- Best guesses, registered side by side so whichever the client fires
-- works (an event a client doesn't know is skipped):
--   Forever  BANKFRAME_OPENED / BANKFRAME_CLOSED, MERCHANT_SHOW /
--            MERCHANT_CLOSED, MAIL_SHOW / MAIL_CLOSED, AUCTION_HOUSE_SHOW /
--            AUCTION_HOUSE_CLOSED
--   Retail   the same, plus PLAYER_INTERACTION_MANAGER_FRAME_SHOW / _HIDE
--            with Enum.PlayerInteractionType Banker, Merchant, MailInfo and
--            Auctioneer
-- What a merchant sells: GetMerchantNumItems and GetMerchantItemID (both
-- clients); without them a merchant sells nothing as far as EDC knows.
local PlaceWatcher = {
    EVENTS = {
        BANKFRAME_OPENED = { "bank", true },
        BANKFRAME_CLOSED = { "bank", false },
        MERCHANT_SHOW = { "merchant", true },
        MERCHANT_CLOSED = { "merchant", false },
        MAIL_SHOW = { "mailbox", true },
        MAIL_CLOSED = { "mailbox", false },
        AUCTION_HOUSE_SHOW = { "auction", true },
        AUCTION_HOUSE_CLOSED = { "auction", false },
    },
    INTERACTION_EVENTS = {
        PLAYER_INTERACTION_MANAGER_FRAME_SHOW = true,
        PLAYER_INTERACTION_MANAGER_FRAME_HIDE = false,
    },
    -- Enum.PlayerInteractionType names for each place.
    INTERACTIONS = { Banker = "bank", Merchant = "merchant", MailInfo = "mailbox", Auctioneer = "auction" },
}
addon.PlaceWatcher = PlaceWatcher

local Watcher = {}
Watcher.__index = Watcher

function PlaceWatcher.Create(environment)
    return setmetatable({ environment = environment, listeners = {}, registered = {}, session = 0 }, Watcher)
end

-- Counts window openings: an errand started in one opening stops if the
-- window closed and opened again meanwhile, even at the same place.
function Watcher:Session()
    return self.session
end

-- The open place ("bank", "merchant", "mailbox", "auction") or nil.
function Watcher:Place()
    return self.place
end

-- listener(place, previous) whenever the open place changes.
function Watcher:OnChange(listener)
    table.insert(self.listeners, listener)
end

-- A window opened (`open` true) or closed. Closing a window that isn't the
-- current place changes nothing.
function Watcher:Set(place, open)
    local previous = self.place
    if open then
        self.session = self.session + 1
        self.place = place
    elseif self.place == place then
        self.session = self.session + 1
        self.place = nil
    end
    if self.place ~= previous then
        local index
        for index = 1, #self.listeners do
            pcall(self.listeners[index], self.place, previous)
        end
    end
end

-- The place for a Retail interaction type, or nil.
function Watcher:InteractionPlace(kind)
    local enum = type(self.environment.Enum) == "table" and self.environment.Enum.PlayerInteractionType or nil
    if type(enum) ~= "table" then
        return nil
    end
    local name, place
    for name, place in pairs(PlaceWatcher.INTERACTIONS) do
        if enum[name] ~= nil and enum[name] == kind then
            return place
        end
    end
    return nil
end

function Watcher:OnEvent(event, kind)
    local mapped = PlaceWatcher.EVENTS[event]
    if mapped ~= nil then
        self:Set(mapped[1], mapped[2])
        return
    end
    local open = PlaceWatcher.INTERACTION_EVENTS[event]
    if open ~= nil then
        local place = self:InteractionPlace(kind)
        if place ~= nil then
            self:Set(place, open)
        end
    end
end

function Watcher:Start()
    if self.frame ~= nil or type(self.environment.CreateFrame) ~= "function" then
        return
    end
    local frame = self.environment.CreateFrame("Frame")
    frame:SetScript("OnEvent", function(_, event, kind)
        self:OnEvent(event, kind)
    end)
    local event
    for event in pairs(PlaceWatcher.EVENTS) do
        self.registered[event] = pcall(frame.RegisterEvent, frame, event) == true
    end
    for event in pairs(PlaceWatcher.INTERACTION_EVENTS) do
        self.registered[event] = pcall(frame.RegisterEvent, frame, event) == true
    end
    self.frame = frame
end

-- Whether the open merchant sells `itemID`.
function Watcher:Sells(itemID)
    local environment = self.environment
    if self.place ~= "merchant" or type(environment.GetMerchantNumItems) ~= "function"
        or type(environment.GetMerchantItemID) ~= "function"
    then
        return false
    end
    local ok, total = pcall(environment.GetMerchantNumItems)
    if not ok or type(total) ~= "number" then
        return false
    end
    local index
    for index = 1, total do
        local found, id = pcall(environment.GetMerchantItemID, index)
        if found and id == itemID then
            return true
        end
    end
    return false
end
