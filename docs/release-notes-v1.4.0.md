# EDC v1.4.0

One package for WoW Forever and WoW Retail.

## Supply tab rework

- Supply now uses the same rows as the Kit check (icon, name, detail, count), grouped under Bank, Mailbox and Craft headings.
- Bank lists withdrawals and who they're for; Mailbox lists what to send from your bags; Craft lists what to make and its reagents.

## Bank and mailbox glow

- With the bank open, the slots holding items you owe your alts pulse. The launcher button glows at the bank and at a mailbox with something to send.
- The Kit check opens by itself when Supply has work there. It opens on Kit when Kit has work, and on Supply only when Supply is the only work.

## Craft button

- **Craft** is one red button in the top bar, like Stash, Take, Buy and Attach, on both the Kit and Supply tabs. With a profession window open it reads "Craft 5 Heavy Linen Bandage": the next craftable item in that profession (your own crafts first, items another craft uses before that craft, then crafts for your alts), as many as your reagents allow, one click per batch. It then moves to the next item, hides when nothing is craftable, and stops in combat, with the wrong profession open, or with the window closed.
- An item one of your crafts needs that you also craft yourself (a Heavy Armor Kit for a Mystic Heavy Armor Kit) now reads "Craft N" on the Kit check for its full need, and its own reagents (Heavy Leather) join Still need, so Take and Buy cover them.
- The button works on both Forever and Retail. Forever doesn't report how many you can make, so EDC counts the reagents in your bags instead.

## For testers

- `/edc probe tradeskill` now also reports whether the craft call exists on the client and the numAvailable/craftable fields.
