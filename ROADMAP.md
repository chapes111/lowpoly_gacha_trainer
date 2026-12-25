# Roadmap and test notes

Paste feedback here after each play session, then ask Claude to turn the top items into the next iteration.

## Vision and priorities
The long-term direction; plans should follow it.
1. **Target look:** classic WoW: hand-painted, warm, rolling terrain. Free CC0 assets for now, never ripped assets.
2. **World scale:** grow toward a WoW-sized world, testing at about Elwynn Forest scale. Mobs roam the whole
   area; grass is for looks only.
3. **Platforms:** the web build is for easy sharing and testing only. It must not limit the final game's
   fidelity, size or tech. Game logic stays renderer-agnostic, and desktop builds are planned alongside web.
4. **Combat:** real-time and WoW-like. The creatures are the fighters; the trainer is the explorer.

## World structure
- **Maps:** the world is a chain of maps. Quest, NPC and quest-item ids carry the map id (`route1.<name>`,
  `QuestData.map_id`), so later maps add files without renaming anything.
- **Route 1 (today):** Goldmeadow Village, 14 themed areas (Lv 3-18) over about 1 km, six quest hubs plus the
  village, 18 quests in short chains that end at the east gate.
- **Larkhaven (built):** Town 2 through Route 1's East Gate, which opens after Warden Sol's "The Road East". A 512 m
  map: the town round a small cobbled square (inn, shop, shrine), three outskirt areas at Lv 18-20, three quests.
- **Next:** Route 2 east of Larkhaven. Its East Gate is closed ("Road closed, coming soon"); Scout Tamsin's "The
  Closed Road" is the hook.
- **Map screens:** each map is one `MapData` (`resources/maps/<map>.tres`: bounds, places, textures) plus its baked
  textures (`tools/bake_map.py`). The minimap and the world map draw whatever `MapData` they are given, so a new map
  adds those files, not UI code.
- **Map framework:** each map is a config module (`tools/maps/<id>.py`) that every generator reads with
  `--map <id>`, a scene (`scenes/maps/<id>.tscn`) and a `MapData`. The shell (`scenes/main.tscn`) holds the current
  map as its `Map` node; `MapManager` knows its rules (safe zones, town name, spawn point).

## Open items
Branch `feature/slot-shrine-juice` (3D slot reels, win sounds and glow are done; handoff 2026-12-17):
- [x] Make the lever and screen effects visible: the lever and lights now live in the slot UI; the world
  machine's lever gives a short pull when the UI opens (there is no `slot_machine.glb`; placeholders stay)
- [x] 3D reel symbols (text fallback), visual-only teasing, marquee/win light, CPUParticles sparks and jackpot
  coin shower (capped at 132), F1 reduced effects and "Next spin: jackpot"
- [x] Jackpot frame rate in the browser (2026-12-17, Safari, fresh tab): 60 fps with full and reduced effects,
  worst frame 17-20 ms. The first jackpot used to stall 121 ms on WebGL shader compiles; the reels now draw
  every effect once, invisibly, on the first open (`SlotReels3D._warm_up`)
- [x] Stop the hidden reel SubViewports from redrawing every frame (they now update only while the slot UI is open)
- [x] Test the web build in a browser (2026-12-17, Godot 4.7.2, Safari): sound was silent on the web because
  the SFX/Music buses were created at runtime; fixed by shipping `default_bus_layout.tres`
- [x] Plan the shrine summon cinematic

Branch `feature/summon-cinematic` (2026-12-17):
- [x] Camera takeover with input lock, skip (Esc/Space/click/button) and a watchdog; Player, HUD and menu hidden
- [x] Tier timelines from `resources/summon/*.tres` (Common 2 s, Rare 3 s, Epic 4.5 s, Legendary 7 s with a beam
  and title card), one soft flash at a time (at most ~3/s), particles capped at 140, at most 2 lights
- [x] Creature model reveal (cheer then idle), name plate (NEW!/Duplicate/PITY!), placeholder when no model
- [x] x10: 60% build-up, then up to 3 Epic/Legendary highlights, lowest tier first
- [x] "Skip cinematics" (shrine menu + F1) and reduced effects (shorter, no particles/shake, softer flash)
- [x] Legendary frame rate in the browser (2026-12-17, Safari): 60 fps with full and reduced effects, same as
  just before the pull. The one slow frame (41 ms) was the title card's first draw; the shrine's first open now
  draws its glyphs invisibly (`SummonCinematic.warm_up`). `SummonFX` lines also report the fps before the pull,
  when the worst frame happened and how many frames took over 34 ms; `-- --summon-bench` (windowed smoke test)
  compares the cinematic against normal play on the desktop

Branch `feature/onboarding` (2026-12-17):
- [x] Start menu (Continue / New Game with confirm / Settings / Controls) and Esc pause menu (Resume, Replay tutorial)
- [x] Settings panel on the same stores as F1 (one Volume slider; Music appears once a track ships), H = Controls
- [x] Six guided goals with tracker, Skip, gold beam markers (ring under reduced effects), chime, one-time reward
- [x] One-time hint cards (first battle, pity bar, faint, level-up, duplicate, Epic+ summon), held during cinematics
- [x] Old saves load with the tutorial finished and no hints; smoke test covers steps, soft-lock cases and menus
- [x] Tutorial played through in the browser (2026-12-17, local web build)
- [x] In the browser, an existing save opens with Continue and no tutorial UI (2026-12-17)

Branch `feature/combat-core`, slice 1: world combat core (2026-12-18):
- [x] Goldmeadow uses real-time combat (`WildZoneData.world_combat`); Whisperwood and Thornreach stay turn-based
- [x] Wild mobs: pooled, 6 per zone (8 max), aggro 9 m, 30 m leash, evade home with a full heal, 20 s respawn,
  village safe zone, frozen while a menu is open
- [x] The lead creature is possessed on engage (camera blend 0.4 s): auto-attack in range, 1-6 abilities with
  GCD, cooldowns, Focus and casts (moving cancels), Tab/Shift+Tab targeting, Esc clears the target
- [x] Kills and catches pay through the shared reward path; a fainted lead swaps to the next living member,
  none left is a whiteout; HP regen 2%/s out of combat; tutorial mob damage x0.7
- [x] Combat HUD (target and creature frames, hotbar with cooldown sweeps, cast bar), floating text pool,
  target ring; T throws the cheapest orb (2.5 s, T again or moving cancels)
- [x] Tutorial goal 5 and the first-battle tip explain the world-combat keys; F1 force encounter spawns a mob
- [x] Playtested in the browser (2026-12-18, local web build): Tab stays in the canvas, leash, orb, swap,
  whiteout, menu pause, Whisperwood still turn-based

Branch `feature/combat-polish` (2026-12-18):
- [x] Facing: swings, abilities and orb throws need the target in the front half (90 degrees, widened from 70
  after playtest); the swing waits, nothing is spent, 1.5 s rate-limited message, hotbar tint; turning never
  cancels a cast. Balance at 90% facing uptime: median time to kill 17.6 s, damage taken 22%/10 s
- [x] Red target ring: depth-tested disc + rim drawn through the grass (`TargetRing.RIM_IGNORES_DEPTH`),
  slow breathing off under Reduced effects
- [x] Overhead HP bars (billboard shader, no SubViewport): colour by HP, red border on the target, shown when
  near/hurt/fighting/targeted; shader pre-warmed behind the start menu
- [x] The first mob to hit you becomes your target when none is set
- [x] Playtested in the browser (2026-12-18): no stutter when the first bar appears (worst frame 22 ms after
  the warm-up), ring, bars and facing all fine

Branch `feature/terrain`, slice 1: real terrain (2026-12-18):
- [x] Terrain3D 1.1.0 behind `WorldTerrain`: 1 km of hills, village on a flat plateau, wild zones on real ground,
  2,000 trees and rocks with colliders, mountains outside the border, placeholder ground without the addon
- [x] Web export with extensions on, threads off; the deploy stops on addon errors or missing wasm files (tested in
  the CI image); Godot and Terrain3D versions pinned
- [x] First-fight stall in browsers gone: `CombatWarmup` draws the ring, labels, HUD and creatures behind the start menu,
  4 s cap. Worst fight frame: Chromium 394 -> about 39 ms (one run of ten had 67 ms), Firefox 118 -> 28 ms;
  start-up cost about 2 s and 1 s
- [x] Light separation between fighting mobs, so a pack spreads around its target
- [x] Playtest in Safari on the laptop (2026-12-18): no stutter, collisions fine, but the ground was invisible:
  Terrain3D's shader exceeded the 16 KB uniform block of Apple GPUs. Fixed in the bake (region map packed)
- [x] Ground confirmed visible in Safari (2026-12-19, local web build on the Mac): the packed region map fixed it

Branch `feature/party-combat`: one creature in the open world, themed areas (waiting for a playtest):
- [x] Tank, healer and damage roles, ability kits with unlock levels (no save change), Taunt, Guard, Heal, Renew, Burst
- [x] 3-creature party with threat, companions and party frames: built, off in the open world
  (`CombatConfig.ACTIVE_PARTY_SIZE` 1), kept for dungeons
- [x] Every press of an ability acts or says why not; the GCD sweeps over every slot; F1 "Log ability presses"
- [x] One active creature: Z/X/C or the party screen out of combat, the next one steps in on a faint
- [x] Every role fine alone at Lv 5-15 (median fight: damage 18 s, tank 21 s, healer 24 s); party screen shows role
  and ability details
- [x] 14 areas with 291 spawn camps about 30 m apart, all with world combat; camps wake near the player
- [x] macOS and Windows export presets; the web deploy starts only by hand
- [x] Desktop at 1080p with 37-40 mobs out: 90-100 fps while running, 100+ fighting, no frame over 34 ms except one
  of 37-39 ms right after a teleport (a body's first move after a long jump was the cause of 25-65 ms hitches)
- [x] Reefclaw tuned for solo play: Tackle at Lv 1 and attack 88 / defence 62 (was 68 / 75); alone it takes
  19.6 / 21.1 / 22.6 s at Lv 5 / 10 / 15 (tank band 18-26 s, checked by the smoke test)
- [x] README and ROADMAP pass
- [ ] Playtest the areas on the desktop build: spacing, aggro radius (8 m; Classic is about 18 m), mob density

Branch `feature/look-pass-1`, slice 2: look pass 1:
- [x] Exposure (2a): sunlit plaza 98% -> 73% bright, no near-white; grass hue 58 -> 73 degrees. The target is 80-140:
  the ground photo is yellowish and distant hills still take on the tan fog (55-59), so (2b) and (2d) finish it
- [x] Exposure approved from the screenshots in `docs/look-pass-1` (2026-12-18)
- [x] Palette and painted ground (2b): CC0 hand-painted grass, dirt, rock and plaza paving, graded to one palette;
  Terrain3D detiling and macro variation plus a baked tint (lush valleys, golden hilltops). Grass hue now 82-88
- [x] Trees and rocks (2c): natural colours from the manifest (`colors`), 46 groves with clearings, pines, rock clusters
- [x] Sky and fog (2d): blue sky to a warm horizon, light distance fog, low fog in the valleys
- [x] Nameplates (2e): in a crowd only the target and hurt mobs keep their names; fighting mobs show just a bar
- [x] Measured: 50 fps in Chromium and Firefox (monitor limit), 230+ on desktop. Worst first-fight frame 27-40 ms in
  Chromium (5 runs) and 28-31 ms in Firefox (4 of 5 runs, one had 80 ms). World load in Chromium 17.0 -> 18.2 s
- [x] Playtest in Safari (2026-12-19): ground, textures, colours and groves look good; the first fight is smooth;
  in a pack only the target's name shows, and a name stays once its mob is hurt or the pack thins out (as designed)

Branch `feature/quests`: quests and quest givers on Route 1 (2026-12-20):
- [x] Quest data (`QuestData`, `ObjectiveData`, `NpcData`), save fields (version unchanged), pure `QuestRules`;
  world kills and catches carry species, level, area and camp
- [x] Kill, collect (quest-item drops), catch, visit and talk objectives, counted only inside their area;
  rewards paid once at turn-in; abandon with confirm; quest items never sold or used
- [x] Nine quest givers (5 Quaternius character models, capsule placeholders) with "!"/"?" markers within 40 m,
  idle animation only within 60 m (all nine animating cost Galewatch 90 -> 60 fps; now 87)
- [x] Quest dialog, quest log (L), HUD tracker for up to 5 quests (folds to one line each when space runs out),
  gold beam to the focused objective, tutorial hand-off to Elder Maren, two one-time tips (old saves too)
- [x] HUD checked at 1080p and 720p with a tutorial goal and five quests: the key-hint line no longer sits under
  the hotbar and creature frame
- [x] 18 quests and six hubs from `tools/generate_quests.py`; rewards from formulas (quests add 25% to the tokens of
  the same time's kills, XP = 5 same-level kills, now 1: see `feature/xp-pacing`); F1 economy and level-pacing reports
- [x] Level pacing: no quest needs extra grinding to reach its minimum level
- [x] Playtested on the desktop (2026-12-20): everything worked
- [x] Decide quest XP pacing (retuned on `feature/xp-pacing`): doing every quest in order ends around Lv 21, so the last quests arrive 2-3 levels
  under the creature (Thornreach, recommended Lv 17, is reached at Lv 20). Options: less quest XP, higher area
  levels, or keep it

Branch `fix/teleport-warnings` (2026-12-21):
- [x] Long teleports (F1) and whiteouts printed "Vector3 cannot be normalized" by the thousand: for one physics step
  after a long jump a body's collision box spans the whole jump, and its first move tested the terrain all along
  it. The trainer and its creature now stand still for 2 physics ticks after a teleport, respawn or snap (as mobs
  already did after spawning); a smoke check counts engine warnings over 14 quick teleports and a whiteout

Branch `feature/maps` (2026-12-21):
- [x] `MapData` / `MapPoi` per map, `MapMath` coordinates (tested), Route 1's map data from `tools/generate_quests.py`
- [x] Baked map textures (`tools/bake_map.py`, `--check`)
- [x] HUD minimap: north up or rotating, 4 zoom steps (`-` / `=`, rim buttons), Show minimap setting, quest marks,
  village / hub / gate icons, rim arrow to the goal or waypoint, area name; no per-frame allocations
- [x] World map (M): fog of war, area labels without overlaps at 1280x720 and 1920x1080 (names only where needed),
  tooltips for areas and for the village, hubs and gate (their quest givers), objective ring, title cartouche,
  compass rose, right-click waypoint on the gold beam; mute moves to Shift+M
- [x] Discovery of hubs and the gate within 40 m, saved in `SaveData.discovered_pois` (old saves load unchanged);
  F1 reveal map / reset map discovery; one-time map tip after the tutorial (old saves too)
- [x] Playtest 1 (2026-12-21): all worked; feedback: map art read as a blurred heightmap, hubs and village needed
  their own icons and tooltips, the gate needed a marker. Icons, tooltips and the gate marker are done
- [x] Map art (picked 2026-12-21): the painted bake for the world map, the orthographic render for the minimap;
  `MapData` has a texture for each. The render hides the mountain backdrop (it showed as grey slivers along the
  edge) and is lifted in brightness and saturation. Lossless WebP masters, imported as lossy WebP (0.9 world map,
  0.85 minimap): no visible loss against the PNGs, about 1 MB in the pck for both

Branch `feature/xp-pacing` (2026-12-21):
- [x] WoW-style XP falloff for kills and catches by level difference (`CombatConfig.xp_level_share`): full XP down
  to 2 levels under the earning creature, 70% at 3 under, 40% at 4, 10% from 5 under; each participant gets its
  own share; the pacing report applies it
- [x] Quest XP retune: 1 same-level kill per quest (was 5). Doing only the quests in chain order now arrives at the
  recommended level or 1-2 over (was 2-4 over) and ends at Lv 17, under the top area level of 18 (was 21). The 1-under target
  is out of reach through quest XP alone: with no quest XP at all the quests' own kills still arrive at the
  recommended level
- [ ] Pacing: revisit after a full playthrough; next lever is a steeper XP curve.

Branch `feature/map-framework` (2026-12-21):
- [x] Stage 1, map framework (no behaviour change): per-map config `tools/maps/route1.py` (the data moved out of
  `generate_quests.py`, `generate_camps.py`, `generate_heightmap.py` and `generate_world.py`), shared kit
  `tools/worldkit.py`, every generator and both bakers take `--map <id>`; `scenes/main.tscn` is now the shell and
  Route 1 is `scenes/maps/route1.tscn`; `MapData` carries kind, town name, scene, terrain, spawn, safe zones and
  scatter rules; `MapManager`/`MapRoot`; `CreatureDB` filters areas and NPCs by map. Regenerated Route 1 is
  identical (heightmap, camps, quests, all 1,816 world nodes, world map pixels); Galewatch bench 91 -> 95 fps (noise)
- [x] Stage 2, gates to a stub flat Larkhaven: `GateData` in each map's `MapData` (from the config's `GATES`), `Gate`
  triggers with arches and barriers in the map scenes, "Travel to X?" confirm (`TravelConfirm`), refusals (in combat,
  locked until "The Road East" (`EAST_GATE_UNLOCK_QUEST`), closed), `MapManager.travel()` (fade, threaded load, free,
  add, warm frames; logs `MAP a->b N ms`), per-map camp timers in session memory, whiteout at the current map's
  spawn, gate tooltips with the destination's level band, F1 "Open all gates" and "Travel" to a map. Windowed travel
  1.4 s there, 1.7 s back (target 2.0 s). Playtest 1: F1 gained "Knock out now", "Slow camp respawns" (x10) and a
  Force encounter that works on maps without camps (camps refill after 30 s, faster than a round trip).
- [x] Stage 3: Larkhaven content (town, outskirts Lv 18-20, 3 quests, map art)
  - [x] 3a, terrain and town: own 512 m heightmap and Terrain3D ground (a basin, a sunken road, level gates), the
    Sleeping Lark inn (Innkeeper Mabry heals: `Healer`), named places (`MapData.place_at`: Eastwatch Post, West/East
    Road), gate names carved on the beam and the closed sign on top, F1 panel in a scroll box.
  - [x] 3a revision after the look review: the square half the size, rounded with a wobbling rim, a curb and long
    grass, the road breaking up into its cobbles (`scripts/world/plaza.gdshader`); town relief (`relief()`: the square
    sits a little low, the inn on a terrace up four steps, gently rolling ground, steps to the south lane); stalls
    with awnings, a notice board, benches, planters, a tree, hay, lantern posts; houses of four kinds (`cottage`:
    two-story, porch, lean-to, plain; one or two chimneys, jittered, window boxes) with fenced gardens; the inn's
    hanging sign, lit windows, rug, hanging lanterns and bottle shelves. Solid ceilings in both inns (the camera
    stays inside) and room volumes (`IndoorArea`: the trainer's name hides indoors); nameplates clamp their size on
    screen (`NameplateLabel`). The gate prefetch is gone (it saved nothing: the load already hid under the fade);
    a "Travelling to X..." card shows during the fade. Terrain3D collision around the camera is the default for new
    maps (docs/spikes/terrain.md, item 5; Route 1 keeps whole-map collision).
  - [x] 3b: the outskirts (North Moor, South Fen, East Scrub; Lv 18-20, Route 1's strongest species, 21 camps), three
    givers (Gatewarden Ilse at the west gate, Reeve Corvin on the square, Scout Tamsin at the east gate) and three
    quests: "Across the Mended Bridge" (talk, needs `route1.road_east`), "Thinning the Moor" (6 Thornstags), "The
    Closed Road" (walk the East Scrub and the South Fen: every area has a quest). Pacing report gains "arriving
    right after The Road East" (Lv 16: 12 extra kills before Thinning the Moor, under the 15 flag). `new_map` tip
    on the first arrival in a map other than Route 1. Prerequisites may name another map's quest.
  - [x] Map art for Larkhaven (`bake_map.py --map larkhaven`, its shaped square from `rim_point`; ortho minimap),
    baked last after stage 4
- [x] Stage 4: the save keeps the map, the spot and the facing (`current_map`, `map_position`, `map_yaw`,
  `has_map_position`; version 1, old saves start at Route 1's spawn), written from the last spot out of combat
  (`MapManager.remember`, never mid-fight), on travel, whiteout and the usual autosaves; boot loads the saved map
  behind the start menu (`MapManager.boot_from_save`, `load_initial`); a 3 s load grace (`CombatConfig.LOAD_GRACE`:
  nearby mobs don't aggro on their own); New Game anywhere boots into Route 1. A goal on another map points the beam
  and the world map's ring at the gate towards it (`MapManager.gate_toward`), and its text names the map
  ("Talk to Reeve Corvin (Larkhaven)"). F1's spawn table lists the current map. README, CLAUDE.md (per-map map art).
  Playtest pending.

### Character art pass 1 (branch `feature/character-art`, plan approved 2026-12-23)
- [x] Stage 0: audit (screenshots in `build/screenshots/art_audit/`).
- [x] Stage 1: the shared painted look, no mesh changes. `scripts/fx/painted_core.gdshaderinc` (albedo x baked
  vertex AO x a subtle object-space painted detail, a soft banded light ramp with cool shadows, a warm rim, no
  specular; hit flash and status tint as instance uniforms) with one- and two-sided shaders and an inverted-hull
  outline (`painted_outline.gdshader`, smoothed normals, fades out by 25 m). AO and smoothed normals are baked at
  import by `tools/import/character_ao.gd` (the glTFs' import script; source files untouched, no Blender).
  `PaintedLook` paints every character: ModelSlot entries with `"painted": true` (trainer at 512 px detail, NPCs)
  and every `CreatureModel.instance_fitted` creature; Guard / Burst / Renew tint, hits flash. A shadowless
  CharacterLight on the camera rig lights only the characters layer. `tools/gen_painted_textures.py` (7 tileable
  presets, 256 and 512 px, `--check`). Settings > Outlines (off by default), F1 > Painted look (A/B).
  CreatureData `model_scale`, `plate_height` (replaces the fixed 1.9 m HP bar and nameplate) and `paint_preset`,
  set for all 15 species in `tools/generate_content.py`. Bench `only=paint_ab` (A/B shots) and `only=crowd` (40
  mobs).
- [x] Stage 1 tuning pass (2026-12-23, after the A/B review): lit band and fill lowered so sunlit parts keep their hue
  (`tools/look_check.py`: under 5 % of a model's pixels clipped); painted detail darkens half as much, with broader,
  softer strokes (scale kept); eyes, noses, teeth and claws clean (atlas columns 0-1 on creatures, material names on
  characters), eye whites with one painted highlight; natural skin tones for the trainer (manifest `skin`) and every
  NPC (`NpcData.skin_tone` from `maplib.skin_tone`), the characters' eyes painted dark; outlines along the vertex
  normal (the baked TANGENT copy pushed the hull sideways), still off by default. Older issues: the target ring lies
  just above the ground and is depth-tested; creature nameplates and the goal label are limited on screen and the
  label keeps clear of the zone banner; HP bars 0.22 m over each species' head; the zone name updates right after a
  teleport or whiteout; the leak check waits for deferred frees. Bench `only=lookfix` (masked shots, species
  heights) and `only=model_check`. Review pending.
- [ ] Stage 2: trainer and NPCs (pack comparison with the upgraded Elf as baseline, shared rig and AnimationTree,
  outfits, faces, NPC looks from data). Review.
- [ ] Stage 3: creature spec, Pebblepup options, pilot of 3 with LODs. Review.
- [ ] Stage 4: roll-out plan for the other 12 species (with a species/model mismatch audit).

Branch `feature/catch-up-xp`:
- [x] Catching an owned species at a higher level raises yours to it (+5% kept; summons don't change levels)

### Dungeon 1: The Mournbriar (`docs/plans/dungeon-1.md`)
- [x] Stage 1: party mode by map (3 in a dungeon, else 1), locked team, getting up at 25%, F1 test trio and test pack
  with no saving. Playtest passed 2026-12-23. Handoff notes are in the plan.
- [x] Stage 2: the maze map `mournbriar` (chest loop, a landmark per clearing, banks and forest, a dim light), the Briar Gate north of Larkhaven, the team in the gate question, entrance-only saves. No creatures yet.
  Playtest passed; lanes widened to 12 m, then a polish pass (one dim light, banks,
  clearing names, the Hollow Court, firelight, minimap).
- [ ] Stages 3-7: see the plan.

## Test checklist
Slots, shrine, battle, party, levelling, zones and the shop are re-checked automatically by `tests/smoke_test.tscn`; the rest were verified by hand (2026-12-17).
- [x] Walk, jump, orbit (RMB/LMB), zoom; camera does not clip through the tavern walls
- [x] Slots: spin at every bet, win/loss messages, tokens update, can't close mid-spin
- [x] Shrine: x1 and x10 pulls, pity bar, pity guarantee (debug: set pity 49), duplicates +5%
- [x] Tall grass: encounters roughly every 15-25 steps, cooldown after battle (retired: grass is only for looks now)
- [x] Battle: moves, switch, orb catch, flee, forced switch, whiteout
- [x] Party: reorder, swap with storage, make lead, order used in next battle, persists after reload (desktop + web)
- [x] Save: close the tab, reopen, tokens/roster/pity persist
- [x] Web build: loads, click locks the pointer (mouse look), Esc releases cursor, sound plays, no console errors
  (harmless: `WEBGL_polygon_mode` warning; Safari's pointer-lock "window to have focus" error after clicking back from DevTools)
- [x] Levelling: win/capture XP, bar animates, multi-level, max level, old save loads, XP persists (desktop + web)
- [x] Zones: each spawns its own species/levels, banner + toast when moving between areas and back to town, signs readable (desktop + web)
- [ ] Areas (desktop): camps with their own species and levels, banner + toast per area, signs, tutorial marker to Goldmeadow
- [x] Shop & items: buy/sell, HUD counts, orb types in battle, items heal/revive and cost the turn, 0-orb hint, persists (desktop + web)
- [x] World combat (Goldmeadow): Tab targeting, abilities, auto-attack, leash/evade, orb throw, party swap, whiteout, pause (desktop + web)
- [x] Combat polish: facing (front half), target ring through grass, overhead HP bars (desktop + web)
- [x] Quests (desktop): markers, accept, progress, turn-in, quest log, tracker, beam, tips, hub teleports
- [x] Maps (desktop, 2026-12-21): minimap, world map, discovery, waypoint, M / Shift+M

## Feedback / next iteration
-

## Ideas backlog
- More quest types: repeatable or daily quests, reward choices, dungeon-clear objectives (`ObjectiveData.Type`
  leaves room for them)
- Dungeons: 3-creature party mode (`WorldCombat.party_size` 3, threat, companions and party frames are built and
  off). Needs its own balance: roles are tuned for solo play and the trio is far too safe in the open world
- Decide the start level of summoned creatures: today every summon starts at Lv 5 whatever its tier, while the
  areas go up to Lv 18. Options: start by tier (e.g. Common 5, Rare 8, Epic 12, Legendary 15), at the active
  creature's level, or keep Lv 5 and let XP do it. It changes the economy and how soon far areas open up
- The trainer's own action bar
- Higher-level areas (wild creatures top out at Lv 18, so levelling past ~25 is still slow)
- Shorter first world load: Chromium takes about 18 s, nearly all shader compiling (each material option
  combination adds a program)
- Village music loop (the slot exists: `assets/audio/music/village.ogg`; Settings then shows a Music slider)
- Daily token reward
- Day/night cycle and weather
- Keep turn-based battle only as an optional mini-game (low priority; reachable from F1 today)

## Done from the backlog
World map and minimap (Route 1); quests and quest givers (Route 1); onboarding; world combat core; creature roles, threat and the party; all areas on real-time combat; mobs roaming the
whole map in themed areas and spawn camps; mob names within 45 m only; shrine summon cinematic; shop, inventory and
economy; data-driven wild zones; creature XP and levelling; creature models in battle; slot machine effects.
