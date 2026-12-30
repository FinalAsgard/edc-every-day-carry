local _, addon = ...

-- The in-game Field Manual: the guide the Field Manual page shows. Pure data,
-- no game calls. Each section has an id, a title, a short tab label and
-- ordered blocks:
--   { type = "paragraph", text }     { type = "heading", text }
--   { type = "bullets", items }      { type = "numbered", items }
--   { type = "table", columns, rows }
-- A list item is a string, or { text, items = { ... } } with a nested list.
-- Plain text only: no markup shows in game. <name> stands for itself.
local FieldManual = {
    TITLE = "EDC field manual",
    SECTIONS = {
        {
            id = "about",
            tab = "About",
            title = "About",
            blocks = {
                { type = "paragraph", text = "EDC (Everyday Carry) makes sure that you leave town with the correct items. It compares your bags with your lists. It tells you what is short and what to leave behind. This manual is for EDC 1.6.0 on WoW Forever and WoW Retail." },
                { type = "heading", text = "Open EDC" },
                { type = "bullets", items = {
                    "Type /edc. If another add-on uses /edc, type /everydaycarry.",
                    "Or left-click the minimap button. Right-click it to open Settings.",
                    "In a city or an inn, a round crosshair button shows. Click it to open the Kit Check.",
                    "Click ✎ to go between the Kit Check and the editor.",
                    "Push Escape or ✕ to go back one step.",
                } },
            },
        },
        {
            id = "kit-check",
            tab = "1. Kit Check",
            title = "1. The Kit Check",
            blocks = {
                { type = "paragraph", text = "The Kit Check is the small window. It compares your bags and worn gear with your lists. Items in the bank do not count as On Hand." },
                { type = "heading", text = "Read the Kit tab" },
                { type = "table",
                    columns = { "Section", "What it shows" },
                    rows = {
                        { "Still need", "Items that you do not have enough of, as \"have / need\"." },
                        { "Leave behind", "Items that you have too many of, and how many to leave." },
                        { "For Storage", "Things to do in town for your bank: buy, craft or take out." },
                        { "Squared away", "You have all items. Nothing to do." },
                    },
                },
                { type = "heading", text = "Other tabs" },
                { type = "bullets", items = {
                    "Supply: items that your other characters asked you for.",
                    "Storage: every item that you intend to keep stockpiled in the bank, with its amount and state. Yellow is short. Red is over.",
                } },
                { type = "heading", text = "Colors" },
                { type = "bullets", items = {
                    "Blue outline: the stack is correct.",
                    "Gold outline: you need more.",
                    "Red outline: extra stack. Leave it behind.",
                    "A red row with a warning icon: EDC does not know what to do. You must decide.",
                } },
                { type = "heading", text = "Errand buttons" },
                { type = "paragraph", text = "The red buttons at the top do one task, one stack at a time." },
                { type = "table",
                    columns = { "Button", "Where", "What it does" },
                    rows = {
                        { "Stash N", "Bank", "Puts extra items in the bank." },
                        { "Take N", "Bank", "Takes items that you need out of the bank." },
                        { "Sell N", "Merchant", "Sells extra items set to Vendor." },
                        { "Buy N", "Merchant", "Buys items set to Vendor that you need." },
                        { "Attach for <name>", "Mailbox", "Puts items in a letter. You push Send." },
                        { "Craft N <item>", "Profession window", "Crafts items that you need, or crafts your extra." },
                    },
                },
                { type = "paragraph", text = "A button stops if combat starts or your bags change. Click it again to finish." },
                { type = "heading", text = "Leave town" },
                { type = "paragraph", text = "Click Moving out to close the window." },
            },
        },
        {
            id = "items",
            tab = "2. Your kit",
            title = "2. Change the items in your kit",
            blocks = {
                { type = "paragraph", text = "The Base loadout is what you always carry. Click ✎, then Base loadout. It has two tabs:" },
                { type = "bullets", items = {
                    "Universal: one list for all your characters.",
                    "<Your character>: a list for this character only.",
                } },
                { type = "heading", text = "Add an item" },
                { type = "numbered", items = {
                    "Drag the item from your bags onto the list.",
                    "Or type its item ID or exact name in the add box. Push Enter.",
                } },
                { type = "heading", text = "Set the count" },
                { type = "bullets", items = {
                    "Type a number in the row's box. Or roll the mouse wheel over it.",
                    "Counts are items, not stacks.",
                } },
                { type = "heading", text = "Carry or Limit" },
                { type = "table",
                    columns = { "Mode", "Meaning" },
                    rows = {
                        { "Carry N", "Bring exactly N." },
                        { "Carry N+", "Bring at least N. No upper limit (Allow extras)." },
                        { "Limit N", "Carry N or fewer." },
                        { "Never", "Limit 0. Carry none." },
                    },
                },
                { type = "paragraph", text = "Click the button left of the trash can to change Carry to Limit." },
                { type = "heading", text = "Source and Disposition" },
                { type = "paragraph", text = "Right-click a row to set them." },
                { type = "bullets", items = {
                    "Source: where the item comes from. Vendor, AH, Gather, Craft, or From another character.",
                    "Disposition: what to do with extra items. Bank (default), Mail to a character, Vendor, AH, Craft or Destroy.",
                    "EDC never destroys items. Destroy is a label only.",
                    "Craft can use a recipe. See section 3.",
                } },
                { type = "heading", text = "Other row actions" },
                { type = "paragraph", text = "Right-click a row for: Ignore on this character, Move to Limit, Remove. To replace an item, drop a new item onto the row. You can undo a remove for a few seconds." },
            },
        },
        {
            id = "profiles",
            tab = "3. Profiles",
            title = "3. Mission Profiles",
            blocks = {
                { type = "paragraph", text = "A Mission Profile is a set of lists for one type of trip, for example Questing or Healing Dungeon. Each character has its own profiles. The profile adds its lists to your Base loadout." },
                { type = "heading", text = "Pick a profile" },
                { type = "paragraph", text = "Select a profile in the Mission: dropdown at the top of the Kit Check. The Kit Check changes immediately." },
                { type = "heading", text = "Make a profile" },
                { type = "numbered", items = {
                    "Open the Mission Profiles page.",
                    "In the dropdown at the top, select New profile....",
                    "Type a name.",
                    "In the Lists dropdown, tick the lists to use.",
                } },
                { type = "heading", text = "Edit a profile" },
                { type = "paragraph", text = "The page has two sections:" },
                { type = "bullets", items = {
                    "On Hand: the Carry items of each ticked list.",
                    "Leave Behind: the Limit items of each ticked list.",
                } },
                { type = "paragraph", text = "Drag an item from your bags onto a list heading to add it. Each row has the same controls as section 2." },
                { type = "paragraph", text = "Shared lists: a change to a shared list changes it for all characters that use it. A gray line under the heading names them." },
                { type = "heading", text = "Craft your extra into a recipe" },
                { type = "numbered", items = {
                    "Right-click a Leave Behind row.",
                    "Select Set Disposition, then Craft.",
                    "Select Craft into <recipe>. Or select No recipe.",
                } },
                { type = "paragraph", text = "In a long recipe list, type in the search box to find a recipe." },
                { type = "paragraph", text = "EDC rounds the craft count up. It borrows the difference from your bank storage, never from what you carry. If the bank cannot cover it, EDC crafts nothing and shows the row in red." },
                { type = "paragraph", text = "EDC also checks the other reagents of the recipe. If your bags do not have enough, EDC takes them from the bank. If the bank does not have enough, EDC crafts nothing and shows \"Need N more <reagent> to craft\"." },
                { type = "heading", text = "Custom" },
                { type = "paragraph", text = "Select Custom at the bottom of the Mission dropdown to tick lists one at a time." },
            },
        },
        {
            id = "storage",
            tab = "4. Storage",
            title = "4. Manage Storage",
            blocks = {
                { type = "paragraph", text = "Manage Storage is a list of items to keep in this character's bank. Each item has a storage amount (\"keep N\")." },
                { type = "heading", text = "Before you start" },
                { type = "paragraph", text = "Open your bank one time. EDC must see the bank to count it." },
                { type = "heading", text = "Add an item" },
                { type = "bullets", items = {
                    "Open the Manage Storage tab. Drag an item from your bags, or type its name.",
                    "Or right-click a Kit Check row and select Set storage amount.",
                    "Type the amount to keep.",
                } },
                { type = "heading", text = "What EDC does with extra items" },
                { type = "numbered", items = {
                    "EDC fills the bank up to the storage amount first.",
                    "Then EDC sends the rest by the item's disposition.",
                    "If the item has no disposition, the rest stays in your bags. The row shows in red under No disposition. You must set a disposition.",
                } },
                { type = "paragraph", text = "Example: keep 20, the bank has 15, you carry 30 extra. Stash 5 goes to the bank. The other 25 go by the disposition." },
                { type = "paragraph", text = "Craft into is different: EDC counts the bank and your bags together. It can take items from the bank to complete a craft. See section 3." },
                { type = "heading", text = "Short and over" },
                { type = "bullets", items = {
                    "Short: the bank has less than the storage amount. EDC uses the item's source to fill it. Set a source for each stored item.",
                    "Over: the bank has more than the amount. With Bank set, the extra stays. With any other disposition, EDC takes it out with Take.",
                } },
                { type = "heading", text = "Your alts" },
                { type = "paragraph", text = "The storage amount is held for you. Supply never offers it to your other characters." },
            },
        },
        {
            id = "lists",
            tab = "5. Lists",
            title = "5. My Lists and the Library",
            blocks = {
                { type = "paragraph", text = "A list is a set of items for one need, for example a raid or an herb run. All lists are in the Library. My lists shows the lists that this character uses." },
                { type = "heading", text = "Make a list" },
                { type = "numbered", items = {
                    "On the My lists page, click New list.",
                    "Type a name. Select a category (Role, Dungeon, Raid, Professions or Other).",
                    "Add items as in section 2.",
                } },
                { type = "heading", text = "Use a list from another character" },
                { type = "numbered", items = {
                    "Click Add existing, or open the Library page.",
                    "Click a list to see its items.",
                    { text = "Click one button:", items = { "Use list: share the same list. A change changes it for all characters that use it.", "Make a copy: get your own copy. A change changes only your copy." } },
                } },
                { type = "heading", text = "Change a list" },
                { type = "bullets", items = {
                    "Click a list on My lists to edit it.",
                    "Right-click a list to rename it, change its category, or stop using it.",
                    "To delete a list, use the ⋯ menu beside its name.",
                } },
                { type = "heading", text = "How lists combine" },
                { type = "bullets", items = {
                    "For each item, EDC uses the highest Carry count of all lists that are on. EDC does not add the counts.",
                    "A list can only add needs or raise limits. It cannot make a limit lower.",
                    "Each Kit Check row shows the list that set it.",
                } },
            },
        },
        {
            id = "reference",
            tab = "6. Reference",
            title = "6. Quick reference",
            blocks = {
                { type = "heading", text = "Commands" },
                { type = "table",
                    columns = { "Command", "What it does" },
                    rows = {
                        { "/edc", "Opens or closes the EDC window." },
                        { "/edc settings", "Opens Settings." },
                        { "/edc help", "Shows the commands and the version." },
                    },
                },
                { type = "heading", text = "Problems" },
                { type = "table",
                    columns = { "Problem", "Do this" },
                    rows = {
                        { "\"Open your bank once\"", "Open your bank. EDC can then count it." },
                        { "Supply is empty", "Log in each character one time." },
                        { "A row is red with a warning icon", "Right-click the row. Set a disposition or a source." },
                        { "\"Storage is covered, not enough to craft\"", "Decide what to do with the extra. EDC does not guess." },
                        { "An errand button stopped", "Click it again." },
                    },
                },
            },
        },
    },
}
addon.FieldManual = FieldManual

-- The section titles, in order.
function FieldManual.Titles()
    local titles = {}
    local index
    for index = 1, #FieldManual.SECTIONS do
        titles[index] = FieldManual.SECTIONS[index].title
    end
    return titles
end

-- The sections' tab labels, in order (the page's tabs).
function FieldManual.Tabs()
    local tabs = {}
    local index
    for index = 1, #FieldManual.SECTIONS do
        tabs[index] = FieldManual.SECTIONS[index].tab
    end
    return tabs
end
