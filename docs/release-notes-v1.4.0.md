# EDC v1.4.0

One package for WoW Forever and WoW Retail.

## Supply tab rework

- Supply now uses the same rows as the Kit check (icon, name, detail, count), grouped under Bank, Mailbox and Craft headings.
- Bank lists withdrawals and who they're for; Mailbox lists what to send from your bags; Craft lists what to make and its reagents.

## Bank and mailbox glow

- With the bank open, the slots holding items you owe your alts pulse. The launcher button glows at the bank and at a mailbox with something to send.
- The Kit check opens by itself when Supply has work there. It opens on Kit when Kit has work, and on Supply only when Supply is the only work.

## Craft button

- **Craft N** appears on rows you craft yourself, on the Kit check and on Supply's Craft group. It crafts what your reagents allow ("Craft N of M" when short) and stops in combat, with the wrong profession open, or with the window closed.
- **Retail only for now.** Forever support depends on the Forever probe (`/edc probe tradeskill`), which has not been reviewed yet. Until it is, Forever shows the rows without the button.

## For testers

- `/edc probe tradeskill` now also reports whether the craft call exists on the client and the numAvailable/craftable fields.
