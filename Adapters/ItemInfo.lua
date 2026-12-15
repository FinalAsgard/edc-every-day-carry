local _, addon = ...

-- An item's name and icon. The game may not have an item cached yet (one
-- the character has never seen, say): then Get returns a placeholder, asks
-- the game to load it, and tells the listeners when it arrives
-- (GET_ITEM_INFO_RECEIVED), so the views can fill the row in.
local ItemInfo = {
    PLACEHOLDER_ICON = "Interface\\Icons\\INV_Misc_QuestionMark",
}
addon.ItemInfo = ItemInfo

local Info = {}
Info.__index = Info

function ItemInfo.Create(environment)
    return setmetatable({ environment = environment, listeners = {}, requested = {} }, Info)
end

local function namespace(environment, name)
    local value = environment[name]
    return type(value) == "table" and value or nil
end

local function call(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local results = { pcall(fn, ...) }
    if not results[1] then
        return nil
    end
    return unpack(results, 2, table.maxn(results))
end

-- Returns name, icon, loaded. Before the item loads: "Item #<id>", the
-- question-mark icon (or the real icon, which the game often knows
-- already), and false.
function Info:Get(itemID)
    local environment = self.environment
    local item = namespace(environment, "C_Item")
    local name, _, _, _, _, _, _, _, _, icon = call(item ~= nil and item.GetItemInfo or environment.GetItemInfo, itemID)
    if icon == nil then
        icon = call(item ~= nil and item.GetItemIconByID or environment.GetItemIcon, itemID)
    end
    if name ~= nil then
        return name, icon or ItemInfo.PLACEHOLDER_ICON, true
    end
    self:Request(itemID)
    return "Item #" .. tostring(itemID), icon or ItemInfo.PLACEHOLDER_ICON, false
end

function Info:Name(itemID)
    return (self:Get(itemID))
end

function Info:Request(itemID)
    if self.requested[itemID] then
        return
    end
    self.requested[itemID] = true
    self:Listen()
    local item = namespace(self.environment, "C_Item")
    if item ~= nil and type(item.RequestLoadItemDataByID) == "function" then
        pcall(item.RequestLoadItemDataByID, itemID)
    end
end

function Info:Listen()
    if self.frame ~= nil or type(self.environment.CreateFrame) ~= "function" then
        return
    end
    local frame = self.environment.CreateFrame("Frame")
    frame:SetScript("OnEvent", function(_, _, itemID)
        if self.requested[itemID] then
            self.requested[itemID] = nil
            local index
            for index = 1, #self.listeners do
                pcall(self.listeners[index], itemID)
            end
        end
    end)
    frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    self.frame = frame
end

-- listener(itemID) when an item's data arrives.
function Info:OnLoaded(listener)
    table.insert(self.listeners, listener)
end

-- The item someone typed into the add box: an item ID, or an item's exact
-- name. Returns itemID, or nil and "empty", "unknown id" or "unknown name".
--
-- The game can only look an item up by name once it has loaded that item
-- (it's in the bags, on a vendor, linked in chat, ...), so names are a best
-- effort; IDs always work. An ID is checked with GetItemInfoInstant, which
-- answers from the client's own item table without a server request; a
-- client without it accepts any ID.
function Info:Resolve(text)
    if type(text) ~= "string" then
        return nil, "empty"
    end
    text = string.match(text, "^%s*(.-)%s*$")
    if text == "" then
        return nil, "empty"
    end
    local environment = self.environment
    local item = namespace(environment, "C_Item")
    local instant = item ~= nil and item.GetItemInfoInstant or environment.GetItemInfoInstant
    local digits = string.match(text, "^#?(%d+)$")
    if digits ~= nil then
        local itemID = tonumber(digits)
        if itemID == 0 then
            return nil, "unknown id"
        end
        if type(instant) == "function" and call(instant, itemID) == nil then
            return nil, "unknown id"
        end
        return itemID
    end
    local itemID = call(instant, text)
    if type(itemID) ~= "number" then
        local _, link = call(item ~= nil and item.GetItemInfo or environment.GetItemInfo, text)
        itemID = type(link) == "string" and tonumber(string.match(link, "item:(%d+)")) or nil
    end
    if itemID == nil then
        return nil, "unknown name"
    end
    return itemID
end

