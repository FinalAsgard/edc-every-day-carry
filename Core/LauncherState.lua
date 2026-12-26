local _, addon = ...

-- What the launcher button should do, from the facts the adapter gathers.
-- Pure: no game calls.
--
-- facts:
--   enabled     the "Button in rested areas" setting
--   resting     the player is in a rested area
--   windowOpen  the EDC window is shown
--   short       how many items are short or missing
--   over        how many items are over a limit
--   excluded    the player is in an excluded place (no button there)
--   putAway     right-clicked away since the last rest entry
--   supplyJob   Supply has work at the open bank or mailbox (glows too)
--   profile     the selected Mission Profile's name (optional)
-- Returns { shown, glow, lines }: whether the button shows, whether it
-- pulses red, and its tooltip lines (the title names the profile:
-- "EDC – Kit check · Questing").
local LauncherState = {
    TITLE = "EDC – Kit check",
    HINT = "Right-click to hide until your next rested area",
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

function LauncherState.Title(profile)
    if type(profile) == "string" and profile ~= "" then
        return LauncherState.TITLE .. " · " .. profile
    end
    return LauncherState.TITLE
end

function LauncherState.Evaluate(facts)
    local wrong = (facts.short or 0) > 0 or (facts.over or 0) > 0
    -- Always there in a rested area, except in an excluded place. The
    -- button and the window are never both shown.
    local shown = facts.enabled == true and facts.resting == true and facts.windowOpen ~= true
        and facts.excluded ~= true and facts.putAway ~= true
    return {
        shown = shown,
        glow = shown and (wrong or facts.supplyJob == true),
        lines = { LauncherState.Title(facts.profile), LauncherState.CountsText(facts.short, facts.over),
            LauncherState.HINT },
    }
end
