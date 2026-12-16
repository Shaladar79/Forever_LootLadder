# Loot Ladder — WoW: Forever

**Version 0.4.0-alpha:** guild synchronization, rank permissions, named ladders, manual awards, freeze and removal. No automatic loot delivery or item-specific award interface yet.

## Installation

Download the repository ZIP, extract the inner LootLadder directory into the client's Interface/AddOns folder, and restart WoW: Forever. Enable Loot Ladder in AddOns. Target interface: 16001. Keep WTF/SavedVariables intact. All participants must use this same protocol version; older builds cannot synchronize.

## Guild access and setup

Open Loot Ladder using its movable launcher or /lootladder. The first time a verified GM opens Loot Ladder for a guild, Settings opens automatically. Choose rank permissions and click Save & Continue once all ranks have loaded. Settings remains available later. Checkboxes save immediately and synchronize. Create controls new ladders; Players controls add/remove; Award controls manual awards and PUG mode; Freeze controls freeze/unfreeze; Delete controls permanent ladder removal. GM always has all permissions.

For Latch Key Kids only, defaults grant Raid Leader(s) and Lootmaster creation, player management, awards and freeze; Raid Marshal(s) and Loot Marshal(s) get awards and freeze. Other ranks are read-only; deletion defaults to GM only. Other guilds default to GM-only edits and can configure their own ranks. Guild identity uses guild name, faction, and realm when provided; WoW: Forever hides realm identifiers, so identical guild names on separate realms of the same faction cannot be distinguished when the realm is hidden. No attempt is made to recover hidden realm IDs.

The previous unscoped saved ladders/history are copied once to the first verified GM guild with an empty scope, and retained at the old root as a backup. A non-GM's independent pre-sync data is also preserved in a local preSyncBackup when their first master copy arrives. It is not merged, and no other guild's data is sent. Unguilded characters have a separate personal sandbox.

## Guild synchronization (alpha)

* The actual guild master's online client is the **only authoritative writer**. The GM can continue changing the master copy if game messaging is temporarily unavailable. Raid Leaders, Lootmaster and other authorized officers submit an edit request, not a local edit. The GM's addon rechecks the sender's live guild roster rank and configured permissions before committing.
* Normal members can view the ladders, current positions, frozen players and synchronized permissions/award history without editing. The position of the window, selected list and PUG mode are local per client; one raid's PUG toggle does not change another raid's mode.
* A single increasing revision identifies each committed change. Requests based on an outdated revision are rejected; sync and retry, rather than automatically re-awarding. Each client only has one outstanding request at a time. No automatic promotion/failover or offline officer edits. Keep the GM online (even on a separate client) during raids.
* Automatic sync works in the background via the game's GUILD addon messages, not an external server. New/reconnecting clients receive a full master snapshot; ordinary changes use compact deltas. The Sync button (or /lootladder sync) requests a full refresh or publishes a full copy on the GM. The window shows Master/Synced/Cached, the revision and last update. Chat restrictions or a large initial transfer can delay synchronization. The addon does not report an officer's request as committed until the master confirms it.
* Missing, incomplete or out-of-order changes trigger a fresh snapshot. Older copies cannot overwrite newer revisions; same-revision conflicting copies pause sync. Do not restore old GM SavedVariables or transfer guild leadership until the successor has a verified current copy. Recovery from a divergent master or delegated authority is not implemented in this alpha.
* Protocol checks roster identity, rank, scope, revision, chunk boundaries, checksum and data schema. This is client-side coordination, not server-enforced security; a modified client with GM authority can alter the master. Only guild channels are used, not party/raid or public chat.
* Snapshot transfer is capped at 240 KB encoded, 150 ladders, 1,000 players per ladder, and 20,000 history records; in practice the byte cap can be reached much earlier. Very large histories need a future paginated/history-reconciliation protocol. The alpha reports oversize snapshots rather than silently truncating data.

## Manage ladders

New Ladder creates a named independent list. Select a ladder using the buttons along the top; Add Player appends a character. Award Loot asks for confirmation and rotates the recipient to the lowest unfrozen slot while other eligible positions advance. Frozen characters remain in their exact slots during awards, and cannot be awarded manually until unfrozen. X removes an individual after confirmation. Remove Ladder confirms permanent deletion of the selected list and its freeze data, selects another list if available, and preserves award history. Manual awards store the character, ladder, positions, time and the requesting character but do not identify or physically deliver an item.

If guild data is slow to arrive, the open window retries automatically. Refresh Guild Data and Refresh Ranks retry on demand. Use /lootladder debug for membership, rank and sync status; /lootladder sync to request/publish a full refresh.

Optional commands: /lootladder new NAME, /lootladder add CHARACTER, /lootladder pug on, /lootladder pug off, /lootladder launcher, /lootladder sync, /lootladder help. All modifying commands check permissions.

## Test with two or more accounts

1. Install 0.4.0-alpha on the GM and a normal guild member (and preferably a Raid Leader or Lootmaster).
2. On the GM, open Loot Ladder and verify the existing lists. Open Settings to review permissions; keep the character online.
3. On the member, open Loot Ladder, press Sync if needed, and wait for Synced. Compare ladder positions and freeze status.
4. GM creates a test ladder, adds test names, freezes a player, awards another, and removes the test ladder. Confirm every operation reaches the member.
5. Authorized leader tries a test award; confirm Pending/GM confirmation and verify the GM and member see the new order. Try revoking the rank permission. Regular members remain read-only.
6. Log a member out, make a change, log them back in and verify catch-up. Log the GM out and verify officers cannot edit cached ladders after the heartbeat expires.
7. If it fails, use /lootladder debug on both clients and report the displayed guild/rank, revision/status, and any Lua errors.

## Next

Live client sync testing, delegated-authority and large-history recovery, item-specific loot tracking, audit UI, item eligibility and armor priority, mixed-group roll handling, offline item data importer (subject to source permissions), release packaging and support links.

Standalone regressions: `lua tests/regression.lua` and `lua tests/sync.lua` (multi-client sync test uses Lua 5.4 environments). No license selected yet.
