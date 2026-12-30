# EDC – Everyday Carry

A World of Warcraft add-on for **WoW Forever** and **WoW Retail** that makes sure you leave town with what you always want to carry: your food, your drink, your potions, and whatever today's dungeon or raid calls for.

- Keep a **Base loadout**: a **Universal** list every character carries, plus each character's own list.
- Save **Mission profiles** per character (Questing, Crafting, Healing Dungeon, …): each is a set of lists from your account-wide library, and picking one on the Kit check switches its lists in.
- A **starter kit** gets a new character going: Universal basics, starter food and bandages, Junk lists for loot clutter, and sample profession lists in the Library.
- When you enter a city or an inn, a small window shows what you're still short of and what you should leave behind.
- Items you track get an outline in your bags: **blue** when on target, **gold** when short, **red** for the extra stacks to bank or sell.

See [docs/design.md](docs/design.md) for the full design.

## Using it

| Command | What it does |
|---|---|
| `/edc` | Opens or closes the EDC window. `/everydaycarry` works too, in case another add-on has taken `/edc`. |
| `/edc settings` | Opens the window on its Settings page. |
| `/edc help` | Lists the commands and shows the version. |
| `/edc probe` | For testing: read-only reports on what the game client offers (`/edc probe client`, `bags`, `bank`, `rest`, `auras`, `errands`, …). Not listed in help. |
| `/edcdev resetkit` | Dev build only: shows what the starter kit set up; `/edcdev resetkit confirm` deletes the starter lists and profiles and sets the kit up again on this character. |

The minimap button opens and closes the window (left-click) or opens Settings (right-click). Every setting lives on the window's Settings page; the game's AddOns options only hold a button that opens it.

In the window, ✎ switches between the compact Kit check and the expanded editor. Drag the window by its header or its round crosshair icon; it reopens in the same place. Drag the bottom-right corner to make it bigger or smaller. ✕, Escape and the crosshair icon step down: the editor, the Field Manual or Settings goes back to the Kit check, and the Kit check closes.

The **Field Manual** page, directly above Settings in the side panel, is an in-game guide to EDC: the Kit check, the editors, Mission profiles, Manage Storage, My lists and the Library, and a quick reference of commands and common problems.

### The button in rested areas

In any rested area (a city or an inn; resting in a sleeping bag out in the wild doesn't count, since there's nowhere to restock) a round crosshair button appears, at login, after a reload or hearth, or when you walk in. Click it and the Kit check grows out of it, its round icon right where the button was; click that icon to fold the window back into the button. Outside rested areas the icon just closes the window. ✕ (and Escape) on the Kit check close the window; in a rested area the button is always there, except in places you've excluded. Right-click the button to hide it until your next rested area, or until you open the window with `/edc` or the minimap button.

- While anything is short or over a limit, the folded button pulses red. Hover it for "N short · M to leave behind", or "Squared away".
- Drag the button or the window: they share one spot, and **Lock button and window** in Settings pins both.
- Turn it off with **Button in rested areas** in Settings; `/edc` and the minimap button still work.
- **Opening by itself**: entering a rested area while something is short or over opens the Kit check out of the button a moment later (turn it off with **Open when something's short**; the button pulses instead). Never in combat (it opens when combat ends, if you're still resting and short) or in an instance. After it opens, or you open or close it yourself, it stays shut for 10 minutes, or until you've been away from rest for over 2 minutes. **Sound when it opens by itself** adds a soft sound.
- **Don't open here**: the Kit check's ⋯ menu excludes this subzone or the whole zone. There it never opens by itself and the button doesn't show (`/edc` and the minimap button still open the window). Settings lists the excluded places with remove buttons; they're shared by every character.
- **Moving out**: the Kit check's Moving out button shrinks the window into a small quote card where the button sits. The card shows a quote and who said it, fades after a few seconds (longer quotes stay longer), holds while hovered, and goes on a click or when combat starts. Quotes come in a shuffled order with no repeats until all have been shown, shared by every character. **Quote when moving out** (this character only) turns it off: Moving out then just closes the window. In a rested area the window folds into the button, which stays, and the quote sits beside it; elsewhere the window shrinks away and the quote takes the button's spot.
- **Bag outlines**: tracked stacks in the default bags get a blue outline when ready (on target, and the stacks to keep), gold when there's not enough, and red on the extra stacks to leave behind; the fullest stacks are kept. Outlines show only while the button or the window is on screen, so they're gone outside rested areas (unless you open the window). In the bank, stacks of anything you still need more of are outlined gold, so they're easy to grab. **Corner markers** add "+" on stacks you need more of, "−" on extra ones, and ">" on bank stacks to move over. Both can be turned off in Settings.
- **Tooltips**: tracked items show a line such as "EDC: 80 / 20 · 60 over (Base)", "EDC: 5 / 20 · 15 short (Healer)" or "EDC: Limit 5 (Raid)", on bag items, chat links and vendors.
- **Bank**: opening your bank records what's there. Still need rows then show "(8 in bank)", or "(30 in bank ✓)" when it covers what's missing; hovering the hint says when the bank was last seen. Tooltips add "· N in bank". The bank never counts as carried.
- `/edc probe rest` reports the rest state, zone, the button's state, the auto-open state and the last rest events seen.

### Your Base loadout

The **Base loadout** is what you always carry, whichever Mission profile is picked. Open it with ✎ (Base loadout). It has two tabs; the chosen one is filled red:

- **Universal**: one list shared by every character on your account. Edit it on any character and all of them get the change.
- **Your character's name**: this character's own list.

- **Add an item**: drag it from your bags onto the add box or the list, or type its item ID (or exact name, if the game has seen the item) in the add box and press Enter. A new row starts at a count of 1.
- **Set the count** in the row's box (0–9999), or roll the mouse wheel over it (down stops at 1 on Carry rows, 0 — Never — on Limit rows). Counts are items, not stacks.
- **Carry or Limit**: Carry means "bring exactly N"; Limit means "carry at most N", and a Limit of 0 reads **Never**. The button left of a row's trash can moves it across: a circle with a slash moves a Carry row to Limit (it starts at Never), a circle with a plus moves a Limit row back to Carry (from Never it starts at 1).
- **Right-click a row** for more:
  - **Allow extras** (Carry rows): no upper limit, shown as "N+".
  - **Move to Limit / Move to Carry**, as the button does.
  - **Ignore on this character** / **Stop ignoring** (see below).
  - **Remove**.
- **Replace an item**: drop a new item onto a row. It keeps the row's mode, count and settings.
- Remove, replace and **Clear base list** (the ⋯ button) can be undone for a few seconds.

### My lists and the Library

Some days need more than the Base loadout: a dungeon as a healer, a raid, an herb run. Lists cover those. They live in an account-wide library and are linked to characters, not copied, so editing a list changes it for every character that uses it. The **?** beside the My lists, Library, Mission profiles and Base loadout headings explains each page.

- **Make one** with **New list** on the My lists page, or **New list…** at the bottom of the Kit check's **Lists** dropdown. Give it a name and a category (Role, Dungeon, Raid, Professions or Other). It's linked to this character and opens in the editor.
- **Use a list from another character** with **Add existing** on My lists (or the **Library** page): it shows every list on your account with who uses each one ("Not used" if nobody does). There's a tab per category; a category's tab lists its subcategories first as collapsible groups, then, under "Lists in <category>", the lists directly in it. Each list offers two buttons:
  - **Use list**: add it to My lists, shared. It's the same list on every character that uses it, so an edit on one changes it for all of them. While editing a shared list, a gold line names the other characters, and My lists marks it "shared". **Make a copy instead** beside that line swaps the shared list for a copy of your own (same name, items and on/off); the other characters keep the original.
  - **Make a copy**: a list of your own on My lists, starting from the same items. Edits to the copy change only the copy.
  - **Click a list** to see what's on it, read-only, before you use or copy it.
- **Edit it** from **My lists**: click a list to open it in the same editor as the Base loadout, with the same rows, right-click menu and Undo. ‹ goes back.
- **Switch lists on and off** with a Mission profile (below).
- **Rename, move or copy the list you're editing** from the ⋯ menu beside its name: **Rename…**, **Change category…** and **Make a copy…** (asks for a name; the copy is yours only and opens in the editor).
- **Rename, move or stop using a list**: right-click it on My lists. Rename and Change category apply on every character using it; Stop using takes it off this character only, and the library keeps it ("Not used" if nobody has it).
- **Delete a list** from the ⋯ menu beside its name in the editor, or the trash can on its Library row. If you use it, the first question takes it off this character; if other characters use it, a second asks "Delete this from <their names>?", and **Yes, delete from all characters** removes it everywhere.
- **Categories** are shared by every character. Add, rename or delete them in the List categories card in Settings, or make one with **+ New category** at the bottom of the New list dialog's category drop-down (the chevron on a category shows its subcategories). **+** on a category adds a **subcategory** (one level deep, like Professions › Blacksmithing). Names must be unique (case doesn't matter). Deleting a category that holds lists asks first and moves them to Uncategorized, which shows last and only while it has lists.
- **Forget a character** you no longer play from the Characters card at the end of Settings. Its saved data and its place on every list go; its lists stay. The character you're playing can't be forgotten.
- **Ignore on this character**: right-click an item (in a list's editor or on the Kit check) to stop it counting on this character, for that list only; everyone else's copy of a shared list stays the same. The Kit check's "Ignoring N items" line lists them, with × to stop ignoring. An ignore set while the item isn't in your bags ends by itself the first time you pick it up.
- **How lists combine**: for each item, you need the highest Carry count of the Base loadout and every list that's on (not the sum), and may carry up to the highest count of any of them, Carry or Limit. If any of them allows extras, there's no limit. So a list can only add needs or loosen limits, never tighten them: "Limit Peacebloom 40" on an herb-run list lifts the Base loadout's "Never". Each Kit check row names the list that decided it.

### Mission profiles

A **Mission profile** is a saved set of your lists for one kind of trip. Each character has its own.

- **Pick one** from the **Mission:** dropdown at the top of the Kit check. Its checked lists count on top of your Base loadout, right away.
- **Edit them** on the Mission profiles page, which is a profile editor. A dropdown at the top picks the profile you're viewing, with **New profile...** at its end (rename and delete stay beside it). A new profile starts blank, and once it's named the **Lists** dropdown opens by itself so you can tick lists. It's the same dropdown the Kit check shows for Custom: lists by category with a checkbox each, and **New list...**, whose new list is ticked in the profile for you.
- **Two sections** show everything the profile asks for: **On Hand** (the Carry entries of every ticked list) and **Leave Behind** (the Limit entries). Entries are grouped under a heading per list, with the Universal and character lists first. A list with entries of both kinds shows in both sections; a list with none of a kind still shows its heading, empty, so you have somewhere to drop. Each item has the same controls as the My lists editor (count, Carry/Limit, allow extras, source, disposition, remove).
- **Drag from your bags** onto a list's heading or beside it to add the item: under On Hand it becomes a Carry entry, under Leave Behind a Limit entry. Duplicates are handled as in the My lists editor.
- **Shared lists**: a small line under a heading names the other characters that use the list and your other profiles that include it ("Shared with Alfred, Stormblessed · Also in Raid, Gathering"). Edits change the list for all of them, and removing an item removes it for everyone.
- On the Kit check, right-click a row and choose **Edit** to open the current profile here. On Custom it opens the item's list in My lists instead.
- **Custom** stays off this page. It's always last in the Kit check's dropdown: with it picked, a **Lists** chip appears, and you tick lists one by one.

### Manage Storage

The **Manage Storage** tab is a list, per character, of items to keep in that character's own bank, each with a "keep N" amount. Add items by typing or by dragging from your bags; each row shows the icon, name, keep amount, the bank count as last seen, and a remove button. Right-click a Kit check row and choose **Set storage amount** to open the tab with that item added, scrolled into view and its amount box focused.

- **Open your bank once** so EDC can count it. Until then there are no storage effects, and the Storage tab and Supply say "Open your bank once so EDC can count it."
- **Bank first.** Surplus (what Leave behind lists) first tops the bank up to the keep amount, using the bank as last seen; only the rest goes to the item's disposition. Keep 20, bank has 15, you carry 30 extra: stash 5, then mail, sell or whatever the other 25. The Kit check, the Stash, Attach and Sell buttons, the glow and promised mail all see the split. An item on your storage list but on no carry list is stashed up to the keep amount too, and its excess goes by disposition.
- **Supply holds it back.** The keep amount is reserved like your own need, so Supply never offers it to alts.
- **Bank colors.** With the bank open, a stored item's stacks are yellow while the bank holds fewer than the keep amount and red on the stacks over it (counted across all your bank tabs and bags). With the Bank disposition the overage simply stays in the bank. With any other disposition (Mail, Vendor, AH, Destroy...) EDC plans to take it out (a **Take**) and send it on.
- **Shortfalls are needs.** When the bank plus your spare bag stock is below the keep amount, the gap is a storage need, sourced like any other (Craft, Vendor, From, AH, Gather). Supply always lists them under **For my bank**, and the Supply tab is always shown. The **Storage** tab lists every stored item and carries the bank jobs: every storage shortfall you can act on in town, stock in the mail, and any overage to take out. The Kit tab has no storage section, and a short bank never stops **Squared away** (it follows the Kit only) or pulses the button. The Storage tab's errand buttons are separate from the red Kit buttons so you can skip them in a hurry: **Buy N for storage** at a merchant, **Craft N <item> for storage** with the profession open, and **Take N** for bank overage at the bank. The Storage tab shows a gray count, but storage work alone never makes the launcher button glow or pulse (it follows the Kit and Supply only); the window opens on the Storage tab at the matching place only when the Kit and Supply have nothing to do there. Stashing surplus from your bags into the bank, including the top-up, stays on the Kit tab.

### The starter kit

On first load EDC sets up a starter kit (once per account, once per character, never twice):

- **Universal** basics (Hearthstone and friends to carry, Flint and Tinder and Simple Wood to leave behind).
- A brand-new character's own list: starter food and drink, bandages and potions. It starts on the **Questing** profile; **Crafting** starts empty.
- A **Junk** category (Cloth, Raw Food) of things to leave behind, linked to every character and checked in Questing. A list that carries one of those items beats Junk's Never.
- Sample **profession lists** in the Library only, each in its own subcategory of Professions. Blacksmith Daily Carry leaves the hammer home; Blacksmith Forge Work brings it.
- The kit's Carry items start ignored and count from the first time they're in your bags. Characters from before the kit keep their own list and Custom, get Questing and Crafting to try, and see a one-time note about Universal.

### The Kit check

The compact window compares your bags, reagent bag and worn gear (never the bank; a fishing pole in hand counts) with your Base loadout and the picked Mission profile's lists, live:

- **Still need**: missing and short items, as "have / need", missing first.
- **Leave behind**: anything you carry too much of, with how many to leave: "Peacebloom 12 (limit 0)", "Conjured Water 8 (carry 20)". Carry rows with Allow extras never land here.
- **Squared away** when both are empty. Storage work (a short or over bank, an unseen bank) lives on the Storage tab and never blocks it.

### Sources, dispositions and errands

Each list row can say where an item comes from and what to do with any extra:

- **Source** (Carry rows, right-click › Set Source Location): Vendor, AH, Gather or **Craft** on a character. On every other character the row reads "Crafted on <name>", with that character's last-seen bank and bags: "Thrall · 2 in bank, 10 on hand".
- **Disposition** (every row, right-click › Set Disposition): Bank (the default), **Mail to <character>**, Vendor, AH, Craft or Destroy (a label only: EDC never deletes anything).
- In the editor a row tags what it sets: "Source: Craft on Thrall · Disposition: Mail to Brin".
- The Kit check groups Still need by where to get each item (Bank, Vendor, AH, Craft, Crafted on <name>, Gather) and Leave behind by disposition (Bank, Mail to <name>, Sell, …).
- The Kit check shows each row's source on Still need and its disposition on Leave behind; right-click a row there to change them on the list that decided it. When your own bank covers a shortfall it says so instead.
- **The right place glows**: with the bank, a merchant, the mailbox or the Auction House open, the red outlines of the extras that belong there pulse, and the Kit check opens by itself when there's a job there.
- **One-click errands** at the top of the Kit check, one stack at a time with progress on the button:
  - Bank: **Stash N** (Bank-action extras) and **Take N** (what you're short of, from this character's bank, split to exact counts).
  - Merchant: **Sell N** (Vendor-action extras; items worth nothing are skipped) and **Buy N · cost** (Vendor-sourced shortfalls this merchant sells, less your bank, in whole bundles; short on gold it buys what fits from the top).
  - Mailbox: **Attach for <name>** per character, up to 12 stacks a letter. You press Send.
  - A run stops if combat starts, the window closes, the cursor holds something or your bags change; click again to finish. A full bank or full bags says "Bank full · 2 left".
- Turn the buttons off with **Errands at the bank, merchant and mailbox** in Settings; the glow stays. Where a client lacks the calls an errand needs, there's only the glow (`/edc probe errands` shows what was found).

### Supply

On a character that crafts something another character needs, the Kit check gets a **Kit | Supply** switch with a gray count. Supply uses the same rows as the Kit check (icon, name, detail, count), grouped by where the job happens:

- **Bank**: what to withdraw for your alts, with who it's for.
- **Mailbox**: what to send, "Mail to <name>", from your bags. **Attach for <alt>** fills a letter with exactly what they need, never what your own kit needs.
- **Craft**: what to make, with the reagents it takes.
- Supply works from **requests**. Each character works out what it needs from your other characters (Craft on or From them, its bank's storage needs too) from its own live bags and saves it when it logs in or its needs change, so Supply lists only what you were asked for: "Stormblessed asked for 20 Linen Cloth", "Craft 5 Heavy Linen Bandage for Stormblessed", with "for their bank" on a storage part. A request over a day old is dimmed with its age. **Log in each character once** after updating so it can send its requests.
- **The right place glows**: with the bank open, the slots holding items you owe alts pulse, and the launcher button glows at the bank and at a mailbox with something to send. The Kit check opens on Kit when Kit has work, and on Supply only when Supply is the only work.
- **In the mail.** When you send a letter carrying what an alt asked for, EDC notes those items as in the mail to them (up to what they asked for) and Supply stops asking for them. Their Kit check shows "20 in mail" instead of short (hover it for who sent it), their Storage tab shows "20 in mail" on a stored item for what is on its way to the bank, and there is no Buy or Craft for that part. It clears when they take the items from the mailbox, or when their bags cover the need, and after 30 days (how long WoW keeps a letter) in any case. `/edc probe mail` reports whether the mail calls EDC needs exist on your client.

### The Craft button

Crafting is one red button in the top bar, with the same style as Stash, Take, Buy and Attach, on both the Kit and Supply tabs. With a profession window open it reads **Craft 5 Heavy Linen Bandage**: the next craftable item in that profession, your own Craft-sourced shortfalls first (an item another craft uses, like a Heavy Armor Kit for a Mystic Heavy Armor Kit, comes before it) and then what your alts need, in list order. It crafts as many as your reagents allow, one click per batch; when the batch finishes the button moves to the next item, and it hides when nothing is craftable in the open profession. It only works with the matching profession window open, and it stops in combat.

- **Works on Forever and Retail.** Forever doesn't report how many you can make, so EDC counts the reagents in your bags instead.

## Development

- `Core/` is pure Lua 5.1 with no game API calls; everything that touches the game is in `Adapters/`.
- Tests: `lua5.1 tests/run.lua` (or `luajit tests/run.lua`).
- Libraries are pinned in `tools/libraries.txt` and `.pkgmeta`. Fetch them with `tools/Fetch-Libraries.ps1`, or install the Dev build (its own saved data, `/edcdev`) with `tools/Install-Dev.ps1`.
- Textures are drawn by `luajit tools/make-textures.lua`.
- Releasing: [docs/packaging.md](docs/packaging.md).

## License

MIT
