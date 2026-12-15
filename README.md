# Loot Ladder — WoW: Forever

**Version 0.2.2-alpha:** local, named loot ladders and movable launcher. Not raid-ready; no item-specific award interface, automatic loot distribution, or synchronization yet.

## Installation

Download the repository ZIP, extract the inner LootLadder directory into the client's Interface/AddOns folder, and restart WoW: Forever. Enable Loot Ladder in AddOns. Target interface: 16001.

## Manage ladders

Open with the launcher or /lootladder. Click New Ladder and enter any unique name (for example, Main Ladder T1 or Alt Ladder T1). Each ladder gets a selectable button at the top; the tab region scrolls when needed. Select a ladder and use Add Player to append a character. Award Loot next to a name opens a confirmation, then moves that player to the lowest unfrozen position of the selected ladder, preserving frozen slots and the relative order of other unfrozen players. Freeze/Unfreeze toggles a persistent per-ladder player flag; frozen players cannot receive manual awards until unfrozen. Removing a player compacts the list normally. It logs a manual award without an item ID; it does not transfer loot in game. The X next to a name opens a removal confirmation. Lists and selection persist in SavedVariables. Existing nonempty main/alt lists migrate once to named ladders; the old tables are retained as a backup.

Optional commands: /lootladder new NAME, /lootladder add CHARACTER, /lootladder pug on, /lootladder pug off, /lootladder launcher, /lootladder help.

The PUG toggle records mode preference only; it does not yet implement automatic roll collection or distribution. An internal award API retains history and supports explicitly approved ladder movement.

## Roadmap

Guild roster management, item eligibility and armor priority, award confirmation and audit history, mixed-group roll handling, cross-raid synchronization, offline item data importer (subject to source permissions), boss loot/strategies, release packaging and support links.

No license selected yet. In-game verification is required before release.
