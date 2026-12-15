# EDC – Every Day Carry

A World of Warcraft add-on for **WoW Forever** and **WoW Retail** that makes sure you leave town with what you always want to carry: your food, your drink, your potions, and whatever today's dungeon or raid calls for.

- Keep a **base list** for each character, and switch on **modifier lists** (shared across your account) such as "Healing a dungeon" or "Molten Core".
- When you enter a city or an inn, a small window shows what you're still short of and what you should leave behind.
- Items you track get an outline in your bags: **gold** when on target, **blue** when short, **red** for the extra stacks to bank or sell.

Status: the foundation is built: EDC loads on both clients, keeps its saved data safe, and opens an empty window. The carry lists come next. See [docs/design.md](docs/design.md) for the full design.

## Using it

| Command | What it does |
|---|---|
| `/edc` | Opens or closes the EDC window. `/everydaycarry` works too, in case another add-on has taken `/edc`. |
| `/edc settings` | Opens the window on its Settings page. |
| `/edc help` | Lists the commands and shows the version. |
| `/edc probe` | Lists read-only reports on what the game client offers. `/edc probe client` is the first. |

The minimap button opens and closes the window (left-click) or opens Settings (right-click). Every setting lives on the window's Settings page; the game's AddOns options only hold a button that opens it.

In the window, ✎ switches between the compact Kit check and the expanded editor. Drag the window by its header or its round crosshair icon; it reopens in the same place. ✕ or Escape closes it.

## Development

- `Core/` is pure Lua 5.1 with no game API calls; everything that touches the game is in `Adapters/`.
- Tests: `lua5.1 tests/run.lua` (or `luajit tests/run.lua`).
- Libraries are pinned in `tools/libraries.txt` and `.pkgmeta`. Fetch them with `tools/Fetch-Libraries.ps1`, or install the Dev build (its own saved data, `/edcdev`) with `tools/Install-Dev.ps1`.
- Textures are drawn by `luajit tools/make-textures.lua`.
- Releasing: [docs/packaging.md](docs/packaging.md).

## License

MIT
