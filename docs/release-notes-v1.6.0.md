# EDC v1.6.0

One package for WoW Forever and WoW Retail.

## Stored items with no disposition

- **Stash stops at the storage amount.** If an item has a storage amount and no disposition, Stash fills the bank only up to that amount, and the Stash button's count matches.
- **The rest is flagged, not guessed.** Surplus beyond the storage amount stays in your bags. The Kit check lists it under Leave behind in a **No disposition** group with a warning icon: "The bank already has its storage amount. Choose what happens to the rest." Set Disposition in the row menu resolves it.
- **Explicit Bank banks everything.** If you set Bank yourself on a stored item, all surplus goes to the bank and the storage amount works as a minimum. Bank stock above it is not overage: no red stacks and no Take errand for it.
- Items with no storage amount and no disposition still go to the bank, as before.

## Craft into a recipe

- Set Disposition, then Craft, now opens a submenu. **Craft into...** lists the recipes this character knows that use the item as a basic reagent. **No recipe** keeps the old label-only behaviour.
- The recipe is saved per character, like the Mail recipient. To craft on an alt, mail the surplus to it and set the recipe there.
- **The count rounds up, borrowing from your bank storage.** Craft N = surplus divided by the reagents per craft, rounded up. The shortfall comes from the bank's storage amount, never from what you must carry. Example: 12 surplus, 5 per craft, 40 stored makes 3 crafts and borrows 3, leaving the bank at 37 of 40.
- The Take errand withdraws the borrowed amount, and Stash leaves surplus set aside for a craft alone.
- The Leave behind row reads "Craft N x <output>", and the Craft button appears for it when the profession window is open. If another reagent is short, the button is capped by what you can craft.
- **No partial crafts.** If the bank can't cover the borrow, or the item has no storage amount to borrow from, nothing is crafted. The surplus stays in your bags in red with the alert "Storage is covered, not enough to craft". An item with no storage amount still crafts when its surplus is an exact multiple of the reagents per craft.
- Chains work through each item's own disposition, for example Medium Leather set to Craft into Heavy Leather.
- After crafting, a bank below its storage amount is an ordinary storage shortfall. With a Vendor source, the next merchant visit may offer to buy it.

## Recipe tools and places

- EDC now reads each recipe's requirements. **Tools** are items you carry (such as Flint and Tinder); **places** are things like an Anvil, Forge or Cooking Fire.
- When a planned craft needs a tool that is in your bank but not your bags, the Take errand withdraws one: "Take Flint and Tinder (for Basic Campfire Kit)".
- While a planned craft needs a tool, it is held like a need of 1 and is not stashed or sent away, even if a list limits it. Afterwards its normal rules apply again.
- If the tool is in neither bags nor bank, the craft row shows "Needs <tool>". It is not added as something to buy.
- Places show only as a hint, "Needs: <place>". They are never a need, errand or shortfall.
- `/edc probe tradeskill` dumps the requirements for a few recipes.

## Kit tab and Storage tab

- **For Storage** on the Kit tab lists only what you can do in town: Vendor or AH shortfalls, Craft shortfalls with a known recipe, storage stock in the mail, and bank overage to take out. Gather, no-source, From and Craft-on shortfalls no longer appear there (requests already cover From and Craft-on), so the Kit tab can read all set while storage fills up.
- **New Storage tab** beside Kit and Supply. It lists every stored item with its storage amount, the bank count as last seen, its state (short in yellow, full, or over in red) and its source. If the bank has never been seen, it asks you to open it.
- A short stored item with no source shows a warning icon: "No source set. Choose where this comes from."
- Right-click offers Set storage amount and the source and disposition menus. Full editing stays in Manage Storage.

## Field Manual

- **New Field Manual page** in the side panel, directly above Settings. It is a short in-game guide to the add-on: opening EDC, the Kit check, the editors, Mission profiles, Manage Storage, My lists and the Library, and a quick reference of commands and common problems. A jump list at the top goes to each section.

## Behind the scenes

- The release and test workflows now use actions that run on Node 24 (checkout v5, upload-artifact v6).

## For testers

- The chosen recipe is saved per character; existing dispositions are migrated and keep working.
- In-game check on Forever and Retail: run `/edc probe tradeskill` and paste the output into #106. Craft into and the tool requirements depend on what it reports.
