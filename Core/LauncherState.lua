local _, addon = ...

-- What the launcher button should do, from the facts the adapter gathers.
-- Pure: no game calls.
--
-- facts:
--   enabled     the "Button in rested areas" setting
--   resting     the player is in a rested area
--   windowOpen  the EDC window is shown
--   putAway     ✕ closed the window since the last rest entry
--   short       how many items are short or missing
--   over        how many items are over a limit
--   excluded    the player is in an excluded place (no glow there)
-- Returns { shown, glow, lines }: whether the button shows, whether it
-- pulses red, and its tooltip lines.
local LauncherState = {
    TITLE = "EDC – Kit check",
    SQUARED_AWAY = "Squared away",
}
addon.LauncherState = LauncherState

-- "2 short · 1 to leave behind", "3 short", "1 to leave behind", or
-- "Squared away".
function LauncherState.CountsText(short, over)
    short, over = short or 0, over or 0
    local parts = {}
    if short > 0 then
        table.insert(parts, short .. " short")
    end
    if over > 0 then
        table.insert(parts, over .. " to leave behind")
    end
    if #parts == 0 then
        return LauncherState.SQUARED_AWAY
    end
    return table.concat(parts, " · ")
end

function LauncherState.Evaluate(facts)
    local wrong = (facts.short or 0) > 0 or (facts.over or 0) > 0
    -- The button and the window are never both shown.
    local shown = facts.enabled == true and facts.resting == true and facts.windowOpen ~= true
        and facts.putAway ~= true
    return {
        shown = shown,
        glow = shown and wrong and facts.excluded ~= true,
        lines = { LauncherState.TITLE, LauncherState.CountsText(facts.short, facts.over) },
    }
end
