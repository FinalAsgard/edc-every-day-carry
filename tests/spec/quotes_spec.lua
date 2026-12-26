local test = require("tests.test_helper")
local FakeFrames = require("tests.fake_frames")

local addon = test.newAddon(
    "Core/Profiles.lua",
    "Core/Ignores.lua",
    "Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua",
    "Core/StorageList.lua", "Core/SupplyRequests.lua", "Core/Persistence.lua",
    "Core/SettingsModel.lua",
    "Core/QuoteDeck.lua",
    "Core/QuoteTiming.lua",
    "Data/Quotes.lua",
    "Adapters/Theme.lua",
    "Adapters/QuoteCard.lua"
)
local QuoteDeck, QuoteTiming = addon.QuoteDeck, addon.QuoteTiming

local function quotes(n)
    local list = {}
    local index
    for index = 1, n do
        list[index] = { text = "q" .. index }
    end
    return list
end

-- A seeded random source, so orders are repeatable.
local function seeded(seed)
    local value = seed
    return function(n)
        value = (value * 1103515245 + 12345) % 2147483648
        return (value % n) + 1
    end
end

test.test("every quote is shown once before any repeats", function()
    local deck = QuoteDeck.Create(quotes(10), {}, seeded(3))
    local seen, index = {}, nil
    for index = 1, 10 do
        local quote = deck:Next()
        test.assertEqual(nil, seen[quote.text], "no repeat within one pass")
        seen[quote.text] = true
    end
end)

test.test("the order survives a save and load (and another character)", function()
    local list = quotes(6)
    local state = {}
    local first = QuoteDeck.Create(list, state, seeded(5))
    local shown = { first:Next().text, first:Next().text }
    local saved = { order = state.order, position = state.position, last = state.last }
    local again = QuoteDeck.Create(list, saved, seeded(99))
    local rest = {}
    local index
    for index = 1, 4 do
        rest[index] = again:Next().text
    end
    local all = {}
    for _, text in ipairs(shown) do
        all[text] = true
    end
    for _, text in ipairs(rest) do
        test.assertEqual(nil, all[text], "carries on, no repeats across the reload")
        all[text] = true
    end
end)

test.test("a reshuffle never starts with the last quote shown", function()
    local seed
    for seed = 1, 40 do
        local deck = QuoteDeck.Create(quotes(3), {}, seeded(seed))
        local last
        local index
        for index = 1, 3 do
            last = deck:Next()
        end
        test.assertTrue(deck:Next() ~= last, "seed " .. seed)
    end
end)

test.test("a changed list size reshuffles; empty and single lists are handled", function()
    local state = {}
    QuoteDeck.Create(quotes(4), state, seeded(1)):Next()
    local grown = QuoteDeck.Create(quotes(5), state, seeded(1))
    grown:Next()
    test.assertEqual(5, #state.order)
    test.assertEqual(nil, QuoteDeck.Create({}, {}, seeded(1)):Next())
    local single = QuoteDeck.Create(quotes(1), {}, seeded(1))
    test.assertEqual("q1", single:Next().text)
    test.assertEqual("q1", single:Next().text)
end)

test.test("timing: 4 s + 0.05 s per character, capped at 12 s, with a 1 s fade", function()
    test.assertEqual(4.5, QuoteTiming.Duration(string.rep("x", 10)))
    test.assertEqual(9, QuoteTiming.Duration(string.rep("x", 100)))
    test.assertEqual(12, QuoteTiming.Duration(string.rep("x", 400)))
    test.assertEqual(1, QuoteTiming.FADE)
end)

test.test("the data file holds every quote in docs/quotes.md, in order", function()
    local bullets = {}
    local line
    for line in io.lines("docs/quotes.md") do
        if string.sub(line, 1, 2) == "- " then
            table.insert(bullets, string.sub(line, 3))
        end
    end
    test.assertEqual(#bullets, #addon.QUOTES)
    test.assertEqual("— " .. addon.QUOTES[1].by, string.match(bullets[1], "— .*$"))
    local index
    for index = 1, #bullets do
        if not string.find(bullets[index], " — ", 1, true) then
            test.assertEqual(nil, addon.QUOTES[index].by, "no attribution for bullet " .. index)
            test.assertEqual(bullets[index], addon.QUOTES[index].text)
        end
    end
end)

local function newCard()
    local environment = FakeFrames.install({})
    local card = addon.QuoteCard.Create({
        environment = environment,
        settings = addon.SettingsModel.Create({}),
        spot = function()
            return { x = 400, y = 300 }
        end,
    })
    return card
end

test.test("the card shows the quote and attribution, holds while hovered, and fades out", function()
    local card = newCard()
    card:Show({ text = string.rep("x", 20), by = "Patton" })
    local frame = card.frame
    test.assertTrue(frame:IsShown())
    test.assertEqual("— Patton", frame.by.text)
    test.assertEqual(5, card.duration)

    frame.scripts.OnEnter(frame)
    frame.scripts.OnUpdate(frame, 30)
    test.assertTrue(frame:IsShown(), "held while hovered")
    frame.scripts.OnLeave(frame)
    frame.scripts.OnUpdate(frame, 5.5)
    test.assertTrue(frame:IsShown(), "fading")
    test.assertEqual(0.5, frame.alpha)
    frame.scripts.OnUpdate(frame, 0.6)
    test.assertFalse(frame:IsShown(), "gone after the fade")
end)

test.test("no attribution hides that line; click and combat dismiss at once", function()
    local card = newCard()
    card:Show({ text = "All it takes is all you got." })
    test.assertFalse(card.frame.by:IsShown())
    card.frame.scripts.OnClick(card.frame)
    test.assertFalse(card.frame:IsShown())
    card:Show({ text = "Again." })
    card.frame.scripts.OnEvent(card.frame, "PLAYER_REGEN_DISABLED")
    test.assertFalse(card.frame:IsShown())
end)

test.test("beside the button the card has no icon of its own and sits to its right", function()
    local card = newCard()
    card:Show({ text = "Again." }, true)
    test.assertFalse(card.frame.icon:IsShown())
    card:Show({ text = "Again." })
    test.assertTrue(card.frame.icon:IsShown(), "at the spot, it has the icon")
end)

test.test("the card grows to fit a long quote once the text has wrapped", function()
    local card = newCard()
    local measured = 16
    card:Show({ text = string.rep("word ", 40), by = "Someone" })
    local frame = card.frame
    frame.quote.GetStringHeight = function()
        return measured
    end
    frame.by.GetStringHeight = function()
        return 13
    end
    frame.scripts.OnUpdate(frame, 0)
    measured = 96
    frame.scripts.OnUpdate(frame, 0)
    test.assertEqual(96 + 13 + 6 + 24, frame:GetHeight(), "quote, attribution and padding all inside")
end)
