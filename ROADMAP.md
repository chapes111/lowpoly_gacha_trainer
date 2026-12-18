# Roadmap and test notes

Paste feedback here after each play session, then ask Claude to turn the top items into the next iteration.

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
- [ ] In the browser, a save from before onboarding opens with Continue and no tutorial UI (covered headless by
  the smoke test; easiest to confirm on the live site after merging)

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

## Feedback / next iteration
-

## Ideas backlog
- Village music loop (the slot exists: `assets/audio/music/village.ogg`; Settings then shows a Music slider)
- Higher-level zones (wild creatures top out at Lv 20, so levelling past ~30 is still slow)
- Daily token reward
- Day/night cycle and weather
- NPCs and quests in the tavern
- [x] Onboarding: start menu, tutorial goals, hint cards (scripts/onboarding/)
- [x] Shrine summon cinematic (scripts/gacha/summon_cinematic.gd)
- [x] Shop, inventory and economy pass: merchant, orb types, potions, Economy class (pull cost 50)
- [x] Data-driven wild zones: Goldmeadow Grass, Whisperwood, Thornreach (resources/zones/)
- [x] Creature XP and levelling (scripts/data/leveling.gd)
- [x] Real creature models in battle (SubViewport, scripts/battle/creature_view.gd)
- [x] Slot machine win animations and sound (3D reels, teasing, sparks, jackpot shower)
