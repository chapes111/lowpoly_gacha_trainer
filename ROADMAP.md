# Roadmap and test notes

Paste feedback here after each play session, then ask Claude to turn the top items into the next iteration.

## Test checklist
Slots, shrine, battle, party, levelling, zones and the shop are re-checked automatically by `tests/smoke_test.tscn`; the rest were verified by hand (2026-12-17).
- [x] Walk, jump, orbit (RMB/LMB), zoom; camera does not clip through the tavern walls
- [x] Slots: spin at every bet, win/loss messages, tokens update, can't close mid-spin
- [x] Shrine: x1 and x10 pulls, pity bar, pity guarantee (debug: set pity 49), duplicates +5%
- [x] Tall grass: encounters roughly every 15-25 steps, cooldown after battle
- [x] Battle: moves, switch, orb catch, flee, forced switch, whiteout
- [x] Party: reorder, swap with storage, make lead, order used in next battle, persists after reload (desktop + web)
- [x] Save: close the tab, reopen, tokens/roster/pity persist
- [x] Web build: loads, click locks the pointer (mouse look), Esc releases cursor, no console errors
- [x] Levelling: win/capture XP, bar animates, multi-level, max level, old save loads, XP persists (desktop + web)
- [x] Zones: each spawns its own species/levels, banner + toast when moving between areas and back to town, signs readable (desktop + web)
- [x] Shop & items: buy/sell, HUD counts, orb types in battle, items heal/revive and cost the turn, 0-orb hint, persists (desktop + web)

## Feedback / next iteration
-

## Ideas backlog
- Higher-level zones (wild creatures top out at Lv 20, so levelling past ~30 is still slow)
- Daily token reward
- Slot machine win animations and sound; shrine summon cinematic
- Day/night cycle and weather
- NPCs and quests in the tavern
- [x] Shop, inventory and economy pass: merchant, orb types, potions, Economy class (pull cost 50)
- [x] Data-driven wild zones: Goldmeadow Grass, Whisperwood, Thornreach (resources/zones/)
- [x] Creature XP and levelling (scripts/data/leveling.gd)
- [x] Real creature models in battle (SubViewport, scripts/battle/creature_view.gd)
