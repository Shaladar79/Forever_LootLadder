# Loot Ladder — WoW: Forever

**Version 0.5.3-alpha:** Forever full-name matching and raid diagnostics, small/underfilled raid roster capture fix, permanent built-in Master Ladder, raid-session ladders and deferred master merges, guild synchronization, rank permissions, named ladders, manual awards, freeze and removal. No automatic loot delivery or item-specific award interface yet.

## Installation

Download the repository ZIP, extract the inner LootLadder directory into the client's Interface/AddOns folder, and restart WoW: Forever. Enable Loot Ladder in AddOns. Target interface: 16001. Keep WTF/SavedVariables intact. 0.5.3-alpha uses protocol 4 to support full character names in shared data. All testers must update together; older releases cannot synchronize with 0.5.3-alpha. Existing SavedVariables, named ladders, active raid sessions and history are retained.

## Guild access and setup

Open Loot Ladder using its movable launcher or /lootladder. The first time a verified GM opens Loot Ladder for a guild, Settings opens automatically. Choose rank permissions and click Save & Continue once all ranks have loaded. Settings remains available later. Checkboxes save immediately and synchronize. Create controls new ladders; Players controls add/remove; Award controls manual awards, raid-session start/merge, and PUG mode; Freeze controls freeze/unfreeze; Delete controls permanent ladder removal. GM always has all permissions.

For Latch Key Kids only, defaults grant Raid Leader(s) and Lootmaster creation, player management, awards and freeze; Raid Marshal(s) and Loot Marshal(s) get awards and freeze. Other ranks are read-only; deletion defaults to GM only. Other guilds default to GM-only edits and can configure their own ranks. Guild identity uses guild name, faction, and realm when provided; WoW: Forever hides realm identifiers, so identical guild names on separate realms of the same faction cannot be distinguished when the realm is hidden. No attempt is made to recover hidden realm IDs.

The previous unscoped saved ladders/history are copied once to the first verified GM guild with an empty scope, and retained at the old root as a backup. A non-GM's independent pre-sync data is also preserved in a local preSyncBackup when their first master copy arrives. It is not merged, and no other guild's data is sent. Unguilded characters have a separate personal sandbox.

## Guild synchronization (alpha)

* The actual guild master's online client is the **only authoritative writer**. The GM can continue changing the master copy if game messaging is temporarily unavailable. Raid Leaders, Lootmaster and other authorized officers submit an edit request, not a local edit. The GM's addon rechecks the sender's live guild roster rank and configured permissions before committing.
* Normal members can view the ladders, current positions, frozen players and synchronized permissions/award history without editing. The position of the window, selected list and PUG mode are local per client; one raid's PUG toggle does not change another raid's mode.
* A single increasing revision identifies each committed change. Requests based on an outdated revision are rejected; sync and retry, rather than automatically re-awarding. Each client only has one outstanding request at a time. No automatic promotion/failover or offline officer edits. Keep the GM online (even on a separate client) during raids.
* Automatic sync works in the background via the game's GUILD addon messages, not an external server. New/reconnecting clients receive a full master snapshot; ordinary changes use compact deltas. The Sync button (or /lootladder sync) requests a full refresh or publishes a full copy on the GM. The window shows Master/Synced/Cached, the revision and last update. Chat restrictions or a large initial transfer can delay synchronization. The addon does not report an officer's request as committed until the master confirms it.
* Missing, incomplete or out-of-order changes trigger a fresh snapshot. Older copies cannot overwrite newer revisions; same-revision conflicting copies pause sync. Do not restore old GM SavedVariables or transfer guild leadership until the successor has a verified current copy. Recovery from a divergent master or delegated authority is not implemented in this alpha.
* Protocol checks roster identity, rank, scope, revision, chunk boundaries, checksum and data schema. This is client-side coordination, not server-enforced security; a modified client with GM authority can alter the master. Only guild channels are used, not party/raid or public chat.
* Snapshot transfer is capped at 240 KB encoded, 151 ladders (one built-in and up to 150 additional ladders), 1,000 players per ladder, and 20,000 history records; in practice the byte cap can be reached much earlier. Very large histories need a future paginated/history-reconciliation protocol. The alpha reports oversize snapshots rather than silently truncating data.

## Master ladders and raid sessions

Every resolved guild or personal scope starts with a built-in **Master Ladder**, pinned as the first tab and selected by default for new users. It is protected from deletion even by the guild master; normal player management, awards, freeze and raid sessions still work. An existing ladder named Master Ladder is adopted in place (retaining ID, players, active raids and history); otherwise an empty permanent Master Ladder is added. Additional named ladders (for example Main Ladder T1 or Alt Ladder T1) remain intact and can also act as independent masters for raid sessions. Select it while in a raid and click **Start Raid**. Loot Ladder reads the requesting character's live raid roster, filters the master to matching names and displays them in master priority order. Enter the full Forever character name, including a space between first name and surname. Exact names take priority; unambiguous legacy compact/hyphenated formatting and unique bare-name realm-suffix matches are supported. The addon does not guess a missing surname from a first name alone. Stored entries and their order are not automatically rewritten. Raids of any size from 1 to 40 are supported. The addon scans occupied raid slots, skips unknown/empty placeholders and uses public unit names as a fallback. The reported group count is advisory; if it disagrees with detected names, the confirmation warns you and lists the names in chat. No usable roster names or no raid still blocks creation. Players not on the master are excluded and listed before confirmation; the addon does not automatically add PUGs or new guild members.

The session appears as a separate Raid # tab, showing the master name, session owner, award count and winners. Award Loot moves a charged player to the lowest unfrozen position on the raid session, not the master. Per-player Loot counts show who received awards. Session freeze is temporary and does not change master freeze state; a player already frozen on the master stays frozen in the raid. Each award is recorded immediately with the session and master IDs.

When the run ends, select the raid tab and click **End Raid / Merge**, then confirm. Only charged winners move down the current master ladder, in their last-win order. Non-winners (including people not in the raid) retain relative priority except that master-frozen slots remain fixed. Repeated wins record individual history entries but the merge does not duplicate records. The session closes; there is no second merge or destructive discard of an awarded session. A zero-award session can be merged without changing master order.

Multiple disjoint raid sessions may use the same master simultaneously. A character cannot be in two sessions of the same master. Direct edits, awards, freezes and deletion of a master are locked until all its open sessions have been merged; this avoids changes underneath an active session. Separate sessions merge in the order their End Raid operations are committed, so the last merged raid's winners end up below the earlier merged raid's winners (except frozen slots). Different master ladders remain independent.

Start Raid and End Raid require Award permission; session owners or the GM can operate a session. The GM's online authoritative client validates permissions, ownership, membership in the master, overlap and revision. The remote officer's roster is reported by their addon, not independently visible to the GM. Ordinary guild members see the live session and master data but cannot edit. Roster membership is fixed at start for this build (late arrivals cannot be added mid-session); finish/merge a session before starting another with a changed roster. Sessions persist in SavedVariables and are synchronized just like master ladders.

### Example

Master: A, B, C, D, E, F. Raid roster: B, D, F. If D receives loot, the raid ladder becomes B, F, D; the master remains A, B, C, D, E, F until the leader merges. After End Raid / Merge, the master is A, B, C, E, F, D.

## Manage ladders

New Ladder creates a named independent list. Select a ladder using the buttons along the top; Add Player appends a character. Award Loot asks for confirmation and rotates the recipient to the lowest unfrozen slot while other eligible positions advance. Frozen characters remain in their exact slots during awards, and cannot be awarded manually until unfrozen. X removes an individual after confirmation. Remove Ladder confirms permanent deletion of a selected additional list and its freeze data (never the built-in Master Ladder), selects another list if available, and preserves award history. Manual awards store the character, ladder, positions, time and the requesting character but do not identify or physically deliver an item.

If guild data is slow to arrive, the open window retries automatically. Refresh Guild Data and Refresh Ranks retry on demand. Use /lootladder raiddebug for detected raid names, count warnings, matched master entries and unmatched players (also works while viewing an active raid); /lootladder debug for membership, rank and sync status; /lootladder sync to request/publish a full refresh.

Optional commands: /lootladder new NAME, /lootladder add CHARACTER, /lootladder pug on, /lootladder pug off, /lootladder launcher, /lootladder sync, /lootladder raiddebug, /lootladder help. All modifying commands check permissions.

## Test with two or more accounts

1. Install 0.5.3-alpha on the GM and a normal guild member (and preferably a Raid Leader or Lootmaster).
2. On the GM, open Loot Ladder and verify the existing lists. Open Settings to review permissions; keep the character online.
3. On the member, open Loot Ladder, press Sync if needed, and wait for Synced. Compare ladder positions and freeze status.
4. GM creates a test ladder, adds test names, freezes a player, awards another, and removes the test ladder. Confirm every operation reaches the member.
5. Authorized leader tries a test award; confirm Pending/GM confirmation and verify the GM and member see the new order. Try revoking the rank permission. Regular members remain read-only.
6. Log a member out, make a change, log them back in and verify catch-up. Log the GM out and verify officers cannot edit cached ladders after the heartbeat expires.
7. Convert a group to raid, choose a master, Start Raid, verify master-filtered relative order and unlisted exclusions, award loot and check the master is unchanged. End Raid / Merge and check only winners rotate. Have a second officer test their own disjoint raid session while the GM stays online.
8. If it fails, use /lootladder debug on both clients and report the displayed guild/rank, revision/status, and any Lua errors.

## Next

Live raid-session and sync testing, dynamic attendance/late arrivals, delegated-authority and large-history recovery, item-specific loot tracking, audit UI, item eligibility and armor priority, mixed-group roll handling, offline item data importer (subject to source permissions), release packaging and support links.

Standalone regressions: `lua tests/regression.lua` and `lua tests/sync.lua` (multi-client sync test uses Lua 5.4 environments). No license selected yet.
