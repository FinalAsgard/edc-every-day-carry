local Harness = {
    failures = 0,
    tests = {},
}

Harness.DEFAULT_ADDON_NAME = "EveryDayCarry"

local function render(value)
    if type(value) == "string" then
        return string.format("%q", value)
    end
    return tostring(value)
end

function Harness.test(name, callback)
    table.insert(Harness.tests, { name = name, callback = callback })
end

function Harness.assertEqual(expected, actual, message)
    if expected ~= actual then
        error((message or "values differ") .. ": expected " .. render(expected) .. ", got " .. render(actual), 2)
    end
end

function Harness.assertTrue(value, message)
    if value ~= true then
        error((message or "expected true") .. ", got " .. render(value), 2)
    end
end

function Harness.assertFalse(value, message)
    if value ~= false then
        error((message or "expected false") .. ", got " .. render(value), 2)
    end
end

function Harness.assertContains(haystack, needle, message)
    if type(haystack) ~= "string" or string.find(haystack, needle, 1, true) == nil then
        error((message or "text not found") .. ": expected " .. render(haystack) .. " to contain " .. render(needle), 2)
    end
end

function Harness.loadAddonFile(path, addon, addonName)
    local chunk, loadError = loadfile(path)
    if chunk == nil then
        error(loadError, 2)
    end
    chunk(addonName or Harness.DEFAULT_ADDON_NAME, addon)
end

-- Runs an add-on file with `environment` as its globals, so WoW's API is
-- faked through a plain table.
function Harness.loadAddonFileInEnvironment(path, addon, environment, addonName)
    local chunk, loadError
    if type(setfenv) == "function" then
        chunk, loadError = loadfile(path)
    else
        chunk, loadError = loadfile(path, "t", environment)
    end
    if chunk == nil then
        error(loadError, 2)
    end
    if type(setfenv) == "function" then
        setfenv(chunk, environment)
    end
    chunk(addonName or Harness.DEFAULT_ADDON_NAME, addon)
end

function Harness.newAddonNamed(addonName, ...)
    local addon = {}
    local index

    Harness.loadAddonFile("Core/Identity.lua", addon, addonName)
    for index = 1, select("#", ...) do
        Harness.loadAddonFile(select(index, ...), addon, addonName)
    end

    return addon
end

function Harness.newAddon(...)
    return Harness.newAddonNamed(Harness.DEFAULT_ADDON_NAME, ...)
end

-- The manifest's `## Field: value` lines.
function Harness.manifestMetadata(path)
    local metadata = {}
    local line
    for line in io.lines(path) do
        local field, value = string.match(line, "^## ([%w%-]+):%s*(.-)%s*$")
        if field ~= nil then
            metadata[field] = value
        end
    end
    return metadata
end

-- Every file line in the manifest, libraries included, in order.
function Harness.manifestLines(path)
    local files = {}
    local line
    for line in io.lines(path) do
        line = line:gsub("%s+$", "")
        if line ~= "" and string.sub(line, 1, 2) ~= "##" then
            table.insert(files, line)
        end
    end
    return files
end

-- The add-on's own files in manifest order. Library files are skipped: the
-- specs fake them, so CI never needs the fetched libraries.
function Harness.manifestFiles(path)
    local files = {}
    local lines = Harness.manifestLines(path)
    local index
    for index = 1, #lines do
        if string.sub(lines[index], 1, 5) ~= "Libs/" then
            table.insert(files, lines[index])
        end
    end
    return files
end

-- A stand-in for LibStub with these majors registered.
function Harness.fakeLibStub(majors)
    local libraries = {}
    local index
    for index = 1, #majors do
        libraries[majors[index]] = { major = majors[index] }
    end
    local libStub = {}
    function libStub:GetLibrary(major, silent)
        if libraries[major] == nil and not silent then
            error("Cannot find a library instance of " .. tostring(major))
        end
        return libraries[major]
    end
    return libStub
end

Harness.LIBRARY_MAJORS = { "CallbackHandler-1.0", "LibDataBroker-1.1", "LibDBIcon-1.0" }

function Harness.run()
    local index

    for index = 1, #Harness.tests do
        local testCase = Harness.tests[index]
        local ok, failure = pcall(testCase.callback)
        if ok then
            io.write("PASS ", testCase.name, "\n")
        else
            Harness.failures = Harness.failures + 1
            io.write("FAIL ", testCase.name, "\n  ", failure, "\n")
        end
    end

    io.write(string.format("\n%d tests, %d failures\n", #Harness.tests, Harness.failures))
    return Harness.failures == 0
end

return Harness
