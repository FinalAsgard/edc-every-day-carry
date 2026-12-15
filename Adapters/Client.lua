local _, addon = ...

-- The WoW API calls the core modules need, behind one small table so they can
-- be faked in tests. Every call tolerates a missing API.
local Client = {}
addon.Client = Client

local Adapter = {}
Adapter.__index = Adapter

function Client.Create(environment)
    return setmetatable({ environment = environment }, Adapter)
end

-- One line in the chat frame (or the plain print where there's none).
function Adapter:Print(message)
    local chat = self.environment.DEFAULT_CHAT_FRAME
    if type(chat) == "table" and type(chat.AddMessage) == "function"
        and pcall(chat.AddMessage, chat, message)
    then
        return
    end
    local print = self.environment.print
    if type(print) == "function" then
        pcall(print, message)
    end
end

local function withoutLeadingSlash(command)
    return (string.gsub(command, "^/", ""))
end

-- Registers `command` and `alias` (each with its leading slash) to call
-- handler(input). Returns true when they were registered.
function Adapter:RegisterSlashCommand(command, alias, key, handler)
    local environment = self.environment
    local registerNew = environment.RegisterNewSlashCommand
    if type(registerNew) == "function"
        and pcall(registerNew, handler, withoutLeadingSlash(command), withoutLeadingSlash(alias))
    then
        return true
    end
    if type(environment.SlashCmdList) ~= "table" then
        return false
    end
    environment["SLASH_" .. key .. "1"] = command
    environment["SLASH_" .. key .. "2"] = alias
    environment.SlashCmdList[key] = handler
    return true
end

function Adapter:HasLibStub()
    return self.environment.LibStub ~= nil
end

-- A library registered with LibStub, or nil when it's missing or LibStub
-- itself is missing or broken.
function Adapter:GetLibrary(major)
    local libStub = self.environment.LibStub
    if libStub == nil or type(libStub.GetLibrary) ~= "function" then
        return nil
    end
    local ok, library = pcall(libStub.GetLibrary, libStub, major, true)
    if not ok then
        return nil
    end
    return library
end

function Adapter:GetAccountDatabase()
    return self.environment[addon.Identity.databaseName]
end

function Adapter:SetAccountDatabase(database)
    self.environment[addon.Identity.databaseName] = database
    return true
end

function Adapter:CreateEventFrame()
    local createFrame = self.environment.CreateFrame
    if type(createFrame) ~= "function" then
        return nil
    end
    local ok, frame = pcall(createFrame, "Frame")
    if not ok then
        return nil
    end
    return frame
end

function Adapter:SetEventHandler(frame, handler)
    frame:SetScript("OnEvent", handler)
end

function Adapter:RegisterEvent(frame, eventName)
    frame:RegisterEvent(eventName)
end

function Adapter:IsLoggedIn()
    local isLoggedIn = self.environment.IsLoggedIn
    return type(isLoggedIn) == "function" and isLoggedIn() == true
end

local function call(environment, name, ...)
    local api = environment[name]
    if type(api) ~= "function" then
        return nil
    end
    local results = { pcall(api, ...) }
    if not results[1] then
        return nil
    end
    return unpack(results, 2, table.maxn(results))
end

function Adapter:GetPlayerName()
    return (call(self.environment, "UnitName", "player"))
end

function Adapter:GetRealmName()
    return (call(self.environment, "GetRealmName"))
end

-- The class's file token (for example "WARRIOR"), which every locale shares.
function Adapter:GetPlayerClass()
    local _, classFile = call(self.environment, "UnitClass", "player")
    return classFile
end

function Adapter:GetTime()
    return (call(self.environment, "time"))
end

-- What `/edc probe client` reports: the build, and which of the APIs later
-- features rely on this client has. Reads only.
function Adapter:ClientFacts(profile)
    local environment = self.environment
    local version, build, _, interface = call(environment, "GetBuildInfo")
    local function has(value)
        return (value ~= nil and value ~= false) and "yes" or "no"
    end
    local container = environment.C_Container
    local tooltipData = environment.TooltipDataProcessor
    local gameTooltip = environment.GameTooltip
    local tooltipScript = "no"
    if type(gameTooltip) == "table" and type(gameTooltip.HasScript) == "function" then
        local ok, hasScript = pcall(gameTooltip.HasScript, gameTooltip, "OnTooltipSetItem")
        tooltipScript = ok and hasScript and "yes" or "no"
    end
    return {
        "Client: " .. tostring(profile.label) .. " (" .. tostring(profile.id) .. ")",
        "Build: " .. tostring(version) .. " (" .. tostring(build) .. "), interface " .. tostring(interface),
        "WOW_PROJECT_ID: " .. tostring(environment.WOW_PROJECT_ID),
        "C_Container: " .. has(container) ..
            (type(container) == "table" and (", GetContainerNumSlots: " .. has(container.GetContainerNumSlots)) or ""),
        "Legacy GetContainerNumSlots: " .. has(environment.GetContainerNumSlots),
        "TooltipDataProcessor: " .. has(tooltipData) ..
            (type(tooltipData) == "table" and (", AddTooltipPostCall: " .. has(tooltipData.AddTooltipPostCall)) or ""),
        "GameTooltip OnTooltipSetItem: " .. tooltipScript,
        "Settings API: " .. has(type(environment.Settings) == "table" and environment.Settings.RegisterCanvasLayoutCategory) ..
            ", InterfaceOptions_AddCategory: " .. has(environment.InterfaceOptions_AddCategory),
        "RegisterNewSlashCommand: " .. has(environment.RegisterNewSlashCommand),
    }
end
