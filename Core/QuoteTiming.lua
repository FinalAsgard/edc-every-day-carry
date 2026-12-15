local _, addon = ...

-- How long the quote card stays: 4 s plus 0.05 s per character, at most
-- 12 s, then a 1 s fade. Pure.
local QuoteTiming = {
    BASE = 4,
    PER_CHARACTER = 0.05,
    MAX = 12,
    FADE = 1,
}
addon.QuoteTiming = QuoteTiming

function QuoteTiming.Duration(text)
    local length = type(text) == "string" and string.len(text) or 0
    return math.min(QuoteTiming.MAX, QuoteTiming.BASE + QuoteTiming.PER_CHARACTER * length)
end
