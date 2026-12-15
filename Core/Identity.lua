local addonName, addon = ...

-- The only place release and development names differ. Every other module
-- reads the current build's names from `addon.Identity`.
local VARIANTS = {
    EveryDayCarry = {
        displayName = "EDC – Every Day Carry",
        shortName = "EDC",
        slashAlias = "/everydaycarry",
        slashCommand = "/edc",
    },
    EveryDayCarryDev = {
        displayName = "EDC – Every Day Carry (Dev)",
        shortName = "EDC Dev",
        slashAlias = "/everydaycarrydev",
        slashCommand = "/edcdev",
        isDev = true,
    },
}

local variant = VARIANTS[addonName]
if variant == nil then
    error("unsupported EDC add-on identity: " .. tostring(addonName))
end

addon.Identity = {
    addonName = addonName,
    databaseName = addonName .. "DB",
    displayName = variant.displayName,
    shortName = variant.shortName,
    -- Starts every chat message: the short name in the add-on's oxide red.
    chatPrefix = "|cffc0503a[" .. variant.shortName .. "]|r",
    slashAlias = variant.slashAlias,
    slashCommand = variant.slashCommand,
    slashKey = string.upper(string.sub(variant.slashCommand, 2)),
    isDev = variant.isDev == true,
}
