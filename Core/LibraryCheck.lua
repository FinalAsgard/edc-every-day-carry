local _, addon = ...

-- Verifies at load that each required library registered itself, so a missing
-- or broken library becomes one clear message instead of Lua errors later.
-- REQUIRED must match tools/libraries.txt (checked by the specs).
local LibraryCheck = {
    REQUIRED = {
        { name = "LibStub", major = "LibStub" },
        { name = "CallbackHandler-1.0", major = "CallbackHandler-1.0" },
        { name = "LibDataBroker-1.1", major = "LibDataBroker-1.1" },
        { name = "LibDBIcon-1.0", major = "LibDBIcon-1.0" },
    },
}
addon.LibraryCheck = LibraryCheck

-- client: HasLibStub() and GetLibrary(major) -> the library or nil.
-- Returns the names of the missing libraries, in load order.
function LibraryCheck.Missing(client)
    local missing = {}
    local index
    for index = 1, #LibraryCheck.REQUIRED do
        local library = LibraryCheck.REQUIRED[index]
        local present
        if library.major == "LibStub" then
            present = client:HasLibStub()
        else
            present = client:GetLibrary(library.major) ~= nil
        end
        if not present then
            table.insert(missing, library.name)
        end
    end
    return missing
end

-- The one message printed at load when libraries are missing, or nil.
function LibraryCheck.MissingMessage(client)
    local missing = LibraryCheck.Missing(client)
    if #missing == 0 then
        return nil
    end
    return addon.Identity.chatPrefix .. " Missing libraries: " .. table.concat(missing, ", ") ..
        ". Reinstall the add-on, or in a development checkout run tools/Fetch-Libraries.ps1."
end
