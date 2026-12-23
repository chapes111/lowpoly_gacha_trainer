# Terrain spike: results

Branch `spike/terrain`, 2026-12-18. Godot 4.7.2, Terrain3D 1.1.0. Not merged.

**Adopted afterwards** on `feature/terrain`, where the spike's files were renamed or removed, so the commands and
paths below only work on the spike branch. The fight hitch was first-use shader compiling, mostly the target ring.

**Correction (2026-12-18, after adoption):** the laptop run below did **not** show the ground. Terrain3D's shader needs a
21 KB uniform block and browsers on Apple GPUs allow 16 KB, so only the collision was there and the laptop frame
rates don't include drawing the terrain. Fixed on `feature/terrain` by packing the region map in the shader (8.8 KB),
which `tools/bake_terrain3d.gd` does; reproduced and checked in Chromium with an enforced 16 KB limit.

**Status: final.** Terrain3D passes on the desktop computer (native, Chromium, Firefox) and on the laptop (Safari),
with one open point: no screenshot was taken on the laptop, so the ground's look there needs a human eye.

## Recommendation
Adopt **Terrain3D** (candidate A), behind our `WorldTerrain` helper. Candidate B (own
chunks) was not built, because A did not fail. No Godot upgrade is needed.

## Pass / fail
| Criterion | Result |
|---|---|
| Loads in the web export with no errors | **Pass**: no console or shader errors in Chromium 155 or Firefox 158. Safari ran to the end; its console was not read |
| 30+ fps in web | **Pass**: 59-60 fps on the laptop, 49-50 on the desktop computer (its monitor's 50 Hz limit) |
| Ground blend works in Compatibility | **Pass**: desktop, Chromium and Firefox match. Safari not compared |
| Collision is clean | **Pass up to 20 degrees.** On a 50 degree patch the camera gets within 1-2 cm of the ground |
| Godot upgrade passes the smoke tests | Not applicable: 1.1.0 supports 4.5 to 4.8, and we are on 4.7.2 |

## Test setup
- 1024 x 1024 m, heights -16 to +24 m, 99.5% of it under 25 degrees, five steep patches (up to 51 degrees), flat
  within 70 m of the village. 2,000 trees and rocks in 128 m MultiMesh cells.
- Computer: i7-8700K, GTX 1080 Ti, 16 GB, 50 Hz monitor. Window about 1700 x 1300.
- A game was running in the background on another workspace (about one CPU core, 3-7% GPU). It can only have made
  these results worse.
- Laptop: Mac with an Apple GPU, Safari 26.6, window 4112 x 2400 pixels, build loaded over the local network.
- Desktop was measured without vsync, because a 50 Hz monitor can't show 60 fps.

## Frame rate
fps (worst single frame in ms).

| View | Desktop | Chromium | Firefox | **Laptop, Safari** |
|---|---|---|---|---|
| Village | 370 (8) | 50.0 (22) | 49.7 (59) | 59.7 (24) |
| Run along the path | 482 (19) | 50.0 (28) | 49.8 (208) | 59.9 (101) |
| Run across the hills | 527 (19) | 50.0 (25) | 50.0 (26) | 59.9 (24) |
| 6-mob hillside fight | 304 (13) | 49.2 (**452**) | 49.4 (**320**) | 59.0 (**367**) |
| Hilltop vista | 355 (8) | 50.0 (21) | 50.0 (25) | 60.0 (19) |
| 5-minute run | 417 (21) | 50.0 (30) | not run | not run |
| Today's flat village, for comparison | 464 (8) | 50.0 (21) | 50.0 (22) | 60.0 (18) |

- The web numbers sit at the display's limit (50 Hz desktop, apparently 60 on the laptop), so they show "at least", not how much is in reserve.
- In the village the terrain world costs about 20% of the desktop frame rate (464 to 370 fps).
- Draw calls: about 1,000 in the village (880 in the flat world), 860-900 on the hilltop and in the fight. The
  village props dominate, not the terrain.
- The fight has one long frame per run in all three browsers (0.3 to 0.45 s). Desktop has none. Cause not investigated; first-use shader
  compiling is the likely one, as with the earlier jackpot stall.

## Size, loading and memory
| | Today's web build | With Terrain3D |
|---|---|---|
| `index.pck` | 9.6 MB | 14.0 MB (budget 30 MB) |
| Engine wasm | 39.5 MB (10.1 gzipped) | 45.6 MB (11.2 gzipped) |
| Terrain3D wasm | - | 2.1 MB (0.4 gzipped) |
| `index.js` | 0.3 MB | 2.9 MB (0.4 gzipped) |

- **Loading (Chromium, empty profile, local server):** engine ready after 3.3 s, first world frame after 18.3 s.
  Firefox: 2.9 s and 14.7 s. Laptop: 16.7 s and 19.6 s; nearly all of that is before the engine starts, which
  includes downloading about 64 MB uncompressed over the network. The world itself then loaded in 2.9 s.
- Most of that is not the terrain. Loaded one after the other in a fresh page, today's flat world takes
  9.4 s and the ground alone another 4.5 s, mostly in the first frames.
- **Memory over 5 minutes:** no growth. Desktop 456 MB before and after; the browser's page process 741 to 690 MB.
- **Video memory:** 276 MB desktop, 285 MB Chromium, 521 MB laptop (flat world: 257, 261
  and 496 MB; the laptop draws over four times the pixels).

## Behaviour on slopes
| Check | Result |
|---|---|
| Running, up to 20 degrees | Steady 5.9 m/s, no jitter, never airborne, never stuck |
| 50 degree patch | Can't be climbed (the walk limit is 45 degrees); running back down works |
| Camera | At least 1.2 m above ground on normal hills; 1-2 cm on the 50 degree patch, so it can clip there |
| Mobs on a 15 degree hillside | All six reached the creature from 18 m in 2.4 to 3.6 s, five of them uphill; none gave up |
| Target ring | Tilts with the slope, within 2 cm of the ground |
| Nameplates and HP bars | Work, but six mobs in melee overlap into an unreadable pile. Not a terrain problem |
| `height_at` against collision | Within 4 mm |

## Smoke tests
- Normal world (`main.tscn`): **572 of 572 pass**, including 6 new checks for `WorldTerrain` and the terrain.
- Same suite on the terrain world: **567 of 572**. The five failures are "model sits at the right height" for tree,
  tree_alt, rock, bush and mushrooms. The test assumes ground at y = 0, and the old wild zones now lie on slopes.

## Problems found in Terrain3D 1.1.0
1. **Crash** when a saved scene sets `region_size`. Worked around by leaving it out (the region files carry it).
2. **`get_height()` doesn't interpolate**, although its docs say so: up to 0.85 m off on steep ground. Our backend
   interpolates, so game code never sees it.
3. Web support is called "very experimental" and self-supported by its authors. Known weak spots in their reports:
   Firefox on macOS (missing textures) and iPhones. Neither was tested here; Safari on macOS runs.
4. There is no web debug build, so web problems have to be debugged in release builds.
5. **"Vector3 cannot be normalized, the elements must be finite"**, printed by the physics engine every tick (found
   in December 2026 with Larkhaven, the second map). No GDScript backtrace; Larkhaven's height data has no NaN.
   - **Repro:** Larkhaven's ground with `collision_mode = 3` (FULL_GAME, collision for the whole map at once). Run the
     smoke test with `_test_world_map` before `_test_gates`: `world_map,gates` reproduces (112 warnings in a full
     run), while `gates` alone, `minimap,gates`, `quests,maps,gates` and `party_combat,open_world_party,gates`
     don't. They appear only while in Larkhaven. Replaying the world-map test's Route 1 teleport tour inside the
     gate test did not reproduce, so the trigger is some other state that test leaves behind.
   - **Not the cause:** NaN heights (range -6.1 to 23.7 m over 4 regions), non-finite body positions or velocities
     after arrival (none in 40 ticks), and our height sampling at the map edge (now clamped, NaN-guarded).
   - **Workaround:** `collision_mode = 1` (DYNAMIC_GAME, collision built within `collision_radius` of the camera).
     No warnings in that case, in the same sequence or the full run. `collision_mode = 2` (DYNAMIC_EDITOR) is clean
     too, but warns that it isn't for releases.
   - **Now the default:** every map builds collision within `MapData.terrain_collision_radius` = 192 m of the
     camera (above the 150 m at which camps wake, so every awake mob stands on collision), written by
     `tools/bake_terrain3d.gd`. Route 1 keeps whole-map collision (`TERRAIN_COLLISION_RADIUS = 0` in
     `tools/maps/route1.py`), unchanged since the spike. The smoke test checks both.
   - To find the cause later: rebake Larkhaven with `TERRAIN_COLLISION_RADIUS = 0`, run the two tests in that order
     and bisect `_test_world_map`.

The first two bugs are worth reporting upstream.

For sharing test builds: Godot's web builds only start over https or on `localhost`, so a plain http address on the
local network does not work. `tools/serve_spike.py --lan IP` serves https with a self-signed certificate.

## Continuous deployment
The image `barichello/godot-ci:4.7.2` **does include** `web_dlink_nothreads_release.zip` and the debug one (checked
by listing the image's own files). To adopt Terrain3D:

| Where | Change |
|---|---|
| `export_presets.cfg`, `Web` preset | `variant/extensions_support=true`; threads stay off |
| `deploy-web.yml`, image and template step | None: it already copies every template |
| `deploy-web.yml`, import step | Remove `\|\| true`, so a failed addon import stops the deploy |
| `deploy-web.yml`, after the export | Add a check that `index.side.wasm` and the Terrain3D wasm exist and that the log has no errors |
| GitHub Pages | None expected: without threads no special headers are needed |

A clean clone, imported once and exported like the workflow does, finished without errors and produced all the files
(run on this computer, not in the CI image; that export was not opened in a browser).

## Cost and risk of adopting
Sizes are relative, not time estimates.

| Work | Size | Risk |
|---|---|---|
| Move `WorldTerrain`, addon and preset to main | Small | Low |
| Place the village and zones on real ground, fix the five tests | Medium | Low |
| Roaming mobs across the whole area (cap is 8, spawns are tied to grass, everything west of x = 24 is "safe") | Large | Medium |
| Collision beyond about 1 km: the spike loads all of it; larger worlds need the dynamic mode, and mobs far from the camera must sleep | Medium | Medium |
| Web regressions from addon or browser updates | Ongoing | **Medium to high** |

`WorldTerrain` is the safety net: if the web side breaks, candidate B can replace Terrain3D without touching game
code, or the web build can get a simpler ground while desktop keeps Terrain3D.

## Look pass: what matters most
1. **Exposure.** Grass turns yellow and the plaza burns out to near white. Sun, ambient light and tonemapping need
   balancing first; nothing else can be judged until then.
2. **Ground textures.** Photographic grass clashes with low-poly props. Use hand-painted-style textures with less
   fine detail.
3. **Colour variation** across the hills, which now read as one flat tone.
4. **Trees and rocks:** teal leaves don't fit a warm palette; more shapes, placed in groves instead of evenly.
5. **Sky and distance:** a real sky gradient and cooler, layered fog.
6. **Grass tufts and flowers** near the camera, for looks only.

## Screenshots
| | Desktop | Chromium | Firefox |
|---|---|---|---|
| Gate | ![](terrain/gate_desktop.jpg) | ![](terrain/gate_web.jpg) | ![](terrain/gate_firefox.jpg) |
| Vista | ![](terrain/vista_desktop.jpg) | ![](terrain/vista_web.jpg) | ![](terrain/vista_firefox.jpg) |
| Fight | ![](terrain/fight_desktop.jpg) | ![](terrain/fight_web.jpg) | ![](terrain/fight_firefox.jpg) |

Raw numbers: `docs/spikes/terrain/*.json`.

## Reproduce
```
python3 tools/generate_heightmap.py                     # heightmap and layers
godot --headless res://tools/bake_terrain3d.tscn        # Terrain3D data and ground scene
python3 tools/generate_world.py --terrain               # village on the terrain
godot res://scenes/spikes/terrain_bench.tscn -- novsync soak
godot --headless --export-release WebSpike build/spike/index.html && python3 tools/serve_spike.py
```
