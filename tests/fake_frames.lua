-- Stand-ins for the game's frames, for specs that draw the window. Frames,
-- textures and font strings all share one shape: they keep what the specs
-- check (shown, scripts, anchors, size, scale, text, colors, slider values),
-- and every other method does nothing.
local FakeFrames = {}

local Widget = {}

local function newWidget(environment, kind, name, parent)
    local widget = {
        kind = kind,
        name = name,
        parent = parent,
        shown = true,
        scripts = {},
        points = {},
        scale = 1,
        environment = environment,
    }
    table.insert(environment.frames, widget)
    if name ~= nil then
        environment[name] = widget
    end
    return setmetatable(widget, Widget)
end

local methods = {}

function methods:Show()
    self.shown = true
end

function methods:Hide()
    self.shown = false
end

function methods:IsShown()
    return self.shown
end

-- Shown when it and every parent is shown.
function methods:IsVisible()
    local widget = self
    while widget ~= nil do
        if not widget.shown then
            return false
        end
        widget = widget.parent
    end
    return true
end

function methods:SetScript(name, handler)
    self.scripts[name] = handler
end

function methods:GetScript(name)
    return self.scripts[name]
end

function methods:SetPoint(...)
    table.insert(self.points, { ... })
end

function methods:ClearAllPoints()
    self.points = {}
end

function methods:SetSize(width, height)
    self.width, self.height = width, height
end

function methods:SetWidth(width)
    self.width = width
end

function methods:GetHeight()
    return self.height
end

function methods:SetHeight(height)
    self.height = height
end

function methods:SetToplevel(toplevel)
    self.toplevel = toplevel
end

function methods:Raise()
    self.raised = (self.raised or 0) + 1
end

function methods:SetFrameStrata(strata)
    self.strata = strata
end

function methods:SetScale(scale)
    self.scale = scale
end

function methods:GetScale()
    return self.scale
end

function methods:GetLeft()
    return self.left
end

function methods:GetTop()
    return self.top
end

function methods:StartMoving()
    self.moving = true
end

function methods:StopMovingOrSizing()
    self.moving = false
end

function methods:SetWordWrap(wrap)
    self.wordWrap = wrap
end

function methods:SetText(text)
    self.text = text
end

function methods:GetText()
    return self.text
end

function methods:SetAlpha(alpha)
    self.alpha = alpha
end

function methods:GetAlpha()
    return self.alpha or 1
end

function methods:SetTextColor(r, g, b, a)
    self.color = { r, g, b, a }
end

function methods:SetVertexColor(r, g, b, a)
    self.color = { r, g, b, a }
end

function methods:SetDrawLayer(layer, sublevel)
    self.layer, self.sublevel = layer, sublevel
end

function methods:SetTexture(texture)
    self.texture = texture
end

function methods:SetValue(value)
    self.value = value
    if self.scripts.OnValueChanged ~= nil then
        self.scripts.OnValueChanged(self, value, false)
    end
end

function methods:GetValue()
    return self.value
end

function methods:SetMinMaxValues(min, max)
    self.min, self.max = min, max
end

function methods:RegisterEvent(eventName)
    self.events = self.events or {}
    self.events[eventName] = true
end

-- Edit boxes: one has focus at a time; losing it runs OnEditFocusLost.
function methods:SetFocus()
    local focused = self.environment.focusedBox
    if focused == self then
        return
    end
    if focused ~= nil then
        focused:ClearFocus()
    end
    self.environment.focusedBox = self
    if self.scripts.OnEditFocusGained ~= nil then
        self.scripts.OnEditFocusGained(self)
    end
end

function methods:ClearFocus()
    if self.environment.focusedBox ~= self then
        return
    end
    self.environment.focusedBox = nil
    if self.scripts.OnEditFocusLost ~= nil then
        self.scripts.OnEditFocusLost(self)
    end
end

function methods:HasFocus()
    return self.environment.focusedBox == self
end

function methods:CreateTexture()
    return newWidget(self.environment, "Texture", nil, self)
end

function methods:CreateFontString()
    return newWidget(self.environment, "FontString", nil, self)
end

-- Unknown methods (capitalized, as the game's are) do nothing; unknown
-- fields are nil.
Widget.__index = function(_, key)
    if methods[key] ~= nil then
        return methods[key]
    end
    if type(key) == "string" and string.match(key, "^%u") then
        return function() end
    end
    return nil
end

-- Gives `environment` CreateFrame, UIParent, UISpecialFrames and `frames`
-- (everything made, in order). Returns `environment`.
function FakeFrames.install(environment)
    environment.frames = {}
    environment.UISpecialFrames = {}
    environment.CreateFrame = function(kind, name, parent)
        return newWidget(environment, kind, name, parent)
    end
    environment.UIParent = environment.CreateFrame("Frame", "UIParent")
    return environment
end

-- The texts of every font string under `frame` that's visible.
function FakeFrames.visibleTexts(environment, frame)
    local texts = {}
    local index
    for index = 1, #environment.frames do
        local widget = environment.frames[index]
        if widget.kind == "FontString" and widget.text ~= nil and widget:IsVisible() then
            local ancestor = widget.parent
            while ancestor ~= nil and ancestor ~= frame do
                ancestor = ancestor.parent
            end
            if ancestor == frame then
                table.insert(texts, widget.text)
            end
        end
    end
    return texts
end

return FakeFrames
