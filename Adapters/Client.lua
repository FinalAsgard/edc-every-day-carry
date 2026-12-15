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

function Adapter:Print(message)
    local print = self.environment.print
    if type(print) == "function" then
        print(message)
    end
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
    local ok, first, second = pcall(api, ...)
    if not ok then
        return nil
    end
    return first, second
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
