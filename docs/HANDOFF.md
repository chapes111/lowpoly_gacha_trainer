# Handoff: look pass 1, waiting for its playtest (2026-12-19)

For Claude Code on another computer. `CLAUDE.md` has the rules, `ROADMAP.md` the task list. Delete this file once
the playtest is settled.

## Where things stand
- `feature/look-pass-1` holds everything: the hills (slice 1, from `feature/terrain`) and the look pass (slice 2).
  Nothing is merged into `main`. `spike/terrain` stays unmerged on purpose.
- Slice 1 was playtested. The user approved the exposure (2a). Steps 2b-2e (ground and palette, trees and groves, sky
  and fog, nameplates) are finished, but **the user has not playtested them yet. Stop there until they have.**
- Merging into `main` and pushing it publishes the game. Both need the user's OK. Publishing after this
  slice was suggested, not decided.

## What the playtest has to answer
1. **Does the ground show in Safari?** In slice 1 the grass and path outside town were invisible on the user's Mac,
   while trees and rocks showed.
   - Likely cause: Terrain3D's shader needs a 21,120-byte uniform block, and Apple GPUs are reported to allow 16 KB.
   - Fix: `_pack_region_map()` in `tools/bake_terrain3d.gd` packs it to under 9 KB.
   - Evidence so far: Chromium with a forced 16 KB limit lost the ground the same way, and the fix brought it back.
     Safari itself is **not confirmed**. If it still fails, get the shader errors from Safari's web console first.
2. Do the ground textures, colours, groves, sky and fog look right? Compare `docs/look-pass-1/before_*` and `after_*`.
3. Are nameplates readable in a pack fight, and is the first fight smooth?

Then tick or reopen "Ground confirmed visible in Safari" and "Playtest" in `ROADMAP.md`.

## Results on the desktop (Linux, GTX 1080 Ti, 50 Hz monitor)
- Strict smoke test: 596/596 passed. Both web exports clean, `index.pck` 15.9 MB.
- Chromium and Firefox held 50 fps, the monitor's limit. Desktop build: 233 fps or more.
- Worst first-fight frame (target 50 ms): Chromium 27-40 ms in five runs; Firefox 28-31 ms in four of five, and
  80 ms in one, cause unknown.
- Chromium's first world load went from 17.0 s to 18.2 s with the look pass. Nearly all of it is shader compiling, and
  each extra material option combination adds a program. A task of its own, not started.

## Choices the user made
- In a crowd: the target shows name and bar, damaged mobs keep the normal rules, other engaged mobs show only a bar,
  the rest show nothing.
- "Preparing..." on the start menu lasts at most 4 s.
- Terrain3D's tiling reduction and large-scale colour variation stay on; mobs push apart lightly.

## Open, not decided
- Far-away mob names still overlap on the horizon. Suggested: hide names beyond about 60 m.
- Mobs roaming the whole area is a later slice and needs its own plan.

## Running it on a Mac
`build/` and `.godot/` are not in git, so import first. The macOS files for Terrain3D are in the repo, but the project
has not been run on a Mac yet. With Godot 4.7.2 and its web export templates:
```
godot --headless --import
mkdir -p build/web
godot --headless --export-release "Web" build/web/index.html
python3 tools/serve_web.py        # then http://localhost:8060 in Safari
```
