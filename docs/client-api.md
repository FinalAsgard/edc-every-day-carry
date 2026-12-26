# Client API surface

What each client offers EDC, from the `/edc probe` topics run in game (issue #9). Later slices choose their APIs from this page; a "best guess" in the code should point here once it is confirmed.

Status: all six probes checked on **Forever** build 1.60.1 (71427), interface 16001, and on **Retail** build 12.1.7 (71423), interface 120107.

## Summary

Both clients expose the same modern APIs for everything EDC needs so far, and neither has the legacy globals. EDC can use one code path, with the differences below handled as data.

| Need | Forever (16001) | Retail (120107) |
|---|---|---|
| Bag contents | `C_Container` (no legacy `GetContainerNumSlots`) | same |
| Reagent bag | bag ID 5 (`Enum.BagIndex.ReagentBag`), `NUM_REAGENTBAG_SLOTS` 1 | same; 0 slots when no reagent bag is equipped |
| Item info | `C_Item.GetItemInfo`, `C_Item.GetItemCount` (bank and reagent-bank flags work) | same |
| Quality ranks | `C_TradeSkillUI` present; `nil` for unranked items | same; still unchecked on a ranked reagent |
| Resting | `IsResting`, `PLAYER_UPDATE_RESTING` | same |
| Combat | `UnitAffectingCombat`, `InCombatLockdown`, `PLAYER_REGEN_ENABLED`/`DISABLED` | same |
| Bag windows | Combined window (`ContainerFrameCombinedBags`) plus `ContainerFrame6` for the reagent bag | separate windows `ContainerFrame1`–`5` (combined window off) |
| Item buttons | unnamed, via `EnumerateValidItems`, with `GetBagID`, `GetID`, `IconBorder` | same |
| Tooltips | `TooltipDataProcessor.AddTooltipPostCall`; no `OnTooltipSetItem` | same |
| Options panel | `Settings` API; no `InterfaceOptions_AddCategory` | same |
| Slash commands | `RegisterNewSlashCommand` | same |
| Bank | tabs only: `Enum.BagIndex.CharacterBankTab_1`–`6` = bag IDs 6–11, `C_Bank` present | same |
| `WOW_PROJECT_ID` | 18 | 1 |

What this means for later slices:

- **Bag scanning (PRD #2):** scan bags 0–5 through `C_Container`, skipping containers with 0 slots.
- **Auto-open (PRD #4):** use `IsResting()` and `PLAYER_UPDATE_RESTING`, not zone names. Zone names change between an inn and its town.
- **Bag outlines (PRD #5):** walk every shown `ContainerFrameCombinedBags` and `ContainerFrameN` window and call `EnumerateValidItems`. The layout is a player setting (combined on the Forever character, separate on the Retail one), so both must work. Never look buttons up by global name.
- **Bank hint (PRD #6):** the bank is six character tabs at bag IDs 6–11 on both clients. There is no `BANK_CONTAINER`, no bank bag slots and no reagent bank. Record the tabs on `BANKFRAME_OPENED` and `PLAYERBANKSLOTS_CHANGED`. The warband bank is out of scope.
- **Quality ranks (PRD #7):** still needs a probe of a ranked reagent on Retail (and on Forever, if it has any).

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

- Character bank tabs only: `Enum.BagIndex.CharacterBankTab_1` is 6, and tabs 1–6 are bag IDs 6–11. `BANK_CONTAINER`, `NUM_BANKBAGSLOTS`, `REAGENTBANK_CONTAINER` and `Enum.BagIndex.Bank` are all `nil`.
- Unbought tabs report 0 slots. Tab 1 had 48 slots and tab 2 had 8.
- `C_Bank` exists. `BANKFRAME_OPENED`, `BANKFRAME_CLOSED` and `PLAYERBANKSLOTS_CHANGED` exist; `PLAYERBANKBAGSLOTS_CHANGED` and `PLAYERREAGENTBANKSLOTS_CHANGED` do not.
- Bank items use the same `GetContainerItemInfo` table as bags.

## Retail details

Only the differences from Forever; everything else matched.

- **client:** `WOW_PROJECT_ID` 1, build 12.1.7 (71423), interface 120107. The manifests and `RETAIL_INTERFACE` must say 120107, or Retail lists EDC as out of date.
- **bags:** the reagent bag (ID 5) had 0 slots because none was equipped. `GetItemCount` with the bank flag counted bank tabs (Snowball: 59 in bags, 99 with bank).
- **rest:** `IsResting()` true in Orgrimmar (Valley of Strength) and false in Durotar.
- **bagframes:** the combined window was off, so each bag had its own window, `ContainerFrame1`–`5` with IDs 0–4. Buttons work the same way as on Forever.
- **tooltip:** same as Forever: `GetTooltipData()` type 0, with `id` the item ID.
- **bank:** the same six tabs at bag IDs 6–11; tab 1 had 98 slots. The same events exist and are missing as on Forever.

## Errands (PRD #85)

Best guesses, not yet confirmed on either client. Each is found at runtime; when a call is missing, that place has no buttons and only the glow. `/edc probe errands` lists what the client has.

| Errand | Calls |
|---|---|
| Which window is open | `BANKFRAME_OPENED`/`CLOSED`, `MERCHANT_SHOW`/`CLOSED`, `MAIL_SHOW`/`CLOSED`, `AUCTION_HOUSE_SHOW`/`CLOSED`, or `PLAYER_INTERACTION_MANAGER_FRAME_SHOW`/`HIDE` with `Enum.PlayerInteractionType` |
| Moving stacks (Stash, Take, Sell) | `C_Container` first, else the globals: `GetContainerItemInfo`, `GetContainerNumSlots`, `UseContainerItem`, `SplitContainerItem`, `PickupContainerItem`; `GetCursorInfo`/`CursorHasItem`, `ClearCursor`; reagent bag and reagent bank never used as split targets |
| Buying | `GetMerchantNumItems`, `GetMerchantItemID`, `C_MerchantFrame.GetItemInfo` (else `GetMerchantItemInfo`), `GetMerchantItemMaxStack`, `BuyMerchantItem`, `GetMoney`; goods with an extended cost are skipped |
| Sell price | `C_Item.GetItemInfo` (else `GetItemInfo`), 11th return |
| Mailbox | `MailFrameTab_OnClick(nil, 2)` (Send Mail tab), `SendMailNameEditBox:SetText`, `GetSendMailItem`, `ClickSendMailItemButton`, `ATTACHMENTS_MAX_SEND` (else 12). EDC never sends. |

## Trade skills (PRD #104)

**Confirmed on Forever on 2026-12-25**, with Cooking open: `C_TradeSkillUI` is present with `GetAllRecipeIDs` (132 IDs), `GetRecipeInfo` and `GetRecipeSchematic` (the first ID was "Iron Oven", with 3 `reagentSlotSchematics`). Every legacy trade-skill global was nil (`GetNumTradeSkills`, `GetTradeSkillInfo`, `GetTradeSkillNumReagents`, `GetTradeSkillReagentInfo`, `GetTradeSkillReagentItemLink`, `GetTradeSkillNumMade`, `GetCraftNumReagents`). There is one reader, `C_TradeSkillUI`, for both clients, found at runtime rather than by client name. When it or one of its three schematic calls is missing, recipes are `unavailable` and nothing derives from them; nothing raises.

Calls the reader uses: `C_TradeSkillUI.GetAllRecipeIDs`, `GetRecipeInfo` (learned flag), `GetRecipeSchematic` (output item, min/max quantity, reagent slots with item IDs and quantities, basic vs optional or finishing type), `GetBaseProfessionInfo` or `GetChildProfessionInfo` for the profession key, and `IsTradeSkillLinked` / `IsTradeSkillGuild` to skip other players' lists.

Events: `TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`, `TRADE_SKILL_DATA_SOURCE_CHANGED`, `TRADE_SKILL_CLOSE`, `NEW_RECIPE_LEARNED`, `SKILL_LINES_CHANGED`. Not yet checked as valid on either client; `/edc probe tradeskill` lists them.

Still to confirm (issue #106, run `/edc probe tradeskill` with a profession open): that `GetAllRecipeIDs` includes unlearned recipes (so the reader filters on the learned flag), what `quantityMin` / `quantityMax` hold, how basic reagent slots are told apart from optional and finishing ones, and whether Forever reagents carry quality ranks (a slot with more than one item ID). Until then the reader keeps learned recipes only, uses `quantityMin` as the minimum yield, keeps basic slots only, and treats a slot with one item ID as unranked.

Probe findings on Forever (2026-12-25, issue #106), which the reader follows (RecipeScanner, #110):

- `GetAllRecipeIDs` returns only the profession loaded right now (132 IDs with Cooking last loaded, 594 with Leatherworking open). EDC scans only while the player's own profession window is open and files the scan under that profession's ID (`GetBaseProfessionInfo().professionID`, 165 for Leatherworking); with no window open the ID is 0. One scan never covers other professions.
- Only recipes with `GetRecipeInfo(id).learned` are kept (39 of 594 on Leatherworking).
- The yield is `quantityMin`.
- Basic reagent slots are `reagentType` 1; only those are kept.
- Forever reagent slots held a single item ID each (no quality ranks seen). Retail is still to be probed.

## Adding items by drag or by typing (PRD #2)

Typed items: an ID is checked with `C_Item.GetItemInfoInstant(id)`, which answers from the client's item table (nil means no such item); a client without it accepts any ID. A name resolves through `GetItemInfoInstant(name)`, then the link from `GetItemInfo(name)`; both only know items the client has loaded, so names are best effort. Not yet confirmed on Forever.

The base-list editor adds items by drag only; shift-click is taken by the game in the bags (stack split). Dropped items come from `GetCursorInfo()` (`"item", itemID, link`) and are released with `ClearCursor()`, which puts the item back where it came from. Confirmed working in game on PR #45.
