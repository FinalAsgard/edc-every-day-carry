local _, addon = ...

-- The starter kit for WoW Retail: a best guess until FinalAsgard's Retail
-- lists arrive (issue #71). Same shape as Data/StarterKit_Forever.lua.
addon.STARTER_KITS = addon.STARTER_KITS or {}

local function carry(itemID, count, ignore)
    return { itemID = itemID, mode = "carry", count = count, ignore = ignore == true }
end

local function never(itemID)
    return { itemID = itemID, mode = "limit", count = 0 }
end

addon.STARTER_KITS.retail = {
    universal = {
        carry(6948, 1, true), -- Hearthstone
        never(4471), -- Flint and Tinder
        never(4470), -- Simple Wood
    },
    character = {
        carry(117, 5), -- Tough Jerky
        carry(159, 5), -- Refreshing Spring Water
        carry(1251, 10, true), -- Linen Bandage
    },
    lists = {
        { key = "junkCloth", name = "Cloth", category = "Junk", linkAll = true,
            items = { never(2589), never(2592) } },
        { key = "junkRawFood", name = "Raw Food", category = "Junk", linkAll = true,
            items = { never(2677), never(723), never(2924) } },
        { key = "mining", name = "Mining", category = "Professions",
            subcategory = "Mining",
            items = { carry(2901, 1), never(2770), never(2835) } },
        { key = "blacksmithDaily", name = "Blacksmith Daily Carry", category = "Professions",
            subcategory = "Blacksmithing", items = { never(5956) } },
        { key = "blacksmithForge", name = "Blacksmith Forge Work", category = "Professions",
            subcategory = "Blacksmithing", items = { carry(5956, 1) } },
    },
    profiles = {
        { name = "Questing", lists = { "junkCloth", "junkRawFood" } },
        { name = "Crafting", lists = {} },
    },
    selected = "Questing",
}
