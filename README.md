# EDC – Everyday Carry

A World of Warcraft add-on for **WoW Forever** and **WoW Retail** that makes sure you leave town with what you always want to carry: your food, your drink, your potions, and whatever today's dungeon or raid calls for.

- Keep a **base list** for each character, and switch on **modifier lists** (shared across your account) such as "Healing a dungeon" or "Molten Core".
- When you enter a city or an inn, a small window shows what you're still short of and what you should leave behind.
- Items you track get an outline in your bags: **gold** when on target, **blue** when short, **red** for the extra stacks to bank or sell.

Status: each character's base list, modifier lists, the Kit check and the button in rested areas work. Opening by itself when something's short, bag outlines and bank hints come next. See [docs/design.md](docs/design.md) for the full design.

## Using it

| Command | What it does |
|---|---|
| `/edc` | Opens or closes the EDC window. `/everydaycarry` works too, in case another add-on has taken `/edc`. |
| `/edc settings` | Opens the window on its Settings page. |
| `/edc help` | Lists the commands and shows the version. |
| `/edc probe` | For testing: read-only reports on what the game client offers (`/edc probe client`, `bags`, `bank`, …). Not listed in help. |

The minimap button opens and closes the window (left-click) or opens Settings (right-click). Every setting lives on the window's Settings page; the game's AddOns options only hold a button that opens it.

In the window, ✎ switches between the compact Kit check and the expanded editor. Drag the window by its header or its round crosshair icon; it reopens in the same place. Drag the bottom-right corner to make it bigger or smaller. ✕, Escape and the crosshair icon step down: the editor or Settings goes back to the Kit check, and the Kit check closes.

### The button in rested areas

In any rested area (a city or an inn) a round crosshair button appears, at login, after a reload or hearth, or when you walk in. Click it and the Kit check grows out of it, its round icon right where the button was; click that icon to fold the window back into the button. Outside rested areas the icon just closes the window. ✕ (and Escape) on the Kit check close the window; in a rested area the button is always there, except in places you've excluded. Right-click the button to hide it until your next rested area, or until you open the window with `/edc` or the minimap button.

- While anything is short or over a limit, the folded button pulses red. Hover it for "N short · M to leave behind", or "Squared away".
- Drag the button or the window: they share one spot, and **Lock button and window** in Settings pins both.
- Turn it off with **Button in rested areas** in Settings; `/edc` and the minimap button still work.
- **Opening by itself**: entering a rested area while something is short or over opens the Kit check out of the button a moment later (turn it off with **Open when something's short**; the button pulses instead). Never in combat (it opens when combat ends, if you're still resting and short) or in an instance. After it opens, or you open or close it yourself, it stays shut for 10 minutes, or until you've been away from rest for over 2 minutes. **Sound when it opens by itself** adds a soft sound.
- **Don't open here**: the Kit check's ⋯ menu excludes this subzone or the whole zone. There it never opens by itself and the button doesn't show (`/edc` and the minimap button still open the window). Settings lists the excluded places with remove buttons; they're shared by every character.
- **Moving out**: the Kit check's Moving out button shrinks the window into a small quote card where the button sits. The card shows a quote and who said it, fades after a few seconds (longer quotes stay longer), holds while hovered, and goes on a click or when combat starts. Quotes come in a shuffled order with no repeats until all have been shown, shared by every character. **Quote when moving out** (this character only) turns it off: Moving out then just closes the window. In a rested area the window folds into the button, which stays, and the quote sits beside it; elsewhere the window shrinks away and the quote takes the button's spot.
- **Bag outlines**: tracked stacks in the default bags get a blue outline when ready (on target, and the stacks to keep), gold when there's not enough, and red on the extra stacks to leave behind; the fullest stacks are kept. Outlines show only while the button or the window is on screen, so they're gone outside rested areas (unless you open the window). In the bank, stacks of anything you still need more of are outlined blue, so they're easy to grab. **Corner markers** add "+" on stacks you need more of, "−" on extra ones, and ">" on bank stacks to move over. Both can be turned off in Settings.
- **Tooltips**: tracked items show a line such as "EDC: 80 / 20 · 60 over (Base)", "EDC: 5 / 20 · 15 short (Healer)" or "EDC: Limit 5 (Raid)", on bag items, chat links and vendors.
- **Bank**: opening your bank records what's there. Still need rows then show "(8 in bank)", or "(30 in bank ✓)" when it covers what's missing; hovering the hint says when the bank was last seen. Tooltips add "· N in bank". The bank never counts as carried.
- `/edc probe rest` reports the rest state, zone, the button's state, the auto-open state and the last rest events seen.

### Your base list

Each character has its own **base list**: what it always carries. Open it with ✎ (Base loadout).

- **Add an item**: drag it from your bags onto the add box or the list, or type its item ID (or exact name, if the game has seen the item) in the add box and press Enter. A new row starts at a count of 1.
- **Set the count** in the row's box (0–9999), or roll the mouse wheel over it (down stops at 1 on Carry rows, 0 — Never — on Limit rows). Counts are items, not stacks.
- **Right-click a row** for more:
  - **Allow extras** (Carry rows): no upper limit, shown as "N+".
  - **Move to Limit / Move to Carry**: Carry means "bring exactly N"; Limit means "carry at most N". A Limit of 0 reads **Never**.
  - **Remove**.
- **Replace an item**: drop a new item onto a row. It keeps the row's mode, count and settings.
- Remove, replace and **Clear base list** (the ⋯ button) can be undone for a few seconds.

### Modifier lists

Some days need more than the base list: a dungeon as a healer, a raid, an herb run. **Modifier lists** cover those. They live in an account-wide library and are linked to characters, not copied, so editing a list changes it for every character that uses it.

- **Make one** with **New list** on the My lists page, or **New list…** at the bottom of the Kit check's **Lists** dropdown. Give it a name and a category (Role, Dungeon, Raid, Professions or Other). It's linked to this character and opens in the editor.
- **Use a list from another character** with **Add existing** on My lists (or the **Library** page): it shows every list on your account, filterable by category, with who uses each one ("Not used" if nobody does). Each list offers two buttons:
  - **Use list**: share it. It's the same list on every character that uses it, so an edit on one changes it for all of them. While editing a shared list, a gold line names the other characters, and My lists marks it "shared". **Make a copy instead** beside that line swaps the shared list for a copy of your own (same name, items and on/off); the other characters keep the original.
  - **Make a copy**: a list of your own on My lists, starting from the same items. Edits to the copy change only the copy.
- **Edit it** from **My lists**: click a list to open it in the same editor as the base list, with the same rows, right-click menu and Undo. ‹ goes back.
- **Switch lists on and off** with the switches on My lists, or the checkboxes in the Kit check's Lists dropdown. Each character has its own switches, and a list stays on until you switch it off. The Lists chip counts the lists that are on (gold once one is) and names them beside it.
- **Change a list's category** with the small pencil after its category in the editor, or the right-click menu on My lists.
- **Rename, move or stop using a list**: right-click it on My lists. Rename and Change category apply on every character using it; Stop using takes it off this character only, and the library keeps it ("Not used" if nobody has it).
- **Delete a list everywhere** from the ⋯ menu beside its name in the editor, or the bin on its Library row: it asks first, naming every character that uses it.
- **Categories** are shared by every character. Add, rename or delete them in the List categories card in Settings, or make one with **+ New category** in the New list dialog. Names must be unique (case doesn't matter). Deleting a category that holds lists asks first and moves them to Uncategorized, which shows last and only while it has lists.
- **Forget a character** you no longer play from the Characters card at the end of Settings. Its saved data and its place on every list go; its lists stay. The character you're playing can't be forgotten.
- **How lists combine**: for each item, you need the highest Carry count of the base list and every list that's on (not the sum), and may carry up to the highest count of any of them, Carry or Limit. If any of them allows extras, there's no limit. So a list can only add needs or loosen limits, never tighten them: "Limit Peacebloom 40" on an herb-run list lifts the base list's "Never". Each Kit check row names the list that decided it.

### The Kit check

The compact window compares your bags and reagent bag (never the bank) with your base list and the lists that are on, live:

- **Still need**: missing and short items, as "have / need", missing first.
- **Leave behind**: anything you carry too much of, with how many to leave: "Peacebloom 12 (limit 0)", "Conjured Water 8 (carry 20)". Carry rows with Allow extras never land here.
- **Squared away** when both are empty.

## Development

- `Core/` is pure Lua 5.1 with no game API calls; everything that touches the game is in `Adapters/`.
- Tests: `lua5.1 tests/run.lua` (or `luajit tests/run.lua`).
- Libraries are pinned in `tools/libraries.txt` and `.pkgmeta`. Fetch them with `tools/Fetch-Libraries.ps1`, or install the Dev build (its own saved data, `/edcdev`) with `tools/Install-Dev.ps1`.
- Textures are drawn by `luajit tools/make-textures.lua`.
- Releasing: [docs/packaging.md](docs/packaging.md).

## License

MIT
