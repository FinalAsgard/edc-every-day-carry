# EDC – Everyday Carry: Design

The design agreed for EDC, a World of Warcraft add-on that tells you what to carry before you leave town. The PRD issues on GitHub are built from this document; when they disagree, the most recent decision wins and this file is updated to match.

## Visual design

The design canvas (gunmetal + oxide red, Barlow Condensed headings over Inter): https://claude.ai/artifact/B2s2vL8XN2jqUHhAX65pqg

## Window titles

Every view's title starts with the short name: **EDC – Kit check** (compact view), **EDC – Loadouts** (editor and library), **EDC – Settings**.

## Clients

- **WoW Forever** (the primary client): interface `16000, 16001`, manifest suffix `_Camelot`.
- **WoW Retail**: manifest suffix `_Mainline`.
- No Classic flavors.
- Forever and Retail are separate installs with separate SavedVariables, so all data (the list library included) is per client automatically.

## Build and release

These copy the conventions of `asgards-guild-fellowship` (`FinalAsgard/asgards-guild-fellowship`), which is a read-only reference.

| Thing | Value |
|---|---|
| Title | EDC – Everyday Carry |
| Folder and package | `EveryDayCarry` |
| Manifests | `EveryDayCarry_Camelot.toc`, `EveryDayCarry_Mainline.toc`, plus `EveryDayCarryDev_Camelot.toc` and `EveryDayCarryDev_Mainline.toc` |
| Client detection | `## X-Client: Forever` or `## X-Client: Retail` in each manifest, as in AGF's `Adapters/ClientProfile.lua` |
| SavedVariables | `EveryDayCarryDB` (account-wide; per-character state is keyed by character inside it) |
| Slash commands | `/edc`, plus `/everydaycarry` as a fallback |
| Libraries | LibStub, CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0, pinned in `.pkgmeta` |
| Code layout | `Core/` holds pure logic that is testable under plain Lua 5.1. `Adapters/` hold everything that touches the WoW API |
| Tests | `lua5.1 tests/run.lua`, with the CI check named `Lua 5.1` |
| Release | Publishing a GitHub release packages the add-on with the BigWigs packager and uploads it to CurseForge. Supported interfaces come from the `FOREVER_INTERFACE` and `RETAIL_INTERFACE` repository variables, the project from `CURSEFORGE_PROJECT_ID`, and the key from the `CF_API_KEY` secret |

## Lists

- **Base kit**: two lists, always active, shown as two tabs on the Base loadout page behind a segmented switch (**Universal** | **\<Character name\>**). The chosen tab is filled dark red so it stands out. Each tab is the full list editor.
  - **Universal**: one list for the whole account, shared by every character. Editing it on one character changes it for all. It is stored apart from the library, so it never shows in the library browser or My lists and can't be linked, unlinked or deleted. It can be cleared.
  - **\<Character\>** (the character list): each character has exactly one. It belongs to that character only and is not in the library. It can be cleared but not unlinked or deleted. Saved data from before the split moves each character's old base list here unchanged, and Universal starts empty.
- **Modifier lists**: these live in an **account-wide library** and are **linked** to characters, not copied. Editing a list changes it for every character that links it.
- The library browser offers **Use list** (link the shared list) and **Make a copy** (a new list for this character only, starting from the same items; it opens in the editor), each with a one-line tooltip. Clicking a row (not its buttons) opens the list **read-only**: ‹ back, its name, category, item count, users and "Read only", Use list (or ✓ Using) and Make a copy, then every row with its icon, name and rule ("Carry 5", "Carry 5 · extras ok", "At most 3", "Never"), Carry rows first. Nothing there can be edited. The Library button in the side panel goes back to browsing. Editing a list that other characters use shows a gold "Shared with …" line under its name, and My lists marks it "shared".
- **Categories**: player-managed and account-wide. Defaults: **Role**, **Dungeon**, **Raid**, **Professions**, **Other**, plus **Junk** from the starter kit. Added, renamed and deleted in Settings. A list's category is chosen when it's created ("New list" asks for name and category, with "+ New category") and can be changed later. Deleting a category moves its lists to **Uncategorized**, shown last.
- **Subcategories**: one level deep under a category (Professions › Blacksmithing). A list sits either directly in a category or in one of its subcategories. They're added (with + on a category), renamed and deleted in Settings › List categories, and names only need to be unique within their category. Deleting a subcategory moves its lists up to its category. Deleting a category moves its own and its subcategories' lists to Uncategorized and removes its subcategories. Change category shows the tree ("Professions › Blacksmithing"). The New list dialog picks the category from a drop-down showing the picked one's name ("Professions › Blacksmithing" for a subcategory). Its menu lists the top-level categories, each with a check when picked; a chevron on a category with subcategories reveals them a step in, without closing the menu (the picked subcategory's category starts open). "+ New category" is the last row. The library browser has a tab per top-level category only: a category's tab lists its subcategories first, each a collapsible group (closed to start, with its list count), then, after a gap and a "Lists in <category>" label, the lists directly in the category. My lists and the Lists dropdown show a subcategory's heading a step in, under its category's. In the Lists dropdown each list also sits a step in under its heading, so a subcategory's lists are two steps in.
- The expanded view's side panel: **Base loadout**, **Mission profiles**, **My lists**, **Library**, then **Settings** and the add-on version at the bottom. **My lists** manages lists only: this character's lists grouped by category, "New list" and "Add existing", with no on/off switches. A list's right-click menu offers Rename, Change category and Unlink. The library browser can be filtered by category.
  - A **?** icon beside the Base loadout, Mission profiles, My lists and Library headings explains that page only, in a tooltip on hover, with a blank line between points. Base loadout: always carried whichever profile is picked; Universal is shared by every character, the named tab is this character only. This replaces its old "<name> only · always on" subtitle. Library: what the page holds, Use list, Make a copy, Used by, and the trash can. This replaces the old intro text beside the heading.
  - My lists' bottom hint reads "Click a list to edit its items. Right-click for more list options."
  - The Library's button tooltips: Use list, "Add this list to My lists. Updates are shared with all characters using this list."; Make a copy, "Create your own copy of this list that is not shared with your other characters."
- **Mission profiles**: each character has named profiles (Questing, Crafting, Healing Dungeon, …). Each is a saved set of the character's linked lists, and the profile picked on the Kit check decides which modifier lists are active. Profiles belong to one character.
  - **Custom** is always there and can't be renamed or deleted. It's the profile for picking lists one by one from the Kit check's Lists dropdown. Deleting the picked profile picks Custom.
  - The **Mission profiles** page lists the profiles on the left, with "New profile" and a pencil (rename) and bin (delete, after asking) on each. **Custom isn't listed there**: to the player it isn't a profile but the Kit check's "pick lists by hand" choice, set from its Lists dropdown. With no profiles yet, the page asks for a first one. A check marks the one picked on the Kit check. Clicking a profile shows its plan on the right: every linked list under its category heading, each with a checkbox. Unchecked lists are grayed out.
  - **Group checkboxes**: each category and subcategory heading in the Mission profiles planner has a checkbox (the Kit check's Custom Lists dropdown keeps plain headings, to stay uncluttered) that turns every list under it on or off (a category's covers its subcategories' lists too). It shows a mixed mark when only some are on; clicking a mixed heading turns them all on. Single lists can still be toggled afterwards, and the heading follows. Setting a profile up here doesn't pick it.
  - Saved data from before profiles gets **Custom**, picked, holding exactly the lists that were switched on, so nothing changes. The starter kit then adds Questing and Crafting to try (see below).
- A new list starts **unchecked in every profile**, linked to the character that made it, and opens in the editor so it can be filled in. A newly linked list starts unchecked too.
- **Unlink** removes a list from this character only, and from every one of its profiles. It's the default action in the editor.
- **Ignore on this character**: on any of its lists (Universal, its own list or a linked list), one character can ignore one item. It's in the right-click menu of the list editor's rows and of the Kit check's rows. The ignore covers that character and that list only: a shared list stays the same for everyone else, and an item that's also on another active list still counts from that one.
  - An ignored item isn't short, missing or over, and gets no bag outline or corner marker.
  - An ignore set while the item **isn't carried** ends by itself once the item is picked up (checked after every bag scan). One set while it **is carried** stays until it's removed.
  - In the list's editor, ignored rows show dimmed with an "ignored" tag, and their right-click menu offers "Stop ignoring".
  - Ignores for a list that's deleted are dropped.
- **Delete** lives in the library browser (the trash can) and in the list editor's ⋯ menu (Delete list…). Both work the same way, in up to two steps. If this character uses the list, "Delete <list>?" first takes it off this character. If other characters use it, "Delete this from <their names>?" follows, and "Yes, delete from all characters" removes it everywhere; Cancel leaves it with them. A list this character doesn't use asks only the second question, and one no other character uses is deleted after the first. In the editor, closing the window during the second question counts as Cancel.
- **Rename** and **Change category** apply everywhere. Both are on a list's right-click menu in My lists and on the list editor's ⋯ menu, which also offers **Make a copy…**: a name box starting "<name> (copy)", then a copy for this character only that opens in the editor. The editor has no category pencil.
- Lists no character uses are **kept** and marked "not used".
- **Starter kit**: EDC ships starter content per client (Forever and Retail have separate data files), so a new character opens a working kit. It's set up once per account and once per character, and never duplicated.
  - **Universal defaults**: a few things to bring (Hearthstone and other basics) and things to leave behind (Never rows), added to the Universal list.
  - **A brand-new character** also gets a starter character list (low-level food, drink, bandages and potions), the **Questing**, **Crafting** and **Custom** profiles, and starts on Questing.
  - **Junk** category: starter Junk lists (Cloth, Raw Food) of Never rows, linked to every character. Questing checks them, so loot clutter shows up as Leave behind. A list that carries a Junk item (Cooking carrying raw meat) beats Junk's Never.
  - **Sample profession lists**, each profession in its own subcategory of Professions even with one list (Professions › Fishing, › Mining, › Herbalism, › Leatherworking, › Skinning, and › Blacksmithing with Blacksmith Daily Carry and Forge Work), wait in the Library, linked to no one, for Use list or Make a copy. Daily Carry marks the hammer Never; Forge Work carries it and wins when both are on. Crafting starts with nothing checked.
  - **Starting ignores**: the kit's Carry rows on the lists it gives a character (Universal, the starter character list apart from food and drink, Junk) start ignored on that character, and each clears itself the first time the item is in the bags. Library-only lists get no automatic ignores.
  - **A character from before the starter kit** keeps its own list and stays on Custom with its lists unchanged. It gets the Universal defaults (starting ignored), the Junk lists and the example profiles to try, plus a one-time note about Universal.
- **Forget character** in the browser removes a character that was deleted in-game from all "used by" lists.

## Items

- A row tracks **one exact item** (by item ID), with no alternates.
- You add an item by **dragging** it onto the list, or by typing its **item ID** into the add box and pressing Enter. An exact item name works too once the game has loaded that item. A true search by partial name isn't possible: the game can't look up items it hasn't loaded. Shift-click isn't used: in the bags it already splits stacks.
- Dropping an item **onto an existing row asks** first: a small popup anchored to the row reads "Dropped *X* on *Y*", with **Add as new row** (accent, the default for Enter) and **Replace** (neutral). Escape or clicking away cancels and changes nothing.
  - **Add** appends the item as a new row, as a drop on the add box or empty space does.
  - **Replace** puts the item in that row, keeping its mode, count, flags and position. A short "Replaced X → Y · Undo" notice appears.
  - Dropping an item that's **already on the list** opens no popup: its row flashes, with a short "Already on this list" note.
- A new row starts at **count 1**. Counts are **item counts**, not stacks. Type a count, or roll the mouse wheel over the box to step it by one (down stops at 1 on Carry rows and at 0, Never, on Limit rows).
- Each row is in one of two **modes**. A button left of the bin moves it to the other section: a circle with a slash (Move to Limit) on Carry rows, a circle with a plus (Move to Carry) on Limit rows. The right-click menu has the same actions. A row moved to Limit starts at 0 (**Never**); one moved back to Carry from Never starts at 1.
  - **Carry**: bring exactly N. The item is short below N and over above N.
  - **Limit**: carry at most N. Anything from 0 to N is fine, and above N is over. A limit of 0 displays as **Never**.
- A one-line hint at the bottom of the editor reads "Drop an item on a row to replace it · right-click for more".
- The right-click menu on a row offers:
  - **Allow extras** (Carry rows only, off by default): there is no maximum, so the item is never flagged as over. The count displays as `N+`.
  - **Allow any rank** (Retail only, hidden on Forever): every crafting-quality rank of the item counts toward the row. This needs a spike first: likely matching by item name among items that have a crafting quality, checked against the current Retail quality system.
  - **Set Source Location ›** (Carry rows) and **Set Disposition ›** (every row): see Sources and dispositions.

## Sources and dispositions (PRD #85)

Each list row can say where the item comes from and what to do with any extra. They're part of the row, so a shared list shares them, and Make a copy copies them (the copy can then change them). Mission profiles only choose lists and hold neither.

- **Source** (Carry rows): **Vendor**, **AH**, **Gather**, **Craft** on a named character, or none. On that character the row reads "Craft". On every other character it reads "Crafted on <name>". Characters are stored by character key and shown by name.
- **Disposition** (every row; `action` in saved data): how its extras are disposed of: **Bank**, **Mail to <character>**, **Vendor**, **AH**, **Craft**, **Destroy**. No disposition means Bank, and Bank can also be picked outright. "Mail to <character>" acts as Bank on that character. Destroy is a label only: EDC never deletes items.
- **Which row decides**: the source comes from the list that set the minimum, and the disposition from the list that set the maximum, with the usual tie order (Universal, the character list, then the modifiers).
- **Own bank first**: when this character's bank covers the shortfall, Still need shows "(38 in bank ✓)", whatever the source.
- **Crafted on another character**: Still need shows "Thrall · 2 in bank, 10 on hand", from Thrall's last bank and bag snapshots. Bags are shown apart from the bank and never counted as available. A character EDC hasn't seen since this feature counts zero.
- **Forgotten characters**: a row naming one keeps the name, dimmed "(forgotten)", and acts as no source or Bank until another is picked.
- The **pickers** ("Craft on ›", "Mail to ›") list every character EDC has seen on this client, alphabetically, the current one first as "Craft (me)" or "Bank (me)".
- **In the editor**, a row shows a dim tag after its name only when something beyond the defaults is set: "Source: Craft on Thrall", "Source: Craft" (on this character), "Source: Vendor", "Disposition: Mail to Shaman", "Disposition: Sell", joined by " · ". A long tag is cut off before the name's room. The read-only Library view shows the same tags.

## Errands at the bank, merchant and mailbox (PRD #85)

- While the **bank**, a **merchant** or the **mailbox** is open, the Kit check shows errand buttons at the top, their text naming the job. Two jobs get two buttons.
  - **Bank**: "Stash 6" deposits every extra whose action is Bank; "Take 12" withdraws shortfalls from this character's bank, splitting stacks for exact counts.
  - **Merchant**: "Sell 4" sells Vendor-action extras (no confirmation, as buyback can undo it; items worth nothing are skipped). "Buy 8 · 2g 40s" buys Vendor-sourced shortfalls this merchant sells, less what's in this character's bank. Bundles are rounded up. If money runs short it buys what fits from the top. Rows set to Craft are never bought.
  - **Mailbox**: "Attach for Thrall" fills the send form with Mail-disposition extras for that character, up to 12 per letter. The player presses Send. On Forever the letter is addressed to the full "First Last" name, saved when that character logs in (until then, the first name).
- **Character names**: buttons, tags and labels use the first name, or the full name when two saved characters share a first name.
  - **Auction House**: no automation, only the glow.
- Moves go one stack at a time, waiting for the server, with progress on the button ("Stashing… 3 / 6"). A run stops cleanly when combat starts, the window closes, the cursor holds something or the bags change, and the next click finishes it. A full bank or full bags does what fits: "Bank full · 2 left".
- **Opening by itself**: opening one of those windows with a job there opens the Kit check if it's folded, the launcher button is on and "Open when something's short" is on. It skips the 10-minute quiet period and never opens in combat. With no job there, nothing opens.
- The setting **"Errands at the bank, merchant and mailbox"** (on) turns the one-click buttons off. The glow stays either way.
- **Glow**: while a window is open, the red outlines of the extras it handles pulse (Bank-action at the bank, Vendor at a merchant, Mail at the mailbox, AH at the Auction House), at the launcher's pace (about 2.4 s). At the bank, the stacks being taken pulse inside the default bank frame. Craft and Destroy extras never pulse.
- Forever: each errand is a best guess with a glow-only fallback; `/edc probe errands` lists the container, merchant and mail APIs found.

## Supply (PRD #85)

- On a character that is the "Craft" source for something another character needs, the Kit check header shows a **Kit | Supply** switch, styled like the Base loadout's, with a gray count badge on Supply. Other characters see the Kit check unchanged.
- An alt's **need** for an item is their shortfall, from their last saved lists, profile, ignores and bags, minus their own bank. A character not seen since this feature counts zero.
- **Spare** = this character's bank plus bags, minus their own kit's need for the item. **Craft** = the alts' total need minus spare.
- A Supply row reads "Root Tea: alts need 15 · you have 12 (8 bank, 4 bags) · Craft 8", then "→ Druid 9 · Paladin 6", each alt's age dimmed when it's over a day old.
- Alt needs never make the launcher glow or open the Kit check, except at the mailbox: there, with something to attach, the Kit check opens on Supply with one "Attach for <alt>" button per alt.
- Mail in transit isn't tracked. An alt's need updates once they've taken the items and EDC has recorded their bags (on a bag change or logout); it clears when what they hold covers it.

## Combining the active lists

For each item, across the Universal list, the character list and every list the picked Mission Profile checks (in that order), leaving out the items this character ignores on each list:

- **Minimum needed** = the highest Carry count. Limits never create a need.
- **Maximum allowed** = the highest of all counts, Carry and Limit together. If any active Carry entry allows extras, there is no maximum.
- So a modifier can only add needs or loosen limits, never tighten them.
- The list that decided a bound is named in the bag tooltip line: "Universal", the character's name, or a modifier's name. On a tie the earlier list decides: Universal, then the character list, then the modifiers.

## What counts as carried

- Only the **bags, the reagent bag and what the character is wearing** count, so a fishing pole in hand still counts as carried. Worn items are equipment slots 1-19, plus Retail's profession tool and gear slots, one each. The ammo slot isn't read, because that ammo is already counted in the bags. Changing equipment rescans. With a worn item and a spare in the bags, the worn one is kept and the spare is the extra. The bank never counts toward a target.
- **Bank hint**: EDC remembers this character's bank contents from the last time the bank was open and shows them as a hint, such as "(38 in bank)". Warband bank is out of scope.
- **Every character's bags and bank** are remembered (bags on change and on logout, the bank on each visit) for Sources and Supply. They never count toward another character's target.

## Item states

| State | Condition |
|---|---|
| On target | minimum ≤ carried ≤ maximum |
| Short | 0 < carried < minimum (Carry only) |
| Missing | carried = 0 and minimum > 0 (Kit check only; nothing to outline) |
| Over | carried > maximum |

## Launcher button

- A **round button** with the crosshair icon (gunmetal fill, accent crosshair), the same size and look as the Kit check's header icon.
- It **appears on entering any rested area** (`IsResting()` and `PLAYER_UPDATE_RESTING`), including logging in there, and leaves when you leave rest. There is no list of cities. **Resting in a sleeping bag doesn't count**: out in the wild there's nowhere to restock, so the button stays hidden and the Kit check doesn't open by itself. EDC spots it by the bag's own "Resting" buff (Forever spell 1331671; an inn doesn't give it), checked on `UNIT_AURA` for the player. `/edc probe auras` lists the buffs, and `/edc probe rest` shows "camping".
- **Clicking it opens the Kit check from the button.** The window is anchored so that its round header icon sits exactly where the button was, and it grows out from there. Clicking the header icon, ✕ or Escape steps down: from an expanded page (the editor or Settings) it returns to the Kit check, and from the Kit check it folds the window back into the button. ✕ and "Moving out" close the window and put the button away until the next rested area.
- Outside rested areas, the window can still be opened with `/edc`, `/everydaycarry` or the minimap button. Folding it there just closes it.
- It can be dragged; the window follows it. The position is saved, and "Lock button and window" pins both.
- **Layering**: the window is a normal panel (MEDIUM strata, toplevel). The bank, bags and other game windows can cover it, and clicking it or opening it brings it to the front. The button and the moving-out quote card sit one step up (HIGH), so the window still grows from underneath the button. Menus, confirms and dialogs sit above all of them.
- **Red glow**: while something is short or over a limit and the window is folded, the button pulses red slowly (about 2.4 s a cycle). Its tooltip says "EDC – Kit check · Questing" (the picked profile) and "4 short · 2 to leave behind". When nothing is wrong there is no glow.

## Kit check (compact view)

- **Opening by itself**: on entering a rested area, if something is short or over a limit and **"Open when something's short"** is on, the window opens from the button. When it is off, the button glows instead. When nothing is wrong, only the button appears; clicking it shows "Squared away".
- It never opens by itself in combat; it waits until combat ends.
- **Suppression**: after it opens by itself or is dismissed, it won't open by itself again for 10 minutes, or until the player has been out of rested areas for more than 2 minutes, whichever comes first. The button still appears and glows. Clicking the button and the commands always open it.
- **Contents**:
  - The header: the **profile picker** front and center, labeled "Mission:" and the picked Mission Profile's name. Its dropdown lists the character's profiles with Custom always last, and no checkboxes, since only one is picked: the picked one is filled, and clicking a name picks it and closes the dropdown; picking one switches its lists in at once, and the rows, bag outlines, corner markers and button glow follow.
  - Only while **Custom** is picked, a **Lists** dropdown with a count badge (gray at 0, gold at 1+) sits beside the picker. It lists this character's lists under category headings, with checkboxes that edit Custom, and ends with "New list…".
  - **Still need**: missing and short Carry items, as `have / need`, with the bank hint.
  - **Leave behind**: every item over its maximum, with how many to leave: "Peacebloom 12 (limit 0)", "Conjured Water 8 (carry 20)". Carry rows with Allow extras have no maximum, so they never appear here.
  - Right-clicking a Still need or Leave behind row offers "Ignore on this character", on the list that decided it, plus "Set Source Location ›" (Still need) or "Set Disposition ›" (Leave behind). Changes apply at once and, on a shared list, for every character using it.
  - Both sections group their rows under small place headings ("Vendor · 3"). Still need goes by where to get it: Bank (this character's bank covers it), Vendor, AH, Craft, "Crafted on <name>", Gather, No source. Leave behind goes by disposition: Bank, "Mail to <name>", Sell, AH, Craft, Destroy.
  - Still need rows show their source and Leave behind rows their disposition, quietly, at the right, unless the heading above already says it (a crafter's stock still shows).
  - A character from before the starter kit sees a one-time note under the items introducing the Universal list, with × to dismiss it for good.
  - **Ignoring N items**: a dim line under the items (or under Squared away), shown only while something is ignored on a list that counts right now (Universal, the character's own list, and the picked profile's lists). Ignores on lists the profile leaves off are kept but not counted. Clicking it shows or hides the ignored items, each with its list's name and an × that stops ignoring it.
- **"Don't auto-open here"** offers both "Exclude *subzone*" and "Exclude all of *zone*". In an excluded place the window doesn't open by itself and the button doesn't glow; the button still appears. Exclusions are account-wide and can be removed in settings.
- `/edc`, `/everydaycarry` and the minimap button open the window at any time, always on the Kit check. `/edc settings` opens it on Settings.

```
┌ (⌖) EDC – Kit check ─────────── ✕ ┐
│ Base ● Healer ● Molten Core ○  ✎  │
├───────────────────────────────────┤
│ STILL NEED                        │
│ [icon] Conjured Water   12 / 20   │  (38 in bank)
│ [icon] Major Healing Pot 0 / 5    │
│ LEAVE BEHIND                      │
│ [icon] Peacebloom   12 (limit 0)  │
├───────────────────────────────────┤
│ ⊘ Don't auto-open here            │
└───────────────────────────────────┘
```

## Moving out: a quote, then gone

- Clicking **Moving out** shrinks the Kit check into a small card where the launcher button sits. The card shows one quote and its attribution from the quote list, with a thin line counting down along its bottom edge.
- It fades after about 4 s plus 0.05 s per character, at most 12 s, then fades out over 1 s. The button goes away with it.
- Hovering holds it; clicking dismisses it. Combat starting dismisses it at once.
- Only Moving out shows a quote. ✕ and folding back into the button don't.
- Quotes are picked at random with no repeat until every quote has been shown (a shuffled order, account-wide).
- The quotes ship with the addon as a data file built from `docs/quotes.md` (PRD #33). Adding your own quotes in game is a later candidate.
- Setting: "Quote when moving out" (default on), **per character**. The shuffled order stays account-wide.

## Editor (expanded view)

There is **one window with two views**. ✎ expands the Kit check in place into the editor: the lists sit on the left, and the selected list's **Carry** and **Limit** sections on the right. A row shows the icon, the name, a count box, the mode toggle, flag tags ("N+", "any rank") and a remove button.

## Bag outlines (default Blizzard bags only in v1)

- **Gold**: the item is on target. It also marks the stacks that are kept when the item is over.
- **Blue**: short. Every stack of the item is blue. (Not amber: it was too close to gold.)
- **Red**: over. Only the **excess** stacks are red. Going from the largest stack down, a stack is kept (gold) if it still fits under the maximum, and is red otherwise, including a partial stack that holds the excess. A limit of 5 with stacks of 15 and 5 keeps the 5 and marks the 15 red.
- Small **corner markers** back up the colors: "−" for short and "+" for over.
- The tooltip on a tracked item shows a line such as `EDC: 80 / 20 · 60 over (Base)`, naming the deciding list. With extras allowed, the line ends `· extras allowed`.
- Covers the bags and the reagent bag. Baganator support is a later candidate.

## Settings (account-wide)

| Setting | Default |
|---|---|
| Button in rested areas | On |
| Open when something's short (off: the button glows instead) | On |
| Excluded locations (a list, each removable) | Empty |
| Bag outlines | On |
| −/+ corner markers | On |
| Sound when it opens by itself | Off |
| Errands at the bank, merchant and mailbox (one-click buttons) | On |
| Quote when moving out (per character; the only per-character setting) | On |
| Minimap button | Shown |
| Button and window: position remembered (they move together), scale set by dragging the window's bottom-right corner, lock (also stops resizing) | Unlocked, 100% |

Settings live only in the EDC window (Settings in the side panel, or ⚙ in the compact view). WoW's AddOns options panel holds just a button that opens them. Settings also hold the **List categories** card.

## In-game verification (never blocking)

Each slice ships a best guess with a runtime fallback and a `/edc probe <topic>` command. The owner runs the probes while testing and pastes the output into #9 (Forever API) and #29 (Retail ranks).

1. **Forever API surface** on interface 16001: `IsResting` and `PLAYER_UPDATE_RESTING`, the bag and reagent-bag APIs (`C_Container` or the legacy functions), the default bag item buttons, the bank events, and the tooltip hooks.
2. **Character identity on Forever**: there are no realms and names are "First Last", but `UnitName` gives only the first name. The key is the full name, read as `UnitFullName`'s first name plus surname (best guess; `/edc probe client` shows both). Without a surname it falls back to the first name. A save from before this, keyed by first name, moves to the full-name key the first time that character logs in, and list rows naming it as crafter or mail recipient follow. Two characters who shared a first-name record before this can't be told apart: the first to log in keeps it, and the other starts fresh.
3. **Retail "Allow any rank"**: how ranked items are identified on the current Retail client.
