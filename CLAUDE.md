# Lowpoly Gacha Trainer: rules for Claude

Godot 4.7.2 (GDScript, Compatibility renderer), made for the desktop, with a web build for sharing. README.md has the layout and controls.
Live build: https://chapes111.github.io/lowpoly_gacha_trainer/. It is published only by starting the "Deploy Web Build"
workflow by hand; a push or merge to `main` publishes nothing.

## Vision and priorities
Follow these in every plan, and say so when a request or an existing system conflicts with them.
1. **Target look:** classic WoW: hand-painted, warm, rolling terrain. Use free CC0 or permissively licensed assets for now, with original names and designs, never ripped
   assets (from WoW or any other game).
2. **World scale:** grow toward a WoW-sized world; test at about Elwynn Forest scale. Mobs roam the whole area;
   grass is for looks only, so don't tie spawns or encounters to it in new work.
3. **Desktop first.** Design, spacing, mob counts and fps goals are for the desktop build (macOS and Windows
   presets). The web build is for easy sharing only: it has to export without errors, within the size budget below. Never cut or
   shrink a feature for it.
4. **Combat is real-time and WoW-like.** Creatures are the fighters, the trainer is the explorer. One creature
   fights at a time in the open world; the 3-creature party is for dungeons. Don't extend the old turn-based battle.

## Before saying a change is done
1. Import and run the smoke test headless. Fix every `SCRIPT ERROR`, `ERROR`, `WARNING` and `FAIL` it prints:
   ```
   mkdir -p build
   godot --headless --import > build/import.log 2>&1; echo "exit $?"
   grep -E -A2 "ERROR|WARNING|FAIL" build/import.log | head -40
   godot --headless res://tests/smoke_test.tscn > build/smoke.log 2>&1; echo "exit $?"
   grep -E -A2 "ERROR|WARNING|FAIL" build/smoke.log | head -40
   tail -n 3 build/smoke.log      # must end "SMOKE TEST PASSED", exit 0
   ```
   For a stricter pass, create `override.cfg` containing `[debug]` and
   `gdscript/warnings/treat_warnings_as_errors=true`, rerun, then delete `override.cfg`.
2. When a change adds a system, add checks for it to `tests/smoke_test.gd`.
3. **Anything touching rendering** (models, materials, shaders, lights, environment, viewports, textures,
   post-processing, project rendering settings) also needs a web export. The browser build (WebGL 2,
   Compatibility renderer, single-threaded) has limits the desktop doesn't have:
   ```
   mkdir -p build/web
   godot --headless --export-release "Web" build/web/index.html > build/export.log 2>&1; echo "exit $?"
   grep -E -A2 "ERROR|WARNING|FAIL" build/export.log | head -40
   ls -la build/web/index.pck          # game data: keep under about 30 MB
   ```
   The export must finish without errors. To try it in a browser, run `python3 tools/serve_web.py` and open
   http://localhost:8060. `build/` is git-ignored.
4. Update `ROADMAP.md`: tick finished items and move done backlog ideas out of the backlog. Update `CREDITS.md`
   whenever an asset from a new source is added.

## Standing rules
- **Placeholders must keep working.** Every model goes through `assets/asset_manifest.json` and a `ModelSlot`.
  Things with collision keep a primitive placeholder and their collider. The game must run with any model
  file deleted. Don't hard-code model paths in scripts.
- **Pinned versions:** Godot 4.7.2 and Terrain3D 1.1.0. Don't upgrade either without asking. Game code uses
  `WorldTerrain` for ground height and never calls the addon; only `scripts/world/terrain3d_backend.gd` does.
- **New effects shown in a fight** go into `scripts/combat/combat_warmup.gd`, or their first use stalls the browser.
- **Web size budget:** `index.pck` stays under about 30 MB. The Godot engine file (`index.wasm` plus
  `index.side.wasm`, about 46 MB)
  is fixed and not counted. Prefer glTF/GLB with shared atlases, downscale textures to 1024 px or less,
  and copy only the files actually used from `~/game-assets`. If `index.pck` would pass 30 MB, report it and ask
  the user. Don't cut or shrink a feature.
- **Spawn camps are generated** by `tools/generate_camps.py` into `resources/areas/`. Hand-edit a camp only together
  with `locked = true`, or the next run undoes it.
- **Scenes are generated** by `tools/generate_world.py`: `scenes/main.tscn` (the shell) and `scenes/maps/<id>.tscn`
  (one per map). Change the generator, the map's config (`tools/maps/<id>.py`) or the kit (`tools/worldkit.py`) and
  rerun it (`python3 tools/generate_world.py --map <id>`), after `tools/generate_heightmap.py --map <id>` and
  `godot --headless res://tools/bake_terrain3d.tscn -- map=<id>` if the ground changed. Don't hand-edit these
  scenes, because the next regeneration would undo it.
- **Maps are data.** Everything about a map lives in its config, `tools/maps/<id>.py`, and in the `MapData` that
  `tools/generate_quests.py --map <id>` writes from it. Game code asks `MapManager.current()` (safe zones, town name,
  spawn point) and filters `CreatureDB` by map; never hard-code a map's coordinates or names in scripts. Route 1's
  area and camp ids are unprefixed; every other map prefixes all of its ids with `<id>.`.
- **The map textures are baked** per map by `tools/bake_map.py --map <id>` (needs numpy and Pillow):
  `assets/map/<id>.webp` (world map, painted, with its `<id>.json`) and `<id>_minimap.webp` (minimap, from `godot --resolution 512x512
  res://tests/world_bench.tscn -- only=ortho map=<id> shots=DIR`, then `bake_map.py --map <id> --render DIR/ortho.png`).
  Rerun both whenever the ground, the scatter or the town changes; `python3 tools/bake_map.py --check --map <id>`
  says if the world map is stale or the minimap is missing.
- **Never touch the real save** (`user://savegame.tres`, the user's progress). The smoke test redirects
  `GameManager.save_path`. Don't run project code through `godot -s <script>`: the GameManager autoload then
  autosaves to the real save on quit. Put such checks in the smoke test instead.
- **Big features need a plan first.** For levelling/XP, a shop, the party screen, new zones, or anything that
  touches several systems or the save format: ask the user to switch to Plan mode, and edit nothing until
  they approve the plan. Small fixes and tweaks can go straight ahead.
- Commit only when the user asks. Confirm before pushing, and before starting the deploy workflow (it publishes).
- Final reports: 40 lines or fewer. Don't restate the plan.
