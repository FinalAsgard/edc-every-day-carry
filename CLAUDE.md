# EDC – Every Day Carry

- The design is in `docs/design.md`. PRDs and their child issues on GitHub (`FinalAsgard/edc-every-day-carry`) are built from it.
- Clients: WoW Forever (`_Camelot` manifest, interface 16001) and Retail (`_Mainline`). No Classic.
- Reference project: `../asgards-guild-fellowship` is the template for the manifests, client detection, `Core/` and `Adapters/` split, Lua 5.1 test harness, workflows and release tools. **It is read-only. Never modify it or its GitHub repository.** Copy what EDC needs into this repo and adapt the names.
- `Core/` modules are pure Lua 5.1 with no WoW API calls. Everything that touches the game goes in `Adapters/`.
- Tests: `lua5.1 tests/run.lua`.
