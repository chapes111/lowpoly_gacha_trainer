# Assets: free placeholders now, your own art later

The game runs with primitive placeholder meshes. To upgrade any piece, drop a `.glb` in `assets/models/`
and point to it in `assets/asset_manifest.json`. `ModelSlot` nodes load it at startup and hide the primitives.
Delete the file (or its manifest entry) and the placeholders come back.

```json
"tree": {"path": "res://assets/models/tree.glb", "scale": 1.0, "y_offset": 0.0, "yaw_degrees": 0.0}
```
`"colors"` recolours materials by name (`{"leafsGreen": [r, g, b]}`, or the name of a set in `_palettes`) without touching
the model file, and removes the metallic shine. New nature models should use it.

If a model faces the wrong way, change `yaw_degrees` (try 180). If it floats or sinks, change `y_offset`.
`offset` (optional `[x, y, z]`) recentres a model whose pivot is not in the middle (banner, wagon, cart stall).

Models face +Z in their slot. The player is the exception: its forward is -Z, so `player` uses yaw 180.

## What is in assets/models/ (all CC0, about 17 MB)
| Folder | Pack | Used for (asset ids) |
|---|---|---|
| `characters/` | Quaternius Ultimate Animated Character Pack | `player` (Elf; Idle/Run/Jump played by PlayerController) |
| `props/` | Quaternius Fantasy Props MegaKit | `barrel`, `crate`, `banner`, `table`, `stool`, `bench`, `stall`, `stall_cart` |
| `village/` | Quaternius Medieval Village MegaKit | `wagon`, `fence` |
| `nature/` | Kenney Nature Kit | `tree`, `tree_alt`, `rock`, `log_stack`, `bush`, `flower_red/yellow/purple`, `mushrooms` |
| `monsters/` | Quaternius Ultimate Monsters | `model_scene` of all 15 creatures (shown in battle) |

Textures in `props/` and `village/` were downscaled from 2048 to 1024 px to keep the web build small.
`slot_machine` and `gacha_shrine` still point at files that do not exist, so they keep their primitives.

Where the slots are: `tools/generate_world.py` writes them into `scenes/main.tscn` (`model_slot`, `solid_prop`,
`decor`, `village_dressing`). Edit it and run `python3 tools/generate_world.py`. The smoke test
(`godot --headless res://tests/smoke_test.tscn`) checks every manifest model loads, replaces its placeholder,
and touches the ground.

Credits: see `CREDITS.md` in the project root (add a line for every new asset source).

## Free (CC0 / permissive) sources that fit a fantasy low-poly look
Check each pack's license page before use. Names below are what I know of; availability can change.
- **Kenney** (kenney.nl, CC0): Fantasy Town Kit, Nature Kit, Castle Kit, Furniture Kit.
- **Quaternius** (quaternius.com, CC0): medieval village / fantasy props / monsters / nature packs.
- **Poly Pizza** (poly.pizza): mixed licenses, so check attribution per model.
- **Fonts**: Cinzel and MedievalSharp (SIL OFL) give a fantasy title look; set them on UI labels via a `Theme`.

## Look and feel tips (classic-MMO fantasy mood)
- Keep palettes saturated and warm: golden light, green meadows, red or blue roofs, gold trim.
- Chunky shapes and hand-painted-style flat textures beat realistic ones. Avoid PBR-heavy models.
- Prefer glb packs that share one texture atlas; it keeps the web build small.

## Creatures
Set `model_scene` on each creature `.tres`. The battle screen shows it through `CreatureView`
(scripts/battle/creature_view.gd): auto-scaled to fit, turned towards the opponent, playing Idle, a hit
reaction and Death. Without a model the panel falls back to the creature's `placeholder_color`.

Keep web builds light: aim for under about 30 MB of assets total for a quick first load.
