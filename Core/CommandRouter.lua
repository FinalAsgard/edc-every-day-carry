local _, addon = ...

-- Parses what follows `/edc` (or `/everydaycarry`) and runs the matching
-- command. A bare slash command runs the default command; registering the
-- slash commands with the game is done in an adapter.
local CommandRouter = {}
addon.CommandRouter = CommandRouter

local Router = {}
Router.__index = Router

-- Splits input into a lower-case command and the rest of the line.
function CommandRouter.Parse(input)
    if type(input) ~= "string" then
        return "", ""
    end
    local command, arguments = input:match("^%s*(%S*)%s*(.-)%s*$")
    return string.lower(command or ""), arguments or ""
end

-- output(message) prints one chat line.
function CommandRouter.Create(output)
    return setmetatable({
        commands = {},
        commandOrder = {},
        output = type(output) == "function" and output or function() end,
    }, Router)
end

-- options.hidden keeps a command (probes, tests) out of the help list; it
-- still runs when typed.
function Router:Register(command, description, handler, options)
    if type(command) ~= "string" or command == "" or type(handler) ~= "function" then
        return false
    end
    command = string.lower(command)
    if self.commands[command] == nil then
        table.insert(self.commandOrder, command)
    end
    self.commands[command] = {
        description = description or "",
        handler = handler,
        hidden = type(options) == "table" and options.hidden == true,
    }
    return true
end

-- `handler` runs when the slash command is typed with nothing after it.
function Router:SetDefault(description, handler)
    self.default = { description = description, handler = handler }
end

-- One line per command, so the list stays readable in chat.
function Router:HelpLines()
    local slash = addon.Identity.slashCommand
    local lines = { addon.Identity.chatPrefix .. " Commands:" }
    if self.default ~= nil then
        table.insert(lines, "  " .. slash .. " - " .. self.default.description)
    end
    local index
    for index = 1, #self.commandOrder do
        local command = self.commandOrder[index]
        if not self.commands[command].hidden then
            table.insert(lines, "  " .. slash .. " " .. command .. " - " .. self.commands[command].description)
        end
    end
    return lines
end

function Router:PrintHelp()
    local lines = self:HelpLines()
    local index
    for index = 1, #lines do
        self.output(lines[index])
    end
end

-- Runs the command. Returns true when one ran.
function Router:Execute(input)
    local command, arguments = CommandRouter.Parse(input)
    if command == "" and self.default ~= nil then
        self.default.handler()
        return true
    end
    local route = self.commands[command]
    if route == nil then
        self.output(addon.Identity.chatPrefix .. " Unknown command '" .. command ..
            "'. Type " .. addon.Identity.slashCommand .. " help.")
        return false
    end
    route.handler(arguments)
    return true
end
