local _, addon = ...

-- The starter kit for WoW Forever, from FinalAsgard's Starter Templates
-- (issue #71). StarterKit applies it: see Core/StarterKit.lua for the shape.
-- Rows marked `ignore` start ignored on each character the kit sets up, and
-- clear themselves the first time the item lands in the bags.
addon.STARTER_KITS = addon.STARTER_KITS or {}

local function carry(itemID, count, ignore)
    return { itemID = itemID, mode = "carry", count = count, ignore = ignore == true }
end

local function never(itemID)
    return { itemID = itemID, mode = "limit", count = 0 }
end

addon.STARTER_KITS.forever = {
    universal = {
        carry(6948, 1, true), -- Hearthstone
        carry(279981, 5, true),
        carry(211527, 1, true),
        never(4471), -- Flint and Tinder
        never(4470), -- Simple Wood
    },
    character = {
        carry(117, 5), -- Tough Jerky
        carry(159, 5), -- Refreshing Spring Water
        carry(1251, 10, true), -- Linen Bandage
        carry(118, 5, true), -- Minor Healing Potion (best guess)
    },
    -- Library lists, by a stable starter key. `linkAll` lists are linked to
    -- every character; the rest wait in the Library for Use list or Make a
    -- copy.
    lists = {
        { key = "junkCloth", name = "Cloth", category = "Junk", linkAll = true,
            items = { never(2592), never(2589) } },
        { key = "junkRawFood", name = "Raw Food", category = "Junk", linkAll = true,
            items = { never(2677), never(723), never(3172), never(2924) } },
        { key = "fishing", name = "Fishing", category = "Professions",
            subcategory = "Fishing",
            items = { carry(6256, 1), carry(6530, 10), never(6358), never(6361), never(6359), never(1326),
                never(6290), never(6303), never(6308) } },
        { key = "mining", name = "Mining", category = "Professions",
            subcategory = "Mining",
            items = { carry(2901, 1), never(2835), never(2770), never(2840) } },
        { key = "herbalism", name = "Herbalism", category = "Professions",
            subcategory = "Herbalism",
            items = { never(249399), never(3356), never(3820), never(2453), never(2452), never(2450), never(785),
                never(2449), never(3357) } },
        { key = "leatherworking", name = "Leatherworking", category = "Professions",
            subcategory = "Leatherworking",
            items = { never(2321), never(2320) } },
        { key = "skinning", name = "Skinning", category = "Professions",
            subcategory = "Skinning",
            items = { carry(7005, 1), never(2318), never(2934), never(783), never(2319), never(4232), never(4234) } },
        -- The hammer stays in the bank day to day; Forge Work's Carry beats
        -- Daily Carry's Never when both are on.
        { key = "blacksmithDaily", name = "Blacksmith Daily Carry", category = "Professions",
            subcategory = "Blacksmithing", items = { never(5956) } },
        { key = "blacksmithForge", name = "Blacksmith Forge Work", category = "Professions",
            subcategory = "Blacksmithing", items = { carry(5956, 1) } },
    },
    -- The starter profiles, after Custom. Their lists are starter keys.
    profiles = {
        { name = "Questing", lists = { "junkCloth", "junkRawFood" } },
        { name = "Crafting", lists = {} },
    },
    -- What a brand-new character starts on.
    selected = "Questing",
}
