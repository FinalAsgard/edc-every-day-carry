local _, addon = ...

-- The moving-out quotes in a shuffled order with no repeats until every one
-- has been shown. Pure, with an injected random source. The state is saved
-- account-wide ({ order, position, last }), so reloads and other
-- characters carry on through the same order. A used-up order, or one made
-- for a list of a different size, is reshuffled, and a fresh order never
-- starts with the quote shown last.
local QuoteDeck = {}
addon.QuoteDeck = QuoteDeck

local Deck = {}
Deck.__index = Deck

-- quotes: { { text, by }, ... }; state: the saved table; random(n) -> 1..n.
function QuoteDeck.Create(quotes, state, random)
    return setmetatable({ quotes = quotes, state = state, random = random }, Deck)
end

function Deck:Shuffle()
    local count = #self.quotes
    local order = {}
    local index
    for index = 1, count do
        order[index] = index
    end
    for index = count, 2, -1 do
        local other = self.random(index)
        order[index], order[other] = order[other], order[index]
    end
    if count > 1 and order[1] == self.state.last then
        order[1], order[2] = order[2], order[1]
    end
    self.state.order, self.state.position = order, 1
end

function Deck:Valid()
    local order = self.state.order
    return type(order) == "table" and #order == #self.quotes and type(self.state.position) == "number"
        and self.state.position >= 1 and self.state.position <= #order
end

-- The next quote, or nil when there are none.
function Deck:Next()
    if #self.quotes == 0 then
        return nil
    end
    if not self:Valid() then
        self:Shuffle()
    end
    local index = self.state.order[self.state.position]
    if type(index) ~= "number" or self.quotes[index] == nil then
        self:Shuffle()
        index = self.state.order[1]
    end
    self.state.position = self.state.position + 1
    self.state.last = index
    return self.quotes[index]
end
