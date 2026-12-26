# EDC v1.5.0

One package for WoW Forever and WoW Retail.

## Mission profile editor

- The Mission profiles page is now an editor. Pick the profile at the top, or choose **New profile...**; a new profile starts blank and opens the **Lists** dropdown once it's named. Rename and delete stay available, and Custom stays off this page.
- The Lists dropdown is the Kit check's own, now shared by both screens, with **New list...** (the new list is ticked in the profile).
- **On Hand** shows the Carry entries of every ticked list and **Leave Behind** the Limit entries, grouped by list, with the same row controls as My lists. Drag an item from your bags onto a list's heading to add it as a Carry or Limit entry by section.
- A line under each list names who shares it and which of your other profiles use it. Edits change the list for all of them.
- Right-click **Edit** on a Kit check row opens the current profile here, or the item's list in My lists on Custom.

## Manage Storage

- A new **Manage Storage** tab: per character, items to keep in your bank with a keep amount, the bank count as last seen, and drag or type to add. Right-click **Set storage amount** on a Kit check row jumps to it.
- Surplus fills the bank up to the keep amount first, and only the rest follows the item's disposition. Stash, Attach, Sell, the glow and promised mail agree. Items on your storage list but no carry list are stashed up to the keep amount.
- Supply holds your kept stock back from your alts.
- An alt whose storage item comes **From** you shows that shortfall in your Supply, like its list needs, once its bank has been seen.
- At the bank, stored items' stacks are yellow when the bank is low and red over the keep amount, counted across all bank tabs. With the Bank disposition, overage stays put; with any other it's taken out and sent on.
- Storage shortfalls are needs: Supply lists them under **For my bank**, the Supply tab is always shown, and the Kit check has a **For Storage** section with its own **Buy N for storage** and **Craft N <item> for storage** buttons.
- Until your bank has been opened once, none of this applies and EDC asks you to open it.

## Fixes

- After a character logged out, your other characters saw its bags as empty, so Supply asked you to send things that character already had. Its bags now stay as they were; any character affected shows correctly again after its next bag change.

## For testers

- Storage lists are saved per character; no existing data changes.
