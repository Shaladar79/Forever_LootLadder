# Loot Ladder — WoW: Forever

Early alpha addon for raid loot tracking and shared Suicide Kings ladders.

**Status:** 0.1.0-alpha scaffold. Not yet raid-ready. Award processing is a Lua API foundation, not an interactive loot awarding feature. No automatic game loot distribution, group sync, item recommendations, or boss database in this version.

## Installation (manual)

1. Download the repository ZIP from GitHub (Code → Download ZIP).
2. Extract the inner `LootLadder` directory to `World of Warcraft/_forever_/Interface/AddOns/LootLadder/`.
3. Check that `LootLadder.toc`, `Core.lua`, and `UI.lua` are directly inside the `LootLadder` folder.
4. Restart the WoW: Forever client, enable **Loot Ladder** in AddOns, and type `/lootladder`.

Current target: Forever interface **16001** (verify if the client changes). This is a first build requiring in-game validation.

## Commands

- `/lootladder` — toggle main window
- `/lootladder add main Character` — append a main character
- `/lootladder add alt Character` — append an alt character
- `/lootladder tier Tier 1` — choose/create tier-specific ladders
- `/lootladder pug on` or `/lootladder pug off` — select raid distribution mode
- `/lootladder launcher` — show/hide movable launcher
- `/lootladder help` — command summary

## Intended distribution policy (future implementation)

- One synchronized MAIN and one ALT ladder per tier across guild raid teams.
- Mains first. Voluntary alts second, off-spec afterward; exceptions require guild policy decisions.
- Guild-requested temporary roles may be allowed main priority for that raid.
- With PUGs contesting an item, eligible participants use open rolls. If a PUG wins, guild ladder does not move. A qualifying guild winner is charged on the applicable main ladder.
- Track item, boss, raid, recipient, timestamp, decision basis, and audit trail.
- Loot Council exceptions, limits, corrections, and multi-raid sync need dedicated review before implementation.

## Item suitability architecture

WoW addons cannot perform direct HTTP requests to Wowhead. Item metadata and recommendations must be collected **outside the game**, with permission/terms respected, then bundled as versioned Lua data files. Priority and eligibility are guild policy inputs, not inferred automatically from public best-in-slot lists. WoW: Forever has custom item and class balance changes, so advice requires game-specific verification.

## Roadmap

1. **Foundation (current):** loading, saved data, tier ladders, basic view, drag launcher.
2. **Guild management:** import/export, stable character IDs, rename and alt associations, main/off-spec declarations.
3. **Award workflow:** linked item entry, roll recording, eligibility validation, confirmations, undo and audit.
4. **Sync:** addon messages, designated lootmaster, versioned state and conflict resolution across raid teams.
5. **Item intelligence:** offline source importer, per-class/spec weights and armor policy, boss loot/strategy tabs.
6. **Distribution:** testing, release ZIP packaging, CurseForge listing, support/donation links.

## License and contributions

No license has been selected yet; distribution terms should be chosen before accepting contributions or publishing a CurseForge release.
