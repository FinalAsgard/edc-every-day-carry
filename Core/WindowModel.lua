local _, addon = ...

-- The EDC window's state, apart from its frames: which view is showing
-- (compact Kit check or the expanded editor), which side-panel page, the
-- title for that, and where the frame goes so its round header icon sits on
-- the saved spot.
local WindowModel = {
    -- The side panel's pages, top to bottom; the Field Manual and Settings sit at the bottom, Settings last.
    PAGES = {
        { id = "base", label = "Base loadout" },
        { id = "profiles", label = "Mission profiles" },
        { id = "lists", label = "My lists" },
        { id = "library", label = "Library" },
        { id = "storage", label = "Manage storage" },
        { id = "manual", label = "Field Manual", bottom = true },
        { id = "settings", label = "Settings", bottom = true },
    },
    -- The round icon's center, in the frame's units from its top-left.
    ICON_X = 30,
    ICON_Y = 30,
}
addon.WindowModel = WindowModel

local Model = {}
Model.__index = Model

function WindowModel.Create()
    return setmetatable({ view = "compact", page = "base" }, Model)
end

local function isPage(id)
    local index
    for index = 1, #WindowModel.PAGES do
        if WindowModel.PAGES[index].id == id then
            return true
        end
    end
    return false
end

function Model:IsExpanded()
    return self.view == "expanded"
end

-- ✎: switches between the compact and expanded views in place.
function Model:ToggleView()
    self.view = self:IsExpanded() and "compact" or "expanded"
end

-- Back to the compact Kit check (the side-panel page is kept for ✎).
function Model:ShowCompact()
    self.view = "compact"
end

-- Expands the window on one side-panel page.
function Model:ShowPage(id)
    if not isPage(id) then
        return false
    end
    self.view = "expanded"
    self.page = id
    return true
end

function Model:Title()
    local name
    if not self:IsExpanded() then
        name = "Kit check"
    elseif self.page == "settings" then
        name = "Settings"
    elseif self.page == "manual" then
        name = "Field Manual"
    else
        name = "Loadouts"
    end
    return addon.Identity.shortName .. " – " .. name
end

-- Where the frame's top-left goes, relative to the screen's bottom-left and
-- in the frame's own (scaled) units, for the icon to sit at `position`
-- (screen units). Nil when no position is saved.
-- Nil too when the result isn't a finite number (a damaged saved spot), so
-- the window falls back to its default place.
local function isFinite(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

function WindowModel.FrameOffset(position, scale)
    if type(position) ~= "table" or not isFinite(scale) or scale <= 0 then
        return nil
    end
    local left = position.x / scale - WindowModel.ICON_X
    local top = position.y / scale + WindowModel.ICON_Y
    if not isFinite(left) or not isFinite(top) then
        return nil
    end
    return left, top
end

-- The icon's spot in screen units, from the frame's left and top edges in
-- its own units (as the game reports them after a drag).
function WindowModel.IconPosition(left, top, scale)
    return { x = (left + WindowModel.ICON_X) * scale, y = (top - WindowModel.ICON_Y) * scale }
end

-- The scale that puts the bottom-right corner under the cursor: the icon
-- is ICON_X/ICON_Y in from the top-left, so the corner is (width - ICON_X,
-- height - ICON_Y) frame units from the icon. Uses whichever direction
-- asks for more, so dragging diagonally feels natural.
function WindowModel.ScaleForCorner(spot, cursorX, cursorY, width, height)
    local across = (cursorX - spot.x) / (width - WindowModel.ICON_X)
    local down = (spot.y - cursorY) / (height - WindowModel.ICON_Y)
    return math.max(across, down)
end
