local _, addon = ...

-- `/edc probe <topic>`: safe, dry-run reports of what the running client
-- offers, so the owner can check Forever's behavior in the game. Each later
-- slice registers its own topic. A topic only reads; it never changes state.
local Probe = {}
addon.Probe = Probe

local Registry = {}
Registry.__index = Registry

function Probe.Create()
    return setmetatable({ topics = {}, order = {} }, Registry)
end

-- run() -> a list of lines to print.
function Registry:Register(topic, description, run)
    if type(topic) ~= "string" or topic == "" or type(run) ~= "function" then
        return false
    end
    topic = string.lower(topic)
    if self.topics[topic] == nil then
        table.insert(self.order, topic)
    end
    self.topics[topic] = { description = description or "", run = run }
    return true
end

-- The lines `/edc probe <arguments>` prints.
function Registry:Lines(arguments)
    local prefix = addon.Identity.chatPrefix
    local topic = string.lower(string.match(arguments or "", "^%s*(%S*)") or "")
    local slash = addon.Identity.slashCommand

    if topic == "" or self.topics[topic] == nil then
        local lines = {}
        if topic ~= "" then
            table.insert(lines, prefix .. " Unknown probe topic '" .. topic .. "'.")
        end
        table.insert(lines, prefix .. " Probe topics (read-only):")
        local index
        for index = 1, #self.order do
            local name = self.order[index]
            table.insert(lines, "  " .. slash .. " probe " .. name .. " - " .. self.topics[name].description)
        end
        return lines
    end

    local lines = { prefix .. " Probe: " .. topic }
    local ok, result = pcall(self.topics[topic].run)
    if not ok then
        table.insert(lines, "  The probe failed: " .. tostring(result))
        return lines
    end
    local index
    for index = 1, #(result or {}) do
        table.insert(lines, "  " .. tostring(result[index]))
    end
    return lines
end
