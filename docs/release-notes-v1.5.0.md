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

## Supply by requests

- Each character now works out what it needs from your other characters from its own live bags and bank (Craft on or From them, its bank's storage needs included) and saves that as a request. A supplier's Supply tab lists only what it was asked for: "Stormblessed asked for 20 Linen Cloth", "Craft 5 Heavy Linen Bandage for Stormblessed", "for their bank" on a storage part. A request over a day old shows its age.
- A character's requests refresh only while it is logged in. If you change a shared list on another character, Supply can show the old request until that character logs in again.
- Supply no longer works out other characters' needs from saved copies of their lists and bags, so stale or wrong copies can't make it ask you to send things a character doesn't need. Bag and bank copies still show on From and Crafted on rows.
- **In the mail.** When you send a letter carrying requested items, EDC records them as in the mail to that character, up to what they asked for. Your Supply stops asking for them, and the other character's Kit check reads "20 in mail" (hover for "20 in the mail from Alfred · check your mail") instead of short, on For Storage rows too, with no Buy or Craft for that part. It clears when they take the items from the mailbox or their bags cover the need, and after 30 days in any case.
- When you open your mailbox, EDC checks what's in the mail against the letters there, so items you already took, or that aren't in your mailbox an hour after they were sent, stop showing as in the mail.
- `/edc probe mail` reports whether the mail send calls EDC relies on exist on your client.
- **Log in each character once after updating** so it can send its requests. Until then a character has none, so your Supply shows nothing for it.

## Fixes

- After a character logged out, your other characters saw its bags as empty, so Supply asked you to send things that character already had. Its bags now stay as they were; any character affected shows correctly again after its next bag change.

## For testers

- Storage lists, requests and what is in the mail are saved per character; no existing data changes.
- In-game check on Forever: `/edc probe mail` should show `SendMail`, `hooksecurefunc` and the mail events as present; then send a letter with a requested item and look for the "in the mail" line on the other character.
