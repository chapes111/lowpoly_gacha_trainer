# Dungeon 1: The Mournbriar

Status: plan agreed 2026-12-23. **Stage 1 done** and accepted after its playtest; **stage 2 done** and accepted after its playtest; stage 3 is next, on `feature/dungeon-1`. Map id `mournbriar`.

## Goal
Larkhaven (Lv 18-20) is the end of the game today. The Mournbriar is the first dungeon: a Lv 20-22 forest maze, 15-20 minutes for a first clear, with four packs, a mini-boss and a boss whose attacks you can see coming. You bring three creatures and control one; the other two fight on their own by role. Real-time combat only, existing species, CC0 assets.

**Story:** the Hollow Queen's roots block the road east of Larkhaven. When Route 2 exists, finishing her quest opens Larkhaven's East Gate. Until then the gate stays closed.

## Before stage 1
1. **Character art stage 1 on `main`.** Only that stage, not the later ones. The main commit (609f7bd) is already there; its tuning commits (64b18d3, 555826a) are still only on `feature/character-art`. They touch `wild_mob.gd`, `target_ring.gd` and `larkhaven.py`, so merge them first, then bring `main` into the dungeon branch.
2. **Catching a species you own raises it to the caught level** (and keeps the +5% stats). Its own small change with its own smoke checks, because it affects the whole game. Why: only the active creature earns XP in the open world, and today a Lv 19 catch leaves your Lv 5 Reefclaw at Lv 5. With it, Larkhaven offers a full Lv 18-20 team: Reefclaw (tank), Thornstag (healer), Voltlynx or Cinderfox (damage).

## What the 3-creature mode does today
It works and has smoke tests (`_test_party_combat`), but nothing in the game turns it on.

| Works | Where |
|---|---|
| Three bodies follow you; in a fight you steer one | `world_combat.gd`, `creature_avatar.gd` |
| Z/X/C or a click on a party frame swaps control mid-fight | `world_combat.gd`, `combat_hud.gd` |
| Companions play their role and never pull | `companion_ai.gd`, `companion_driver.gd` |
| Threat per mob, Taunt, healing threat | `threat_table.gd`, `combat_rules.gd` |
| All standing creatures get full XP; the fight is lost when all three are down | `world_combat.gd` |
| Headless party fights for balancing | `combat_sim.gd` |

## What's missing
1. **Switching by map.** `party_size` is read once at startup, but the combat node and HUD stay loaded across maps.
2. **A fixed team.** After a fight, reserves replace fainted creatures.
3. **Finding a way round walls.** Followers, companions and mobs walk in straight lines. In a maze, followers get stuck until they snap to you at 25 m, chasing mobs give up after 3 s and heal to full, and a mob walking home has no stuck check at all.
4. **Walls that block.** Aggro, Tab targeting and abilities only check distance.
5. **Packs.** A camp holds 1-2 mobs of one species, only a pair partner joins, and everything respawns after 30 s.
6. **Mobs with a job.** There are no elites or bosses, and mobs can't heal each other.
7. **Attacks you can see coming.** No ground markers or area hits, and companions can't dodge.
8. **Dungeon rules.** A save made inside would load you there among fresh packs. Light and fog are the same for every map.

In a rough Python copy of `CombatSim` (everyone always in range), a Lv 20 tank/healer/damage trio beat 3-5 ordinary Lv 21 mobs with 93-95% HP left. Elites at x2 HP and damage took about 70 s, and three damage dealers lost to them. So the packs are elites. **All fight numbers here are estimates until stage 6.**

## Design

### Way in
- A new gate on Larkhaven's north edge, past the North Moor. It opens with "Thinning the Moor". The dungeon quest needs Lv 19; the gate has no level lock.
- The gate question shows the dungeon's level range and the three creatures you're bringing, with role and level. Fainted creatures and empty places are marked.
- The question on the way out says that leaving resets the dungeon.

### Layout
```
entrance camp (safe) -> pack 1 -> pack 2 -> Old Bramble -> pack 3 -> pack 4 -> The Hollow Queen
                                     \-> side path: chest
```
- All four packs are on the main path, because pack 4 combines what packs 2 and 3 teach.
- A 512 m map like Larkhaven, with the maze in the middle 260 m or so. Lanes about 12 m wide (9 m until the stage 2 playtest), two or three short dead ends.
- Fights happen in round, level clearings: 12-14 m radius for packs, 20 m for the Queen.
- Walls are 5 m earth banks, too steep to climb, with dense trees on top. The trees need no colliders, so only the banks affect the camera.
- One `walkable(x, z)` function in the map config drives the banks, the trees and the path grid, so they can't disagree.
- **Light and fog are part of the map:** dim and misty, with lanterns or glowing mushrooms along the main path, so the light shows the way. Markers must still read clearly in it.
- The minimap and the world map both show the maze.

### Fights (starting values)
| Fight | Job | Mobs | HP / damage | Aim |
|---|---|---|---|---|
| Pack 1 | Simple: learn to pull and hold a pack | 3 elites, Lv 20 | x1.5 / x1.5 | 45 s |
| Pack 2 | A healer to kill first | 3 elites, one heals the others | x1.5 / x1.5 | 60 s |
| Old Bramble | One marked attack | Thornstag, Lv 21, 1.8x size | x6 / x2.5 | 80 s |
| Pack 3 | Hits hard: Taunt, Guard and heals matter | 3 elites | x1.5 / x2.5 | 60 s |
| Pack 4 | Both: a healer and hard hitters | 4 elites, Lv 21 | x1.5-2 / x2 | 75 s |
| The Hollow Queen | Everything | Nyxara, Lv 22, 2.5x size | x5-6 / x1.3-1.5 | 3 min |

- The pack healer casts a visible 1.5 s heal on its weakest pack mate, on a cooldown, so killing it first pays off.
- **Bosses never heal themselves**, and nothing heals them. They can't give up a chase and heal mid-fight either. Only a wipe or leaving puts a boss back to full HP.

### Marked attacks
- Markers are **orange with a bright edge** (the target ring stays red). They fill while the attack charges and hit whoever stands inside when it lands.
- A marker **locks its place and direction when it appears**. The boss doesn't move or turn until it lands. One marked attack at a time.
- **Escape rule:** from the worst spot, a creature that reacts after 1 s and runs at normal speed (6.5 m/s) gets out in time.

| Attack | Shape | Worst way out | Needs | Charge |
|---|---|---|---|---|
| Old Bramble: *Bramble Charge* | Line, 3 x 14 m; he runs down it as it lands | 1.5 m | 1.3 s | 2.0 s |
| Queen: *Grave Sweep* | 90 degree cone, 10 m | 4.1 m | 1.7 s | 2.0 s |
| Queen: *Grasping Roots* | 3.5 m circle under each creature | 3.5 m, also when circles overlap | 1.6 s | 2.0 s |
| Queen: *Wail*, at 60% and 30% HP | The whole clearing except 5 m around her | 15 m | 3.4 s | **4.0 s** |

- **Wail recheck:** the old 3.0 s failed. It needs 3.4 s with her in the middle of the clearing and 6.5 s with her at the edge. So she now walks to the middle first, then the marker appears, and it charges for 4.0 s.
- These figures are for open ground. Circles are placed so the clearing's bank never closes the way out, and a smoke check tests the rule from points all over the clearing.
- A hit costs about 35-45% of max HP. Companions dodge about 0.5 s after the marker appears.

### Rules inside
- Your team is party slots 1-3, locked while inside. No reserves, no catching.
- After a won fight, fainted creatures get up at 25% HP; normal regen does the rest.
- When the Queen's fight starts, roots close the clearing and **the whole team, trainer included, is pulled inside**. It opens again when she falls or you wipe.
- A wipe costs the usual 20 tokens and returns you, healed, to the last clearing you beat, or to the entrance if you
  haven't beaten one (decided 2026-12-23; stage 4). Beaten packs and Old Bramble stay beaten.
- Leaving, or quitting the game, resets the dungeon. Loading puts you at the entrance. No save format change.

### Rewards
- **First clear:** the quest pays **150 tokens in total (3 summons)** and 3 Ultra Orbs, once. This is above the quest formula, so `QuestData` gets a bonus field and the smoke check on the formula allows for it.
- **XP:** x3 for Old Bramble, x6 for the Queen.
- **Repeat runs: at most 1.5x the tokens per minute of open-world fighting.** The game's economy report assumes one fight a minute, which is about 42 tokens a minute at Lv 19, so the cap is about 63.
  - The rewards first suggested (x3 and x6 tokens, elites at full pay) give about 94 a minute on a 12-minute run: 2.2x, over the cap.
  - Starting values instead: elites pay half tokens, Old Bramble x3, the Queen x4. That is about 700 tokens a run, or 59 a minute: 1.4x.
  - A 10-minute run would still be over (1.7x), so stage 7 sets the final values from measured times.
  - The chest holds potions only, and their sale value counts towards the cap.

## Stages (one session each)
Every stage ends with the CLAUDE.md checks (import, smoke test with new checks, web export if rendering changed) and a ROADMAP update. **Stop for a playtest after stages 1, 2, 5 and 7.**

### 1. Party mode: is it fun? (done)
- `WorldCombat.set_party_size()` when the map changes: 3 in a dungeon, else 1. The HUD shows the frames in use.
- Team lock, and getting up at 25%.
- F1 **"Test trio"**: a temporary Lv 20 Reefclaw, Thornstag and Voltlynx, with party mode on, on any map.
- F1 **"Test pack"**: three Lv 20 mobs at x2 HP and damage that attack together. This brings in the HP and damage part of `MobRank`.
- **No saving while either is in use.** The test runs on a copy of your save data, and `GameManager.save_game()`, the only place that writes the save, refuses until it ends. New Game and Wipe Save are off meanwhile. "End test" puts your own team, tokens, items and quests back; quitting also leaves your save as it was. The HUD shows "TEST: not saving".
- *Check:* 1 -> 3 -> 1 across travel; the open world is unchanged; the save file is byte-identical after a test with kills, travel, a wipe and losing window focus.
- **Playtest: is controlling one of three fun?** If not, rethink before building the map.

### 2. The maze map
- `tools/maps/mournbriar.py`: layout, banks (the existing `relief()` hook), entrance camp, gates both ways.
- Per-map light and fog in `generate_world.py`, lights along the main path, and explicit tree positions for `WorldScatter`.
- The new gate and level ground for it in `larkhaven.py`; rebake Larkhaven. The gate question with your team.
- In dungeons, `MapManager` remembers only the entrance for saves.
- *Check:* no slope you can climb out over; entrance to boss clearing on foot; web export.
- **Playtest: the look, the light, finding the way, and the camera in the lanes** (no mobs yet).

### 3. Finding the way
- New `scripts/map/walk_grid.gd`: an `AStarGrid2D` from `walkable()`, plus a "clear line" test. Maps without a grid keep today's straight lines.
- Followers, companions, chasing mobs and mobs going home use it only when the straight line is blocked. A mob stuck on its way home is put back there.
- Aggro, Tab targeting and abilities need a clear line.
- *Check:* the team follows through every lane without snapping; no aggro through banks; Route 1 and Larkhaven behave as before.

### 4. Packs
- `MobRank` gains size, rewards and "can't be caught".
- `SpawnCamp` gains a list of members (species, level, rank) and "never respawns"; `generate_camps.py` reads hand-placed `PACKS` from the config.
- `WildMob.partner` becomes a pack: pull one, get all.
- The pack healer. The four packs with their jobs.
- One elite in front of the chest (decided 2026-12-23).
- After a wipe you come back at the last clearing you beat (see "Rules inside").
- *Check:* killing the healer first is clearly faster in the sim; Route 1's camps are unchanged.

### 5. Markers and Old Bramble
- `BossAttackData` and `telegraph.gd`: line, cone, circle and "all but the middle". Flat meshes like `TargetRing`, because Decals don't work in the Compatibility renderer.
- Area hits, dodging in `CompanionDriver`, a boss frame with a cast bar, entries in `combat_warmup.gd`.
- *Check:* the marker matches the hit area; place and direction stay locked; the escape rule; companions get out; bosses never gain HP in a fight; web export.
- **Playtest: packs 1-4 and Old Bramble.**

### 6. The Hollow Queen and balance
- **Ask Shawn to confirm Nyxara first**, after the model check (`world_bench only=model_check`). Nyxara is summon-only today, and as a Shadow type she takes half damage from basic attacks.
- Her three attacks, walking to the middle for Wail, and the closing clearing.
- `CombatSim` learns ranks, pack healing and area hits (with a dodge chance). Tune at Lv 20, 21 and 22 with a Rare trio and a Common trio.
- *Check:* a Lv 20-21 Rare trio that dodges most hits usually wins; one that ignores the markers loses; nobody is left outside when the clearing closes.

### 7. Quest, rewards and finish
- The quest from Reeve Corvin with the story, the side-path chest, and one tip about markers. Reword Scout Tamsin's text and the East Gate's sign so the roots are what blocks the road.
- World map and minimap art for both maps, a `world_bench` phase for the boss fight, README, CREDITS, web size.
- **Show Shawn both numbers:** what the first clear pays, in summons, and repeat-run tokens per minute against open-world fighting, both measured.
- *Check:* wipe on purpose, quit and reload inside, leave and re-enter, turn in the quest; Route 1 is back to one creature.
- **Playtest: a full first clear**, timed against 15-20 minutes.

### Later, with Route 2
Larkhaven's East Gate loses its "closed" text and gets this quest as its unlock (`GateData.unlock_quest` already does this).

## Stage 2 notes (handoff for stage 3)

**Built** (map id `mournbriar`, `tools/maps/mournbriar.py`)
- Layout as designed, plus: the chest path is a loop that rejoins before Old Bramble; each clearing has a landmark in a
  bay outside its fighting circle; some crowns hang up to 2 m over the lanes; no mountain ring.
- Banks rise over 1.2 m (not 2), so the narrow Vs between lanes can't be walked up.
- One dim light (`LIGHT`, `MapLight`).
- `terrain.json` carries `walk` (2 m grid, for stage 3's path finding), `trees` and `layout`.
- World map framed on the maze (`MapData.view`, painted at 4 texels/m). The minimap render hides overhanging trees.
- Briar Gate at (-40, -246) on Larkhaven, unlocked by "Thinning the Moor". No camp or quest giver moved.
- Checks: walk grid and ground flood, jumping at Vs, banks and landmarks, props, gate, travel 1 -> 3 -> 1, save,
  light, world map. `world_bench only=dungeon` measures fps: about 85-90 in the densest views at 1920x1080 (M2 Pro,
  no creatures).

**Playtest (passed):** the look is good, dim is preferred, the camera is fine, and the lanes needed widening.

**Polish pass after it**
- **Lane width: 12 m** (`LANE_HALF = 6.0`; it was 9 m), chest nook radius 8 m. Trees, path lights, walk grid, minimap
  and world map are all built from it.
- One light (the dim one, `LIGHT`); the bright one and its F1 switch are gone.
- Banks: Terrain3D projection, one material up the slope, and the maze's ground casts no shadow (it striped itself).
- Banner: the map's name in the lanes; clearings are Fallen Giant, Still Pond, Standing Stones, Broken Cart, Hollow
  Stump, The Hollow Court (the Queen) and Hoard Nook (the chest).
- The Hollow Court: a huge dead tree with roots up the banks, a ring of pale mushrooms, violet light.
- Warmer, wider firelight at the camp; the sign's name is on its board; a darker, cooler minimap (`MINIMAP_GRADE`).
- The [E] prompt is cleared on every map change, on loading a save and after a wipe.

## Stage 1 notes

**What stage 1 changed** (commit `7e3a3d8`)
- `WorldCombat.apply_party_mode()` runs on `map_changed`: a `Kind.DUNGEON` map gives 3 creatures and a locked team (party slots 1-3, no reserves, order can't change). The fallen get up at 25% after a won fight, not if a mob got away.
- F1 "Test trio", "Test pack (x2)", "End test". `GameManager.test_mode` swaps in a copy of the save; `save_game()`, New Game and Wipe refuse.
- New `resources/mob_rank.gd` (HP and damage only). `WildMob.pack` and `MobSpawner.spawn_pack()` pull a group together.

**Shawn's decisions so far** (beyond the design above)
- Happy with stage 1 after the playtest (2026-12-23).
- Stage 1 was built from `main` with both "Before stage 1" items still open; they are to be merged before stage 2.

**Before stage 2** (done 2026-12-23, local `main` not pushed)
- Character art tuning (`64b18d3`, `555826a`) and the catch rule (`8dd97b8`) are merged into `main` and into this branch (953 checks, web export clean).

**Related requests, not part of this plan**
- Shared catch-up XP for resting party members (3+ levels below the fighter, Lv 5 to 15 in about 40 Larkhaven kills, numbers in `CombatConfig`, shown on screen, smoke tests), on `feature/catch-up-xp`. A short plan was given (`CATCH_UP_MIN_GAP = 3`, `CATCH_UP_SHARE = 0.72`); not yet approved or built.
- Music and ambience: CC0 links sent, waiting for Shawn to pick. `feature/audio` exists locally at `03bbdc2`, nothing added.

**Known problems and limits**
- "1 -> 3 -> 1 across travel" is only half checked: with no dungeon map yet, the smoke test uses a stand-in `MapData`. Check real travel in stage 2.
- The playtest log showed two "Texture with GL ID ... leaked" errors at shutdown. Not traced; may predate stage 1.
- In the same log the first health bar took 1.4 s to draw, before the combat warm-up had finished.
- Test pack mobs can be caught (stage 4 adds "can't be caught"). Its balance is not simulated (`CombatSim` learns ranks in stage 6).
- A team member that is already fainted on entry leaves its place empty, with no party frame until it gets up.

## Files
- **New:** `tools/maps/mournbriar.py`, `scripts/map/walk_grid.gd`, `scripts/combat/telegraph.gd`, `resources/mob_rank.gd`, `resources/boss_attack_data.gd`, and the generated map, area, quest and terrain files.
- **Changed most:** `scripts/combat/{world_combat,wild_mob,mob_spawner,companion_driver,creature_avatar,combat_sim,combat_warmup}.gd`, `scripts/ui/{combat_hud,debug_panel}.gd`, `scripts/map/{map_manager,travel_confirm}.gd`, `scripts/world/world_scatter.gd`, `autoload/game_manager.gd`, `resources/{map_data,spawn_camp,quest_data}.gd`, `tools/{generate_camps,generate_world,generate_quests}.py`, `tools/maps/larkhaven.py`, `tests/{smoke_test,world_bench}.gd`.

## Risks
- **Finding the way (stage 3)** touches every mob in the game. The smoke test must prove that maps without a grid behave as now.
- **The camera** may pull in close in tight spots. Lanes were widened to 12 m after stage 2's playtest.
- **Dim light** can hide markers and mobs. Check both again in stage 5.
