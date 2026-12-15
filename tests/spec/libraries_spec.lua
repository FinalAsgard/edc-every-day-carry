local test = require("tests.test_helper")
local LibraryList = require("tools.library_list")

local MANIFESTS = {
    "EveryDayCarry_Camelot.toc",
    "EveryDayCarry_Mainline.toc",
    "EveryDayCarryDev_Camelot.toc",
    "EveryDayCarryDev_Mainline.toc",
}

local function listEntries()
    local entries, listError = LibraryList.Parse()
    test.assertTrue(entries ~= nil, "library list parses: " .. tostring(listError))
    return entries
end

local function copy(value)
    if type(value) ~= "table" then
        return value
    end
    local result = {}
    local key, item
    for key, item in pairs(value) do
        result[key] = copy(item)
    end
    return result
end

test.test("library list pins only the libraries EDC uses, in load order", function()
    local entries = listEntries()
    local expected = { "LibStub", "CallbackHandler-1.0", "LibDataBroker-1.1", "LibDBIcon-1.0" }

    test.assertEqual(#expected, #entries, "library count")
    local index
    for index = 1, #expected do
        test.assertEqual(expected[index], entries[index].major, "library " .. index)
        test.assertTrue(entries[index].tag ~= "", entries[index].name .. " is pinned")
        test.assertEqual("Libs/", string.sub(entries[index].target, 1, 5))
    end
end)

test.test(".pkgmeta externals match the library list", function()
    local pkgmeta = assert(LibraryList.ParsePkgmeta())
    local problems = LibraryList.Compare(listEntries(), pkgmeta)

    test.assertEqual(0, #problems, table.concat(problems, "; "))
end)

test.test("library consistency check reports every kind of drift", function()
    local entries = listEntries()
    local pkgmeta = copy(assert(LibraryList.ParsePkgmeta()))

    pkgmeta.externals["Libs/LibDataBroker-1.1"].tag = "v0.0.1"
    pkgmeta.externals["Libs/LibStub"].url = "https://example.invalid/libstub"
    pkgmeta.externals["Libs/LibDBIcon-1.0"].type = nil
    pkgmeta.externals["Libs/CallbackHandler-1.0"] = nil
    pkgmeta.externals["Libs/Extra"] = { path = "Libs/Extra", url = "https://example.invalid/extra" }
    table.insert(pkgmeta.externalOrder, "Libs/Extra")

    local problems = table.concat(LibraryList.Compare(entries, pkgmeta), "\n")

    test.assertContains(problems, "Libs/LibDataBroker-1.1 tag is v0.0.1")
    test.assertContains(problems, "Libs/LibStub url is https://example.invalid/libstub")
    test.assertContains(problems, "Libs/LibDBIcon-1.0 type is git in .pkgmeta but svn")
    test.assertContains(problems, "Libs/CallbackHandler-1.0 is pinned in the list but missing from .pkgmeta")
    test.assertContains(problems, "Libs/Extra is in .pkgmeta but not in the library list")
end)

test.test(".pkgmeta names the package and ignores development-only files", function()
    local pkgmeta = assert(LibraryList.ParsePkgmeta())
    local ignored = {}
    local index
    for index = 1, #pkgmeta.ignore do
        ignored[pkgmeta.ignore[index]] = true
    end

    test.assertEqual("EveryDayCarry", pkgmeta.packageAs)
    local required = {
        ".github",
        "ai",
        "EveryDayCarryDev_Camelot.toc",
        "EveryDayCarryDev_Mainline.toc",
        "docs",
        "tests",
        "tools",
    }
    for index = 1, #required do
        test.assertTrue(ignored[required[index]], required[index] .. " is ignored")
    end
end)

test.test("every manifest loads the libraries first, in list order", function()
    local libraryLines = LibraryList.ManifestLines(listEntries())
    local manifestIndex, lineIndex
    for manifestIndex = 1, #MANIFESTS do
        local lines = test.manifestLines(MANIFESTS[manifestIndex])
        for lineIndex = 1, #libraryLines do
            test.assertEqual(libraryLines[lineIndex], lines[lineIndex], MANIFESTS[manifestIndex] .. " line " .. lineIndex)
        end
        for lineIndex = #libraryLines + 1, #lines do
            test.assertTrue(
                string.sub(lines[lineIndex], 1, 5) ~= "Libs/",
                MANIFESTS[manifestIndex] .. " loads a library after add-on code"
            )
        end
    end
end)

test.test("the load-time check requires exactly the listed libraries", function()
    local addon = test.newAddon("Core/LibraryCheck.lua")
    local entries = listEntries()
    local required = addon.LibraryCheck.REQUIRED

    test.assertEqual(#entries, #required, "required library count")
    local index
    for index = 1, #entries do
        test.assertEqual(entries[index].major, required[index].major)
        test.assertEqual(entries[index].name, required[index].name)
    end
end)

test.test("the spec's library stand-ins cover every listed library", function()
    local entries = listEntries()
    local index
    test.assertEqual(#entries - 1, #test.LIBRARY_MAJORS)
    for index = 2, #entries do
        test.assertEqual(entries[index].major, test.LIBRARY_MAJORS[index - 1])
    end
end)

local function check(environment)
    local addon = test.newAddon("Adapters/Client.lua", "Core/LibraryCheck.lua")
    local client = addon.Client.Create(environment)
    return addon.LibraryCheck.Missing(client), addon.LibraryCheck.MissingMessage(client)
end

test.test("with every library present there is no message", function()
    local missing, message = check({ LibStub = test.fakeLibStub(test.LIBRARY_MAJORS) })

    test.assertEqual(0, #missing)
    test.assertEqual(nil, message)
end)

test.test("a LibStub that raises counts its libraries as missing", function()
    local missing, message = check({
        LibStub = {
            GetLibrary = function()
                error("broken registry")
            end,
        },
    })

    test.assertEqual("CallbackHandler-1.0,LibDataBroker-1.1,LibDBIcon-1.0", table.concat(missing, ","))
    test.assertContains(message, "Missing libraries: CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0.")
end)

local function readFile(path)
    local file = assert(io.open(path, "r"))
    local text = file:read("*a")
    file:close()
    return text
end

test.test("the release changelog is declared to the packager and never committed", function()
    local pkgmeta = readFile(".pkgmeta")
    test.assertTrue(string.find(pkgmeta, "\nmanual%-changelog:\n  filename: CHANGELOG%.md\n") ~= nil,
        ".pkgmeta declares CHANGELOG.md as the manual changelog")
    local ignored = false
    local line
    for line in string.gmatch(readFile(".gitignore"), "[^\n]+") do
        ignored = ignored or line == "CHANGELOG.md"
    end
    test.assertTrue(ignored, "CHANGELOG.md is git-ignored")
end)

test.test("the package ships an MIT license for FinalAsgard", function()
    local license = readFile("LICENSE")
    test.assertTrue(string.find(license, "^MIT License") ~= nil, "LICENSE is the MIT license")
    test.assertTrue(string.find(license, "Copyright %(c%) %d+ FinalAsgard") ~= nil, "LICENSE names FinalAsgard")
end)
