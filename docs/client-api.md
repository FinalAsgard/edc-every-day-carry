# Client API surface

What each client offers EDC, from the `/edc probe` topics run in game (issue #9). Later slices choose their APIs from this page; a "best guess" in the code should point here once it is confirmed.

Status: **Forever** checked on build 1.60.1 (71427), interface 16001, except `bank`. **Retail** not checked yet.

## Summary

Forever exposes the modern, Retail-style APIs for everything EDC needs so far. Neither client needs the legacy globals.

| Need | Forever (16001) | Retail |
|---|---|---|
| Bag contents | `C_Container` (no legacy `GetContainerNumSlots`) | not checked |
| Reagent bag | yes: bag ID 5 (`Enum.BagIndex.ReagentBag`), `NUM_REAGENTBAG_SLOTS` 1 | not checked |
| Item info | `C_Item.GetItemInfo`, `C_Item.GetItemCount` (bank and reagent-bank flags work) | not checked |
| Quality ranks | `C_TradeSkillUI` present; reagent and crafted quality are `nil` for ordinary items | not checked |
| Resting | `IsResting`, `PLAYER_UPDATE_RESTING` | not checked |
| Combat | `UnitAffectingCombat`, `InCombatLockdown`, `PLAYER_REGEN_ENABLED`/`DISABLED` | not checked |
| Bag windows | `ContainerFrameCombinedBags` and `ContainerFrameN`, item buttons via `EnumerateValidItems` | not checked |
| Tooltips | `TooltipDataProcessor.AddTooltipPostCall`; no `OnTooltipSetItem` script | not checked |
| Options panel | `Settings` API; no `InterfaceOptions_AddCategory` | not checked |
| Slash commands | `RegisterNewSlashCommand` | not checked |
| Bank | not checked yet | not checked |

## Forever details

### client

- `WOW_PROJECT_ID` is 18.
- `C_Container.GetContainerNumSlots` exists; the legacy global does not.
- `TooltipDataProcessor.AddTooltipPostCall` exists; `GameTooltip` has no `OnTooltipSetItem` script.
- The `Settings` canvas-layout API exists; `InterfaceOptions_AddCategory` does not.

### bags

- Bags 0–4 plus the reagent bag at ID 5. `NUM_BAG_SLOTS` is 4.
- `C_Container.GetContainerItemInfo` returns a table with: `hasLoot`, `hasNoValue`, `hyperlink`, `iconFileID`, `isBound`, `isFiltered`, `isLocked`, `isReadable`, `itemID`, `itemName`, `quality`, `stackCount`.
- The reagent bag holds more than reagents (a Skinning Knife was in it), so EDC counts it like any other bag.
- `C_Item.GetItemInfo` returns the usual list, including `classID` and `subClassID` (Light Leather: 7/6, max stack 20).
- `C_Item.GetItemCount(id)`, `(id, true)` and `(id, true, false, true)` give bags only, with bank, and with bank and reagent bank (36, 72, 72 for Light Leather).
- `C_TradeSkillUI` exists, but `GetItemReagentQualityByItemInfo` and `GetItemCraftedQualityByItemInfo` return `nil` for Light Leather. Whether quality-ranked items exist on Forever is still open (PRD #7).
- `BAG_UPDATE`, `BAG_UPDATE_DELAYED` and `ITEM_LOCK_CHANGED` exist. `C_EventUtils.IsEventValid` is available for checking events.

### rest

- `IsResting()` is true in the Lakeshire inn and false outside it, a few seconds apart.
- `GetRealZoneText` gave "Lakeshire Inn" inside and "Redridge Mountains" outside; the subzone stayed "Lakeshire". EDC should rely on `IsResting`, not zone names.
- `PLAYER_UPDATE_RESTING`, `ZONE_CHANGED`, `ZONE_CHANGED_NEW_AREA` and `PLAYER_REGEN_ENABLED`/`DISABLED` exist.

### bagframes

- The default UI uses the combined bag window (`ContainerFrameCombinedBags`, ID 0) for bags 0–4. The reagent bag opens on its own as `ContainerFrame6` (ID 5).
- Both reach their item buttons through `EnumerateValidItems`. The buttons are unnamed, so EDC must not look them up by global name.
- Each button has `GetBagID()`, `GetID()` (the slot) and an `IconBorder`, and is about 37×37.
- No bag replacement add-on was loaded during the check.

### tooltip

- `GameTooltip:GetItem()` returns the hovered item's name and link.
- The tooltip's owner frame is unnamed (`owner nil`).
- `GameTooltip:GetTooltipData()` returns a table with `type` 0 (`Enum.TooltipDataType.Item`), `id` (the item ID), `dataInstanceID`, `guid` and `lines`. EDC hooks item tooltips with `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, …)`.

### bank

Not checked yet: run `/edcdev probe bank` with the bank open.
