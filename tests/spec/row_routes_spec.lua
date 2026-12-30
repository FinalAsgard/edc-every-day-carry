local test = require("tests.test_helper")

local addon = test.newAddon("Core/RowRoutes.lua", "Core/CharacterRoutes.lua", "Core/RecipeBook.lua", "Core/DerivedNeeds.lua", "Core/RouteMenus.lua")
local RowRoutes = addon.RowRoutes
local CharacterRoutes = addon.CharacterRoutes
local RouteMenus = addon.RouteMenus

local NAMES = { aria = "Aria", thrall = "Thrall", shaman = "Shaman" }

-- Character `current`'s routes for one item set as given.
local function routesFor(source, sourceKey, action, actionKey, current)
    local record = {}
    if source ~= nil then
        CharacterRoutes.SetSource(record, 100, source, sourceKey, sourceKey and (NAMES[sourceKey] or "Gone"))
    end
    if action ~= nil then
        CharacterRoutes.SetAction(record, 100, action, actionKey, actionKey and (NAMES[actionKey] or "Gone"))
    end
    return CharacterRoutes.Resolve(record, 100, current or "aria", NAMES)
end

test.test("no source and Bank have no tag, Bank picked outright included", function()
    test.assertEqual(nil, RowRoutes.Tag(routesFor()))
    test.assertEqual(nil, RowRoutes.Tag(routesFor(nil, nil, "bank")))
    test.assertEqual(nil, RowRoutes.Tag(nil))
end)

test.test("tags show only what's off the defaults", function()
    test.assertEqual("Source: Craft on Thrall", RowRoutes.Tag(routesFor("craft", "thrall")))
    test.assertEqual("Source: Craft", RowRoutes.Tag(routesFor("craft", "thrall", nil, nil, "thrall")))
    test.assertEqual("Source: Vendor", RowRoutes.Tag(routesFor("vendor")))
    test.assertEqual("Source: AH", RowRoutes.Tag(routesFor("ah")))
    test.assertEqual("Source: Gather", RowRoutes.Tag(routesFor("gather")))
    test.assertEqual("Disposition: Mail to Shaman", RowRoutes.Tag(routesFor(nil, nil, "mail", "shaman")))
    test.assertEqual("Disposition: Mail to Aria", RowRoutes.Tag(routesFor(nil, nil, "mail", "aria")),
        "Mail to me still shows what was picked")
    test.assertEqual("Disposition: Sell", RowRoutes.Tag(routesFor(nil, nil, "vendor")))
    test.assertEqual("Disposition: Craft", RowRoutes.Tag(routesFor(nil, nil, "craft")))
    test.assertEqual("Disposition: Destroy", RowRoutes.Tag(routesFor(nil, nil, "destroy")))
    test.assertEqual("Disposition: AH", RowRoutes.Tag(routesFor(nil, nil, "ah")))
    test.assertEqual("Source: Vendor · Disposition: Sell", RowRoutes.Tag(routesFor("vendor", nil, "vendor")))
end)

test.test("a forgotten character's tag keeps the name and says so", function()
    local tag, forgotten = RowRoutes.Tag(routesFor("craft", "gone", "mail", "gone"))
    test.assertEqual("Source: Craft on Gone (forgotten) · Disposition: Mail to Gone (forgotten)", tag)
    test.assertTrue(forgotten)
end)

test.test("menus check the character's current choice", function()
    local characters = RowRoutes.PickerCharacters({ { key = "aria", name = "Aria" },
        { key = "thrall", name = "Thrall" } }, "aria")
    local function checked(actions)
        local index
        for index = 1, #actions do
            if actions[index][3] then
                return actions[index][1]
            end
        end
    end
    test.assertEqual("None", checked(RouteMenus.Source(nil, characters, function() end)))
    test.assertEqual("AH", checked(RouteMenus.Source({ kind = "ah" }, characters, function() end)))
    test.assertEqual("Craft on ›", checked(RouteMenus.Source({ kind = "craft", character = "thrall" }, characters,
        function() end)))
    test.assertEqual("Craft (self)", checked(RouteMenus.Source({ kind = "craft", character = "aria" }, characters,
        function() end)))
    test.assertEqual("Bank", checked(RouteMenus.Action(nil, characters, function() end)), "no entry is Bank")
    test.assertEqual("Destroy", checked(RouteMenus.Action({ kind = "destroy" }, characters, function() end)))
    local picked
    local source = RouteMenus.Source(nil, characters, function(kind, key)
        picked = tostring(kind) .. ":" .. tostring(key)
    end)
    source[#source - 2][2]()
    test.assertEqual("craft:aria", picked, "Craft (self) is the character's own key")
    local craft = source[#source - 1].submenu()
    test.assertEqual("Thrall", craft[1][1], "other characters only")
    test.assertEqual(1, #craft)
    craft[1][2]()
    test.assertEqual("craft:thrall", picked)
    test.assertEqual("From ›", source[#source][1])
    local from = source[#source].submenu()
    test.assertEqual("Thrall", from[1][1], "From lists other characters only")
    test.assertEqual(1, #from)
    from[1][2]()
    test.assertEqual("from:thrall", picked)
    test.assertEqual("From ›", checked(RouteMenus.Source({ kind = "from", character = "thrall" }, characters,
        function() end)))
end)

test.test("pickers list this character first, then the rest alphabetically", function()
    local characters = {
        { key = "zed", name = "Zed" },
        { key = "thrall", name = "Thrall" },
        { key = "aria", name = "Aria" },
        { key = "bree", name = "bree" },
    }
    local picked = RowRoutes.PickerCharacters(characters, "thrall")
    local order = {}
    local index
    for index = 1, #picked do
        table.insert(order, picked[index].name)
    end
    test.assertEqual("Thrall,Aria,bree,Zed", table.concat(order, ","))
    test.assertTrue(picked[1].current)
    test.assertEqual(nil, picked[2].current)
end)

test.test("Kit check labels: the source on Still need, the action (Bank by default) on Leave behind", function()
    test.assertEqual(nil, RowRoutes.SourceLabel(routesFor()))
    test.assertEqual("Bank", RowRoutes.ActionLabel(routesFor()))
    test.assertEqual("Crafted on Thrall", RowRoutes.SourceLabel(routesFor("craft", "thrall")))
    test.assertEqual("Craft", RowRoutes.SourceLabel(routesFor("craft", "thrall", nil, nil, "thrall")))
    test.assertEqual("Mail to Thrall", RowRoutes.ActionLabel(routesFor(nil, nil, "mail", "thrall")))
    test.assertEqual("Bank", RowRoutes.ActionLabel(routesFor(nil, nil, "mail", "thrall", "thrall")))
    test.assertEqual("Gather", RowRoutes.SourceLabel(routesFor("gather")))
    test.assertEqual("Sell", RowRoutes.ActionLabel(routesFor(nil, nil, "vendor")))
end)

test.test("Kit check rows group by where to get them, and by disposition", function()
    test.assertEqual("Bank", select(2, RowRoutes.NeedGroup({ source = "vendor" }, true)), "own bank covers it")
    test.assertEqual("Vendor", select(2, RowRoutes.NeedGroup({ source = "vendor" })))
    test.assertEqual("Crafted on Thrall", select(2, RowRoutes.NeedGroup({ source = "craftedOn",
        sourceCharacter = "thrall", sourceName = "Thrall" })))
    test.assertEqual("No source", select(2, RowRoutes.NeedGroup({})))
    test.assertEqual("Mail to Brin", select(2, RowRoutes.LeaveGroup({ action = "mail", actionCharacter = "brin",
        actionName = "Brin" })))
    test.assertEqual("Sell", select(2, RowRoutes.LeaveGroup({ action = "vendor" })))
    test.assertEqual("Bank", select(2, RowRoutes.LeaveGroup({ action = "bank" })))

    local items = { { id = 1, routes = {} }, { id = 2, routes = { source = "vendor" } },
        { id = 3, routes = { source = "craftedOn", sourceCharacter = "zed", sourceName = "Zed" } },
        { id = 4, routes = { source = "vendor" } }, { id = 5, routes = { source = "vendor" }, covered = true },
        { id = 6, routes = { source = "craftedOn", sourceCharacter = "ash", sourceName = "Ash" } } }
    local groups = RowRoutes.Groups(items, function(item)
        return RowRoutes.NeedGroup(item.routes, item.covered)
    end)
    local text = {}
    local index
    for index = 1, #groups do
        local ids = {}
        local itemIndex
        for itemIndex = 1, #groups[index].items do
            table.insert(ids, groups[index].items[itemIndex].id)
        end
        table.insert(text, groups[index].label .. "=" .. table.concat(ids, "+"))
    end
    test.assertEqual("Bank=5,Vendor=2+4,Crafted on Ash=6,Crafted on Zed=3,No source=1", table.concat(text, ","))
end)

test.test("From rows: tag, label and group sit after Crafted on and before Gather", function()
    local from = { source = "from", sourceKind = "from", sourceCharacter = "banker", sourceName = "Banker" }
    test.assertEqual("Source: From Banker", RowRoutes.Tag(from))
    test.assertEqual("From Banker", RowRoutes.SourceLabel(from))
    local tag, forgotten = RowRoutes.Tag({ sourceForgotten = true, sourceKind = "from", sourceName = "Gone" })
    test.assertEqual("Source: From Gone (forgotten)", tag)
    test.assertTrue(forgotten)
    local groups = RowRoutes.Groups({
        { id = 1, routes = { source = "gather" } },
        { id = 2, routes = from },
        { id = 3, routes = { source = "craftedOn", sourceCharacter = "zed", sourceName = "Zed" } },
        { id = 4, routes = from },
    }, function(item)
        return RowRoutes.NeedGroup(item.routes)
    end)
    local labels = {}
    local index
    for index = 1, #groups do
        table.insert(labels, groups[index].label .. "=" .. #groups[index].items)
    end
    test.assertEqual("Crafted on Zed=1,From Banker=2,Gather=1", table.concat(labels, ","))
    test.assertEqual("Bank", select(2, RowRoutes.NeedGroup(from, true)), "own bank still comes first")
end)

test.test("an undecided stored item's surplus groups under No disposition", function()
    local routes = { action = "bank", undecided = true }
    local key, label = addon.RowRoutes.LeaveGroup(routes)
    test.assertEqual("undecided", key)
    test.assertEqual("No disposition", label)
    test.assertEqual("No disposition", addon.RowRoutes.ActionLabel(routes))
    test.assertEqual("bank", (addon.RowRoutes.LeaveGroup({ action = "bank" })), "an unstored item still banks")
end)

test.test("TagBlock puts Source and Disposition on separate lines (#169)", function()
    test.assertEqual(nil, RowRoutes.TagBlock(routesFor()))
    test.assertEqual("Source: Vendor", RowRoutes.TagBlock(routesFor("vendor")))
    test.assertEqual("Disposition: Mail to Shaman", RowRoutes.TagBlock(routesFor(nil, nil, "mail", "shaman")))
    test.assertEqual("Source: Vendor\nDisposition: Mail to Shaman",
        RowRoutes.TagBlock(routesFor("vendor", nil, "mail", "shaman")))
    test.assertEqual("Source: Vendor · Disposition: Mail to Shaman",
        RowRoutes.Tag(routesFor("vendor", nil, "mail", "shaman")), "the editors keep one line")
end)

test.test("RouteMenus.Filter keeps labels holding the text, case-insensitive and plain (#170)", function()
    local entries = { { label = "Craft into Heavy Armor Kit" }, { label = "Craft into Rugged Leather" },
        { label = "Craft into a+b (x)" } }
    test.assertEqual(3, #RouteMenus.Filter(entries, ""))
    test.assertEqual(3, #RouteMenus.Filter(entries, "   "))
    test.assertEqual(3, #RouteMenus.Filter(entries, nil))
    local kept = RouteMenus.Filter(entries, "  LEATHER ")
    test.assertEqual(1, #kept)
    test.assertEqual("Craft into Rugged Leather", kept[1].label)
    test.assertEqual(1, #RouteMenus.Filter(entries, "a+b (x)"), "no pattern matching")
    test.assertEqual(0, #RouteMenus.Filter(entries, "zzz"))
end)

test.test("RouteMenus.MenuWidth fits the widest label between the minimum and maximum (#170)", function()
    test.assertEqual(190, RouteMenus.MenuWidth(50, 54, 190, 340))
    test.assertEqual(254, RouteMenus.MenuWidth(200, 54, 190, 340))
    test.assertEqual(340, RouteMenus.MenuWidth(900, 54, 190, 340), "a longer label is cut off")
    test.assertEqual(190, RouteMenus.MenuWidth(nil, 54, 190, 340))
end)

test.test("CraftRecipes carries the search model: No recipe on top, every recipe as an entry (#170)", function()
    local recipes = {}
    local index
    for index = 1, 20 do
        recipes[index] = { recipeID = index, label = "R" .. index }
    end
    local chosen
    local actions = RouteMenus.CraftRecipes(5, recipes, function(_, _, _, recipeID)
        chosen = recipeID
    end)
    test.assertEqual("No recipe", actions.search.top[1][1])
    test.assertEqual(20, #actions.search.entries)
    test.assertTrue(actions.search.entries[5][3], "the saved recipe is checked")
    test.assertEqual("Craft into R7", actions.search.entries[7].label)
    actions.search.entries[7][2]()
    test.assertEqual(7, chosen)
    test.assertEqual(nil, actions[#actions].submenu() and actions[#actions].submenu().search, "later pages carry none")
end)
