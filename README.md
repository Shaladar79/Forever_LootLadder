# Loot Ladder — WoW: Forever

**Version 0.3.0-alpha:** named local ladders, manual awards, freeze, guild-specific local storage, guild rank permissions, and Remove Ladder. No cross-player synchronization, automatic loot delivery or item-specific award interface yet.

## Installation

Download the repository ZIP, extract the inner LootLadder directory into the client's Interface/AddOns folder, and restart WoW: Forever. Enable Loot Ladder in AddOns. Target interface: 16001. Keep WTF/SavedVariables intact.

## Guild access

Open Loot Ladder using its movable launcher or /lootladder. The header shows detected guild/rank, edit/read-only access, and Local only. Guild identity is scoped by guild name, realm and faction. Until guild identity is available, controls are locked; unguilded characters have a separate personal sandbox. The previous unscoped saved ladders/history are copied once to the first verified GM guild with an empty scope, and retained at the old root as a backup. Existing data is not sent to anyone.

The GM can configure each actual guild rank in the Permissions window. Create controls new ladders; Players controls add/remove; Award controls manual awards and PUG mode; Freeze controls freeze/unfreeze; Delete controls permanent ladder removal. GM always has all permissions. For Latch Key Kids only, the default grants Raid Leader(s) and Lootmaster creation, player management, awards and freeze; Raid Marshal(s) and Loot Marshal(s) get awards and freeze. Other ranks are read-only; deletion defaults to GM only. Other guilds default to GM-only edits and can configure their own ranks. Permissions are local until synchronization is implemented; editing a rank on the GM's client does NOT yet distribute those settings to other players. These controls are not server-enforced security; future synchronization must independently authorize every message.

## Manage ladders

New Ladder creates a named independent list. Select a ladder using the buttons along the top; Add Player appends a character. Award Loot asks for confirmation and rotates the recipient to the lowest unfrozen slot while other eligible positions advance. Frozen characters remain in their exact slots during awards, and cannot be awarded manually until unfrozen. X removes an individual after confirmation. Remove Ladder confirms permanent deletion of the selected list and its freeze data, selects another list if available, and preserves award history. Manual awards store the character, ladder, positions and time but do not identify or physically deliver an item.

Optional commands: /lootladder new NAME, /lootladder add CHARACTER, /lootladder pug on, /lootladder pug off, /lootladder launcher, /lootladder help. All modifying commands check permissions.

## Next

Guild data synchronization and authoritative transaction processing, loot item tracking, audit UI, item eligibility and armor priority, mixed-group roll handling, offline item data importer (subject to source permissions), release packaging and support links.

No license selected yet. Live client testing required.
