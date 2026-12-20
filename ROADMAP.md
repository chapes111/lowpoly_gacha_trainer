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
- [ ] Playtest, then tune (Reefclaw alone is slow: 36-40 s)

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

## Test checklist
Slots, shrine, battle, party, levelling, zones and the shop are re-checked automatically by `tests/smoke_test.tscn`; the rest were verified by hand (2026-12-17).
- [x] Walk, jump, orbit (RMB/LMB), zoom; camera does not clip through the tavern walls
- [x] Slots: spin at every bet, win/loss messages, tokens update, can't close mid-spin
- [x] Shrine: x1 and x10 pulls, pity bar, pity guarantee (debug: set pity 49), duplicates +5%
- [x] Tall grass: encounters roughly every 15-25 steps, cooldown after battle
- [x] Battle: moves, switch, orb catch, flee, forced switch, whiteout
- [x] Party: reorder, swap with storage, make lead, order used in next battle, persists after reload (desktop + web)
- [x] Save: close the tab, reopen, tokens/roster/pity persist
- [x] Web build: loads, click locks the pointer (mouse look), Esc releases cursor, sound plays, no console errors
  (harmless: `WEBGL_polygon_mode` warning; Safari's pointer-lock "window to have focus" error after clicking back from DevTools)
- [x] Levelling: win/capture XP, bar animates, multi-level, max level, old save loads, XP persists (desktop + web)
- [x] Zones: each spawns its own species/levels, banner + toast when moving between areas and back to town, signs readable (desktop + web)
- [x] Shop & items: buy/sell, HUD counts, orb types in battle, items heal/revive and cost the turn, 0-orb hint, persists (desktop + web)
- [x] World combat (Goldmeadow): Tab targeting, abilities, auto-attack, leash/evade, orb throw, party swap, whiteout, pause (desktop + web)
- [x] Combat polish: facing (front half), target ring through grass, overhead HP bars (desktop + web)

## Feedback / next iteration
-

## Ideas backlog
- [x] Mob names show within 45 m only
- Shorter first world load: Chromium takes about 18 s, nearly all shader compiling (each material option
  combination adds a program)
- [x] Mobs roam the whole map: themed areas and spawn camps (resources/areas/)
- Dungeons: 3-creature party mode (`WorldCombat.party_size` 3; needs its own balance, the trio is too safe)
- Quests that point at one area (`area_entered`, area and camp ids)
- Village music loop (the slot exists: `assets/audio/music/village.ogg`; Settings then shows a Music slider)
- Higher-level zones (wild creatures top out at Lv 20, so levelling past ~30 is still slow)
- Daily token reward
- Day/night cycle and weather
- NPCs and quests in the tavern
- [x] Onboarding: start menu, tutorial goals, hint cards (scripts/onboarding/)
- [x] World combat core, slice 1 (scripts/combat/)
- [x] Creature roles, threat and fighting with the party
- The trainer's own action bar
- [x] All areas use real-time world combat
- Keep turn-based battle only as an optional mini-game (low priority)
- [x] Shrine summon cinematic (scripts/gacha/summon_cinematic.gd)
- [x] Shop, inventory and economy pass: merchant, orb types, potions, Economy class (pull cost 50)
- [x] Data-driven wild zones: Goldmeadow Grass, Whisperwood, Thornreach (resources/zones/)
- [x] Creature XP and levelling (scripts/data/leveling.gd)
- [x] Real creature models in battle (SubViewport, scripts/battle/creature_view.gd)
- [x] Slot machine win animations and sound (3D reels, teasing, sparks, jackpot shower)
