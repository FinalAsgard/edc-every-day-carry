local _, addon = ...

-- When the Kit check may open by itself on entering a rested area. Pure:
-- the clock is injected (seconds), and the adapter reports what happens.
--
-- Suppression: after the window opens (by itself or by hand) or is
-- dismissed, it won't open by itself for SUPPRESS_SECONDS, or until the
-- player has been out of rest for more than AWAY_SECONDS, whichever comes
-- first.
local AutoOpenPolicy = {
    SUPPRESS_SECONDS = 600,
    AWAY_SECONDS = 120,
}
addon.AutoOpenPolicy = AutoOpenPolicy

local Policy = {}
Policy.__index = Policy

-- now: function() -> seconds
function AutoOpenPolicy.Create(now)
    return setmetatable({ now = now, suppressedUntil = nil, leftRestAt = nil, pending = false }, Policy)
end

-- The window opened or was dismissed: start (or restart) suppression.
function Policy:Suppress()
    self.suppressedUntil = self.now() + AutoOpenPolicy.SUPPRESS_SECONDS
end

function Policy:IsSuppressed()
    return self.suppressedUntil ~= nil and self.now() < self.suppressedUntil
end

-- Rest changed. Coming back after more than AWAY_SECONDS away ends any
-- suppression.
function Policy:RestChanged(resting)
    if resting then
        if self.leftRestAt ~= nil and self.now() - self.leftRestAt > AutoOpenPolicy.AWAY_SECONDS then
            self.suppressedUntil = nil
        end
        self.leftRestAt = nil
    else
        if self.leftRestAt == nil then
            self.leftRestAt = self.now()
        end
        self.pending = false
    end
end

-- facts: enabled (both "Button in rested areas" and "Open when something's
-- short"), resting, short, over, windowOpen, inCombat, inInstance, excluded.
-- Returns "open", "wait" (in combat: try again when combat ends), or nil.
function Policy:Decide(facts)
    local wrong = (facts.short or 0) > 0 or (facts.over or 0) > 0
    if not facts.enabled or not facts.resting or not wrong or facts.windowOpen or facts.inInstance
        or facts.excluded or self:IsSuppressed() then
        self.pending = false
        return nil
    end
    if facts.inCombat then
        self.pending = true
        return "wait"
    end
    self.pending = false
    return "open"
end
